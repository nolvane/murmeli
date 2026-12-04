// Dominant language of each line on standard input, one code per line (for run.py, #38).
import Foundation
import NaturalLanguage

while let line = readLine() {
    let text = line.replacingOccurrences(of: "\\n", with: " ")
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.german, .french, .italian, .english]
    recognizer.processString(text)
    print(recognizer.dominantLanguage?.rawValue ?? "und")
}
