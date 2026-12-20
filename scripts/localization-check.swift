import Foundation

// Checks the String Catalogs before a release. The supported locales live in Resources/Localization/locales.txt so
// that the catalog, the generated .lproj files, the build script and this check agree.
func loadSupportedLocales() -> [String] {
    let path = "Resources/Localization/locales.txt"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
        print("FAIL: cannot read \(path)")
        exit(1)
    }
    return text.split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
}

let supportedLocales = loadSupportedLocales()
// CLDR plural categories used by the languages in locales.txt. Extend this table when a language is added.
let pluralCategories: [String: Set<String>] = [
    "en": ["one", "other"],
    "fr": ["one", "many", "other"],
    "zh-Hant": ["other"],
]
let requiredInfoPlistKeys = [
    "CFBundleDisplayName",
    "NSCameraUsageDescription",
    "NSHumanReadableCopyright",
    "NSLocalNetworkUsageDescription",
]

struct Catalog {
    let path: String
    let sourceLanguage: String
    let strings: [String: [String: Any]]
}

var failures = 0

func fail(_ message: String) {
    failures += 1
    print("FAIL: \(message)")
}

func loadCatalog(_ path: String) -> Catalog? {
    do {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sourceLanguage = object["sourceLanguage"] as? String,
              let strings = object["strings"] as? [String: [String: Any]] else {
            fail("\(path): not a String Catalog")
            return nil
        }
        return Catalog(path: path, sourceLanguage: sourceLanguage, strings: strings)
    } catch {
        fail("\(path): \(error)")
        return nil
    }
}

func localizations(of entry: [String: Any]) -> [String: [String: Any]] {
    entry["localizations"] as? [String: [String: Any]] ?? [:]
}

func units(of localization: [String: Any]) -> [String] {
    var values = [String]()
    if let unit = localization["stringUnit"] as? [String: Any],
       let value = unit["value"] as? String {
        values.append(value)
    }
    if let variations = localization["variations"] as? [String: Any] {
        for group in variations.values {
            guard let group = group as? [String: Any] else { continue }
            for entry in group.values {
                guard let entry = entry as? [String: Any],
                      let unit = entry["stringUnit"] as? [String: Any],
                      let value = unit["value"] as? String else { continue }
                values.append(value)
            }
        }
    }
    return values
}

func pluralCategories(of localization: [String: Any]) -> Set<String>? {
    guard let variations = localization["variations"] as? [String: Any],
          let plural = variations["plural"] as? [String: Any] else { return nil }
    return Set(plural.keys)
}

func states(of localization: [String: Any]) -> [String] {
    var values = [String]()
    if let unit = localization["stringUnit"] as? [String: Any],
       let state = unit["state"] as? String {
        values.append(state)
    }
    if let variations = localization["variations"] as? [String: Any] {
        for group in variations.values {
            guard let group = group as? [String: Any] else { continue }
            for entry in group.values {
                guard let entry = entry as? [String: Any],
                      let unit = entry["stringUnit"] as? [String: Any],
                      let state = unit["state"] as? String else { continue }
                values.append(state)
            }
        }
    }
    return values
}

func specifiers(in text: String) -> [String] {
    let pattern = "%((\\d+)\\$)?[-+0-9.]*[a-zA-Z@]+"
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        .map { ns.substring(with: $0.range) }
        .filter { $0 != "%%" }
}

func normalized(_ specifier: String) -> String {
    specifier.replacingOccurrences(of: "^%(\\d+)\\$", with: "%", options: .regularExpression)
}

func checkFormat(_ key: String, source: [String], target: [String], locale: String) {
    // A plural string has one format string per category; compare the set of argument types across the whole key.
    let sourceSpecs = Set(source.flatMap(specifiers).map(normalized))
    let targetSpecs = Set(target.flatMap(specifiers).map(normalized))
    if sourceSpecs != targetSpecs {
        fail("\(key) [\(locale)]: format specifiers \(targetSpecs.sorted()) do not match the source \(sourceSpecs.sorted())")
    }
    if target.contains(where: { $0.contains("%arg") }) {
        fail("\(key) [\(locale)]: unresolved %arg placeholder")
    }
    for text in target {
        let rawSpecs = specifiers(in: text)
        if rawSpecs.count > 1 && rawSpecs.contains(where: { !$0.contains("$") }) {
            fail("\(key) [\(locale)]: multiple arguments must use positional specifiers such as %1$@")
        }
    }
}

func checkCatalog(_ catalog: Catalog, requireAllKeys: Bool) {
    if catalog.sourceLanguage != "en" {
        fail("\(catalog.path): sourceLanguage must be en")
    }

    let keys: [String]
    if requireAllKeys {
        keys = catalog.strings.keys.sorted()
    } else {
        keys = requiredInfoPlistKeys
    }

    for key in keys {
        guard let entry = catalog.strings[key] else {
            fail("\(catalog.path): missing key \(key)")
            continue
        }
        if let comment = entry["comment"] as? String, !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A comment is present.
        } else {
            fail("\(catalog.path): \(key) has no translator comment")
        }

        let translations = localizations(of: entry)
        let extra = Set(translations.keys).subtracting(supportedLocales)
        if !extra.isEmpty {
            fail("\(catalog.path): \(key) has unsupported locales \(extra.sorted())")
        }
        guard let source = translations["en"] else {
            fail("\(catalog.path): \(key) has no en localization")
            continue
        }
        let sourceText = units(of: source)
        if sourceText.isEmpty {
            fail("\(catalog.path): \(key) has an empty en localization")
        }
        let sourcePlural = pluralCategories(of: source)

        for locale in supportedLocales {
            guard let translation = translations[locale] else {
                fail("\(catalog.path): \(key) has no \(locale) localization")
                continue
            }
            let text = units(of: translation)
            if text.isEmpty {
                fail("\(catalog.path): \(key) has an empty \(locale) localization")
                continue
            }
            if states(of: translation).contains(where: { $0 != "translated" }) {
                fail("\(catalog.path): \(key) [\(locale)] is not marked translated")
            }
            let targetPlural = pluralCategories(of: translation)
            if sourcePlural == nil && targetPlural != nil {
                fail("\(catalog.path): \(key) [\(locale)] has plural variations but the source has none")
            }
            if sourcePlural != nil {
                guard let targetPlural else {
                    fail("\(catalog.path): \(key) [\(locale)] is missing plural variations")
                    continue
                }
                if let expected = pluralCategories[locale], targetPlural != expected {
                    fail("\(catalog.path): \(key) [\(locale)] has plural categories \(targetPlural.sorted()), expected \(expected.sorted())")
                }
            }
            checkFormat(key, source: sourceText, target: text, locale: locale)
        }
    }
}

guard let localizable = loadCatalog("Resources/Localization/Source/Localizable.xcstrings"),
      let infoPlist = loadCatalog("Resources/Localization/Source/InfoPlist.xcstrings") else {
    exit(1)
}

checkCatalog(localizable, requireAllKeys: true)
checkCatalog(infoPlist, requireAllKeys: false)

if failures == 0 {
    print("localization catalog: \(localizable.strings.count) keys, \(supportedLocales.count) locales, all checks passed")
} else {
    print("localization catalog: \(failures) failure(s)")
}
exit(failures == 0 ? 0 : 1)
