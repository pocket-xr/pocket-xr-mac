# Sets up Mac releases from a Windows PC, once, and again when the certificate runs out (Apple's last about a year).
# It makes the signing key on this PC, and puts the key, the certificate and the notarisation key in the "release"
# environment of the GitHub repository. It never shows any of them, and only encrypted text is written to disk, which
# only this Windows account can read. What it needs from you is on Apple's web pages, and it opens those.
#
#   powershell -ExecutionPolicy Bypass -File scripts\release\setup-windows.ps1
param(
    [string]$Repo = 'pocket-xr/pocket-xr-mac',
    [string]$Team = 'N9A4U4NP67',
    [string]$Folder = (Join-Path $env:USERPROFILE 'pocket-xr-signing'),
    [string]$Downloads = ''
)
$ErrorActionPreference = 'Stop'
$X509 = 'System.Security.Cryptography.X509Certificates'

# The key, kept as text that only this Windows account can decrypt. Made once, so a second run carries on with it.
function Get-SigningKey([string]$Folder) {
    $file = Join-Path $Folder 'mac-signing-key.txt'
    $rsa = [System.Security.Cryptography.RSA]::Create()
    if (Test-Path $file) {
        $secure = (Get-Content $file -Raw).Trim() | ConvertTo-SecureString
        $rsa.FromXmlString((New-Object System.Net.NetworkCredential('', $secure)).Password)
        return $rsa
    }
    $rsa.KeySize = 2048
    New-Item -ItemType Directory -Force $Folder | Out-Null
    ConvertTo-SecureString $rsa.ToXmlString($true) -AsPlainText -Force | ConvertFrom-SecureString | Set-Content $file -Encoding ASCII
    return $rsa
}

# The certificate signing request that Apple asks for. It holds the public half of the key only.
function Write-SigningRequest($Rsa, [string]$Path) {
    $name = New-Object "$X509.X500DistinguishedName" 'CN=Pocket XR for Mac releases'
    $request = New-Object "$X509.CertificateRequest" ($name, $Rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $text = [Convert]::ToBase64String($request.CreateSigningRequest(), 'InsertLineBreaks')
    Set-Content $Path ("-----BEGIN CERTIFICATE REQUEST-----`n$text`n-----END CERTIFICATE REQUEST-----") -Encoding ASCII
}

# The newest .cer in the folder that was made from this key and is a Developer ID Application certificate for the team.
function Find-SigningCertificate($Rsa, [string]$Folder, [string]$Team) {
    $modulus = [Convert]::ToBase64String($Rsa.ExportParameters($false).Modulus)
    foreach ($file in Get-ChildItem $Folder -Filter *.cer | Sort-Object LastWriteTime -Descending) {
        try { $cert = New-Object "$X509.X509Certificate2" $file.FullName } catch { continue }
        $public = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($cert)
        if (-not $public -or [Convert]::ToBase64String($public.ExportParameters($false).Modulus) -ne $modulus) { continue }
        if ($cert.Subject -notmatch 'CN="?Developer ID Application: ' -or $cert.Subject -notmatch "OU=$Team") {
            throw "$($file.Name) is not a Developer ID Application certificate. On Apple's page choose Developer ID Application."
        }
        if ($cert.Issuer -notmatch 'OU=G2') {
            throw "$($file.Name) is from Apple's old authority, which ends in February 2027. Choose G2 Sub-CA on Apple's page."
        }
        return $cert
    }
}

# The certificate and its key together, as base64 of a .p12, which is what the Mac on GitHub imports.
function Get-P12Base64($Cert, $Rsa, [string]$Password) {
    $both = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::CopyWithPrivateKey($Cert, $Rsa)
    [Convert]::ToBase64String($both.Export('Pfx', $Password))
}

function New-RandomPassword {
    $bytes = New-Object byte[] 24
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    -join ($bytes | ForEach-Object { $_.ToString('x2') })
}

function Invoke-Gh([string[]]$Arguments, [string]$Text) {
    if ($Text) { $out = $Text | gh @Arguments } else { $out = gh @Arguments }
    if ($LASTEXITCODE -ne 0) { throw "GitHub refused: gh $($Arguments[0..1] -join ' ')" }
    $out
}

if ($MyInvocation.InvocationName -eq '.') { return }

if (-not $Downloads) {
    $Downloads = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
}

# The release environment: its secrets reach only a run from main that you have approved on GitHub.
$me = Invoke-Gh @('api', 'user', '--jq', '.id')
$rules = '{"reviewers":[{"type":"User","id":' + $me + '}],"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}'
Invoke-Gh @('api', '-X', 'PUT', "repos/$Repo/environments/release", '--input', '-') $rules | Out-Null
$branches = Invoke-Gh @('api', "repos/$Repo/environments/release/deployment-branch-policies", '--jq', '.branch_policies[].name')
if ($branches -notcontains 'main') {
    Invoke-Gh @('api', '-X', 'POST', "repos/$Repo/environments/release/deployment-branch-policies", '-f', 'name=main') | Out-Null
}

$rsa = Get-SigningKey $Folder
$cert = Find-SigningCertificate $rsa $Downloads $Team
if (-not $cert) {
    $request = Join-Path $Downloads 'pocket-xr-mac.certSigningRequest'
    Write-SigningRequest $rsa $request
    Write-Host ''
    Write-Host '1. THE CERTIFICATE. Apple''s page opens now. Sign in with the Apple ID that owns the developer account.'
    Write-Host '   Choose Developer ID Application, Continue, then G2 Sub-CA.'
    Write-Host "   Upload this file: $request"
    Write-Host '   Then press Download.'
    Start-Process 'https://developer.apple.com/account/resources/certificates/add'
    while (-not $cert) {
        Read-Host '   Press Enter here once the certificate is in Downloads' | Out-Null
        $cert = Find-SigningCertificate $rsa $Downloads $Team
        if (-not $cert) { Write-Host '   No certificate made from that file is in Downloads yet.' }
    }
}
Write-Host "Certificate found, good until $($cert.NotAfter.ToString('d MMMM yyyy'))."
$password = New-RandomPassword
Invoke-Gh @('secret', 'set', 'MAC_CERT_P12_BASE64', '--env', 'release', '--repo', $Repo) (Get-P12Base64 $cert $rsa $password) | Out-Null
Invoke-Gh @('secret', 'set', 'MAC_CERT_PASSWORD', '--env', 'release', '--repo', $Repo) $password | Out-Null

Write-Host ''
Write-Host '2. THE NOTARISATION KEY. App Store Connect opens now.'
Write-Host '   Under Team Keys press +, name it Pocket XR Mac notarising, choose Access: Developer, then Generate.'
Write-Host '   Press Download in its row, and copy the Issuer ID above the list.'
Start-Process 'https://appstoreconnect.apple.com/access/integrations/api'
$started = Get-Date
do {
    $issuer = (Read-Host '   Paste the Issuer ID here and press Enter').Trim()
    $p8 = Get-ChildItem $Downloads -Filter 'AuthKey_*.p8' | Where-Object { $_.CreationTime -gt $started -or $_.LastWriteTime -gt $started } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $ready = $issuer -match '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' -and $p8
    if (-not $p8) { Write-Host '   No new AuthKey file is in Downloads yet.' }
    elseif (-not $ready) { Write-Host '   That is not an Issuer ID. It looks like 12345678-abcd-1234-abcd-123456789012.' }
} until ($ready)
$keyId = $p8.BaseName -replace '^AuthKey_([A-Z0-9]+).*$', '$1'
Invoke-Gh @('secret', 'set', 'NOTARY_KEY_P8', '--env', 'release', '--repo', $Repo) (Get-Content $p8.FullName -Raw) | Out-Null
Invoke-Gh @('secret', 'set', 'NOTARY_KEY_ID', '--env', 'release', '--repo', $Repo) $keyId | Out-Null
Invoke-Gh @('secret', 'set', 'NOTARY_ISSUER_ID', '--env', 'release', '--repo', $Repo) $issuer | Out-Null

Write-Host ''
Write-Host 'Done. GitHub has everything it needs to sign and notarise Pocket XR for Mac.'
Write-Host "You can now delete $($p8.Name) from Downloads: GitHub has it."
