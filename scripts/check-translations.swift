// Checks that every string the app shows is translated.
//
// Usage: swift scripts/check-translations.swift <Localizable.xcstrings> <folder with .stringsdata files>
//
// The .stringsdata files come from the compiler (`-emit-localized-strings`), so they list exactly the
// keys the app looks up, with the right placeholders (%@, %lld). The check fails when a key used in the
// code is missing from the catalog, when the catalog has a key the code no longer uses, or when a
// string is not translated into every language, and when an English or German text breaks the app's spelling.
import Foundation

let languages = ["de", "fr", "it", "es"]
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: check-translations.swift <xcstrings> <stringsdata folder>\n".utf8))
    exit(2)
}
let catalogURL = URL(fileURLWithPath: arguments[arguments.startIndex])
let stringsDataFolder = URL(fileURLWithPath: arguments[arguments.startIndex + 1])

func json(_ url: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: url),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
        print("Cannot read \(url.path)")
        exit(1)
    }
    return object
}

// Keys used in the app's own sources (dependencies are skipped).
var usedKeys: [String: String] = [:]
let files = (try? FileManager.default.contentsOfDirectory(at: stringsDataFolder, includingPropertiesForKeys: nil)) ?? []
for file in files where file.pathExtension == "stringsdata" {
    let data = json(file)
    // Incremental builds leave the files of deleted sources behind; skip them.
    guard let source = data["source"] as? String, source.contains("/Sources/Murmeli/"),
          FileManager.default.fileExists(atPath: source)
    else { continue }
    let tables = data["tables"] as? [String: [[String: Any]]] ?? [:]
    for entry in tables["Localizable"] ?? [] {
        if let key = entry["key"] as? String {
            usedKeys[key] = URL(fileURLWithPath: source).lastPathComponent
        }
    }
}
guard !usedKeys.isEmpty else {
    print("No localized strings found in \(stringsDataFolder.path); was the build run with -emit-localized-strings?")
    exit(1)
}

let catalog = json(catalogURL)
let strings = catalog["strings"] as? [String: [String: Any]] ?? [:]
var problems: [String] = []

for (key, file) in usedKeys.sorted(by: { $0.key < $1.key }) where strings[key] == nil {
    problems.append("missing in the catalog: \"\(key)\" (\(file))")
}
for key in strings.keys.sorted() where usedKeys[key] == nil {
    problems.append("no longer used: \"\(key)\"")
}

/// True when the localization has a translated value, directly or in every plural form.
func isTranslated(_ localization: [String: Any]?) -> Bool {
    guard let localization else { return false }
    if let unit = localization["stringUnit"] as? [String: Any] {
        return unit["state"] as? String == "translated" && !(unit["value"] as? String ?? "").isEmpty
    }
    if let variations = localization["variations"] as? [String: Any],
       let plural = variations["plural"] as? [String: [String: Any]] {
        return plural["other"] != nil && plural.values.allSatisfy { isTranslated($0) }
    }
    return false
}

for (key, entry) in strings.sorted(by: { $0.key < $1.key }) where usedKeys[key] != nil {
    let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
    let missing = languages.filter { !isTranslated(localizations[$0]) }
    if !missing.isEmpty {
        problems.append("not translated into \(missing.joined(separator: ", ")): \"\(key)\"")
    }
}

// English texts use American spelling (#153): the British forms that crept in before.
let british = try! NSRegularExpression(pattern: #"\b(\w*(optimis|recognis|organis|customis|initialis|summaris|prioritis|normalis|synchronis|authoris|minimis|maximis|visualis|personalis|categoris|apologis|realis)(e|es|ed|ing|ation|ations)|behaviours?|colours?|favourites?|cancell(ed|ing)|labell(ed|ing)|centres?|licences?)\b"#,
                                       options: [.caseInsensitive])
for key in usedKeys.keys.sorted() {
    let range = NSRange(key.startIndex..., in: key)
    if let match = british.firstMatch(in: key, range: range), let word = Range(match.range, in: key) {
        problems.append("British spelling \"\(key[word])\" (American English, #153): \"\(key)\"")
    }
}

// German texts have one spelling and one word for each thing (#287, D-147), so a new text can't bring the old mix back.
let german: [(pattern: String, use: String)] = [
    (#"\p{L}…"#, "a space before \"…\""),
    ("[«»]", "„…“"),
    (#"Kurzbefehl|\bMeeting"#, "Tastenkürzel, Besprechung"),
    (#"\b(Drück|Versuch) "#, "Drücke, Versuche"),
]
/// Every text of a localization, also its singular and plural.
func values(_ part: Any?) -> [String] {
    guard let part = part as? [String: Any] else { return [] }
    if let value = part["value"] as? String { return [value] }
    return part.keys.sorted().flatMap { values(part[$0]) }
}
for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
    for text in values((entry["localizations"] as? [String: Any])?["de"]) {
        for rule in german {
            if let match = text.range(of: rule.pattern, options: .regularExpression) {
                problems.append("German \"\(text[match])\", use \(rule.use) (#287): \"\(key)\"")
            }
        }
    }
}

if problems.isEmpty {
    print("All \(usedKeys.count) strings are translated into \(languages.joined(separator: ", ")).")
} else {
    problems.forEach { print($0) }
    print("\(problems.count) translation problem(s). Edit Resources/Localizable.xcstrings (Xcode opens it as a table).")
    exit(1)
}
