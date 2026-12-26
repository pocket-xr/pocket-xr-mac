# Tries setup-windows.ps1's certificate steps on GitHub's Windows machine (release.yml), with a stand-in for Apple: the
# request is signed by a certificate authority made here. Writes the .p12, its password and the stand-in authority to
# $Out, for the Mac job to import and sign with. None of it is worth anything outside that run.
param([Parameter(Mandatory = $true)][string]$Out)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'setup-windows.ps1')
$work = Join-Path $env:RUNNER_TEMP 'setup-windows-test'
New-Item -ItemType Directory -Force $work, $Out | Out-Null
$openssl = Join-Path $env:ProgramFiles 'Git\usr\bin\openssl.exe'
function Invoke-OpenSsl {
    # Its progress dots go to the error stream, which Windows PowerShell would take for a failure.
    $ErrorActionPreference = 'Continue'
    & $openssl @args 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "openssl $($args[0]) failed" }
}

$rsa = Get-SigningKey $work
$request = Join-Path $work 'request.certSigningRequest'
Write-SigningRequest $rsa $request
if ((Get-Content (Join-Path $work 'mac-signing-key.txt') -Raw) -match 'RSAKeyValue') { throw 'The key is on disk unencrypted.' }

Set-Content "$work\ca.cnf" -Encoding ASCII @'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Stand-in Certification Authority
OU = G2
[ext]
basicConstraints = critical, CA:true
keyUsage = critical, keyCertSign
'@
Set-Content "$work\leaf.cnf" -Encoding ASCII @'
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
'@
Invoke-OpenSsl req -x509 -newkey rsa:2048 -nodes -days 2 -config "$work\ca.cnf" -keyout "$work\ca.key" -out "$work\ca.pem"
function New-StandIn([string]$Subject, [string]$File) {
    Invoke-OpenSsl x509 -req -in $request -subj $Subject -CA "$work\ca.pem" -CAkey "$work\ca.key" -CAcreateserial -days 1 -sha256 `
        -extfile "$work\leaf.cnf" -outform DER -out $File
}

# Nothing there yet, then a certificate from another key, then the wrong kind, then the right one.
$cers = Join-Path $work 'downloads'
New-Item -ItemType Directory -Force $cers | Out-Null
if (Find-SigningCertificate $rsa $cers 'TESTTEAM01') { throw 'Found a certificate in an empty folder.' }
Invoke-OpenSsl x509 -in "$work\ca.pem" -outform DER -out "$cers\other.cer"
if (Find-SigningCertificate $rsa $cers 'TESTTEAM01') { throw 'Took a certificate made from another key.' }
New-StandIn '/CN=Developer ID Installer: Stand-in (TESTTEAM01)/OU=TESTTEAM01' "$cers\installer.cer"
$refused = $false
try { Find-SigningCertificate $rsa $cers 'TESTTEAM01' | Out-Null } catch { $refused = $true }
if (-not $refused) { throw 'Took an installer certificate.' }
Remove-Item "$cers\installer.cer"
New-StandIn '/CN=Developer ID Application: Stand-in (TESTTEAM01)/OU=TESTTEAM01' "$cers\developerID_application.cer"

# The key is read back from disk, as on a second run.
$rsa = Get-SigningKey $work
$cert = Find-SigningCertificate $rsa $cers 'TESTTEAM01'
if (-not $cert) { throw 'Did not find the certificate.' }
$password = New-RandomPassword
Set-Content (Join-Path $Out 'p12.txt') (Get-P12Base64 $cert $rsa $password) -Encoding ASCII
Set-Content (Join-Path $Out 'password.txt') $password -Encoding ASCII
Copy-Item "$work\ca.pem" $Out
Write-Host 'The certificate steps work on this Windows.'
