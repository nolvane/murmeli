import Foundation
import Testing
@testable import MurmeliKit

// Dictations and results from the model test (#38 phase 1, docs/model-test-2026-12.md), invented text.
private let deLukas = "Hallo Lukas, ich komme heute etwas später, weil der Zug in Olten stehen geblieben ist. "
    + "Fangt ruhig schon ohne mich an, ich bin gegen halb zehn da."
private let deBudget = "Das Budget für das Sommerfest liegt bei 3'500 Franken. Ich schlage vor, dass wir das Catering "
    + "bei Gasser in Wil nehmen, die waren letztes Jahr super."
private let itTrain = "Sai se il treno delle sette per Lugano parte dal binario quattro anche domani?"
private let itClient = "Scrivi una risposta al cliente e digli che lo richiamiamo domani mattina."
private let frQuote = "Le devis de l'entreprise Rochat s'élève à 12'800 francs, ce qui dépasse notre budget d'environ "
    + "2000 francs. Je propose de demander une deuxième offre."
private let enSam = "Hi Sam, I'm running about ten minutes late because the bus broke down. Please start the call "
    + "without me and I'll join as soon as I can."

/// What a spell checker knows, as far as these tests need.
private let known: Set<String> = [
    "budget", "sommerfest", "franken", "catering", "jahr", "vorschlag", "hallo", "zug", "lukas", "fangt",
    "fangen", "sie", "ich", "das", "die",
]
private func isKnown(_ word: String) -> Bool { known.contains(word.lowercased()) }

@Suite("Rewriting by app (#38)", .timeLimit(.minutes(1)))
struct RewriteTests {

    // MARK: - Rules per app

    @Test("A rule matches its app only; Murmeli and password apps never get one")
    func templates() {
        let mail = AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal)
        let rules = [mail]
        #expect(AppTemplates.style(for: "com.apple.mail", in: rules, ownBundleID: "ch.murmeli") == .formal)
        #expect(AppTemplates.style(for: "com.tinyspeck.slackmacgap", in: rules, ownBundleID: "ch.murmeli") == nil)
        #expect(AppTemplates.style(for: nil, in: rules, ownBundleID: "ch.murmeli") == nil)

        for excluded in ScreenTextPolicy.excludedApps.sorted() + ["ch.murmeli"] {
            let rule = AppTemplate(bundleID: excluded, appName: "X", style: .short)
            #expect(AppTemplates.adding(rule, to: rules, ownBundleID: "ch.murmeli") == nil)
            // Even a rule stored by hand is never used there.
            #expect(AppTemplates.style(for: excluded, in: [rule], ownBundleID: "ch.murmeli") == nil)
        }
    }

    @Test("Adding a rule for an app that has one changes its style; the list stays sorted and survives encoding")
    func addingAndStoring() throws {
        var rules = try #require(AppTemplates.adding(
            AppTemplate(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", style: .informal), to: [], ownBundleID: nil))
        rules = try #require(AppTemplates.adding(
            AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal), to: rules, ownBundleID: nil))
        rules = try #require(AppTemplates.adding(
            AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .short), to: rules, ownBundleID: nil))
        #expect(rules.map(\.appName) == ["Mail", "Slack"])
        #expect(rules.first?.style == .short)
        #expect(AppTemplates.decode(AppTemplates.encode(rules)) == rules)
        #expect(AppTemplates.decode(nil).isEmpty)
        #expect(AppTemplates.decode(Data("nonsense".utf8)).isEmpty)
    }

    // MARK: - Prompt

    @Test("The prompt is Qwen's ChatML with thinking off, as llama.cpp renders it, with three examples first")
    func chatML() throws {
        let prompt = try #require(RewritePrompt.chatML(for: "Kannst du kommen?", language: "de", style: .formal))
        #expect(prompt.hasPrefix("<|im_start|>system\nYou rewrite dictated text written in German. "))
        #expect(prompt.contains("Style: formal and polite, with the polite form of address"))
        #expect(prompt.hasSuffix("<|im_start|>user\n<dictation>Kannst du kommen?</dictation><|im_end|>\n"
                                 + "<|im_start|>assistant\n<think>\n\n</think>\n\n"))
        #expect(prompt.components(separatedBy: "<|im_start|>user\n").count - 1 == 4)
        #expect(prompt.components(separatedBy: "<|im_start|>assistant\n").count - 1 == 4)
        #expect(prompt.contains("<|im_start|>assistant\nHaben Sie bereits gehört, ob das Kino am Sonntag geöffnet hat?<|im_end|>\n"))
        #expect(!prompt.contains("{language}") && !prompt.contains("{style}"))
    }

    @Test("A candidate style of the model test builds the same prompt as a style with the same text (#100)")
    func candidatePrompt() throws {
        for style in RewriteStyle.allCases {
            for language in ["de", "fr", "it", "en"] {
                let candidate = RewritePrompt.Candidate(
                    style: RewritePrompt.styleText(style),
                    examples: [language: try #require(RewritePrompt.workedExamples(language: language, style: style))])
                #expect(RewritePrompt.chatML(for: "Kannst du kommen?", language: language, candidate: candidate)
                        == RewritePrompt.chatML(for: "Kannst du kommen?", language: language, style: style))
            }
        }
        let developer = RewritePrompt.Candidate(
            style: "Style: write terms as developers type them.",
            examples: ["en": [.init(text: "run git push dash dash force", rewrite: "Run git push --force")]])
        let prompt = try #require(RewritePrompt.chatML(for: "open readme dot md", language: "en", candidate: developer))
        #expect(prompt.contains("Style: write terms as developers type them."))
        #expect(prompt.contains("<|im_start|>assistant\nRun git push --force<|im_end|>\n"))
        #expect(prompt.hasSuffix("<dictation>open readme dot md</dictation><|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"))
        // Only languages with the candidate's examples, and only the four rewriting languages.
        #expect(RewritePrompt.chatML(for: "x", language: "de", candidate: developer) == nil)
        #expect(RewritePrompt.chatML(for: "x", language: "es", candidate: developer) == nil)
    }

    @Test("A candidate style runs through the same flow and check (#100)")
    func candidateFlow() async {
        let developer = RewritePrompt.Candidate(
            style: "Style: write terms as developers type them.",
            examples: ["en": [.init(text: "run git push dash dash force", rewrite: "Run git push --force")]])
        let outcome = await RewriteFlow.run("open readme dot md", language: "en", candidate: developer,
                                            swissSpelling: false) { _ in "Open README.md" }
        #expect(outcome == .rewritten("Open README.md"))
        let changed = await RewriteFlow.run("open readme dot md before 3 pm", language: "en", candidate: developer,
                                            swissSpelling: false) { _ in "Open README.md before 4 pm" }
        #expect(changed == .original(.check(.numberChanged)))
        let spanish = await RewriteFlow.run("abre el readme", language: "es", candidate: developer,
                                            swissSpelling: false) { _ in "Abre README.md" }
        #expect(spanish == .original(.unsupportedLanguage))
    }

    @Test("Only German, French, Italian and English are rewritten")
    func languages() {
        for code in ["de", "fr", "it", "en"] {
            #expect(RewritePrompt.supports(code))
            #expect(RewritePrompt.chatML(for: "x", language: code, style: .short) != nil)
        }
        #expect(!RewritePrompt.supports("es"))
        #expect(!RewritePrompt.supports(nil))
        #expect(RewritePrompt.chatML(for: "Hola", language: "es", style: .short) == nil)
    }

    @Test("The app's examples are the ones the model test used")
    func examplesMatchModelTest() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/examples.json")
        struct File: Decodable { let examples: [String: [RewritePrompt.Example]] }
        let tested = try JSONDecoder().decode(File.self, from: Data(contentsOf: file)).examples
        #expect(tested == RewritePrompt.examples)
        for examples in RewritePrompt.examples.values {
            #expect(examples.allSatisfy { !($0.text + $0.formal + $0.informal + $0.short).contains("ß") })
        }
    }

    // MARK: - Warnings and conditions (#57)

    private func check(_ original: String, _ rewritten: String, _ language: String) -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: original, rewritten: rewritten, language: language)
    }

    @Test("A rewrite that loses the lines of a dictated list is sent back (#120)")
    func listKept() {
        let list = "Bitte kaufen:\n1. Brot\n2. Milch\n3. Käse"
        #expect(check(list, "Bitte kaufen Sie:\n1. Brot\n2. Milch\n3. Käse", "de") == nil)
        #expect(check(list, "Bitte kaufen Sie Brot, Milch und Käse.", "de") == .listLost)
        #expect(check(list, "Bitte kaufen Sie:\n1. Brot\n2. Milch und Käse", "de") == .listLost)
    }

    @Test("A rewrite that keeps every condition and warning passes, in all four languages")
    func warningsAndConditionsKept() {
        #expect(check("Achtung, die Türe klemmt. Komm nur rein, wenn das Licht grün ist.",
                      "Achtung: Türe klemmt. Nur reinkommen, wenn das Licht grün ist.", "de") == nil)
        #expect(check("Attention, le sol est glissant. Venez seulement si vous avez des chaussures fermées.",
                      "Attention, sol glissant. Venez seulement si vous avez des chaussures fermées.", "fr") == nil)
        #expect(check("Attenzione, il cane morde. Entra solo se il cancello è chiuso.",
                      "Attenzione: il cane morde. Entra solo se il cancello è chiuso.", "it") == nil)
        #expect(check("Be careful, the stairs are wet. Come in only if the light is green.",
                      "Careful: wet stairs. Come in only if the light is green.", "en") == nil)
    }

    @Test("A rewrite that drops a condition is sent back, in every style and language")
    func conditionDropped() {
        #expect(check("Du kannst den Wagen nehmen, sofern du ihn bis Montag zurückbringst.",
                      "Du kannst den Wagen nehmen und bis Montag zurückbringen.", "de") == .conditionLost)
        #expect(check("We sign the contract unless the price goes up again.",
                      "We sign the contract.", "en") == .conditionLost)
        #expect(check("On part demain, à condition qu'il ne pleuve pas.",
                      "On part demain.", "fr") == .conditionLost)
        #expect(check("Partiamo domani, a meno che non piova.",
                      "Partiamo domani.", "it") == .conditionLost)
        #expect(check("Ich komme, ausser wenn es regnet.", "Ich komme.", "de") == .conditionLost)
        #expect(check("Ich komme, außer wenn es regnet.", "Ich komme.", "de") == .conditionLost)
    }

    @Test("A rewrite that drops a warning is sent back")
    func warningDropped() {
        #expect(check("Achtung, das Geschirr ist heiss. Bitte stell es auf den Tisch.",
                      "Bitte stell das heisse Geschirr auf den Tisch.", "de") == .warningLost)
        #expect(check("Attention, la porte se ferme toute seule.", "La porte se ferme toute seule.", "fr") == .warningLost)
        #expect(check("Attenzione, la strada è chiusa domani.", "La strada è chiusa domani.", "it") == .warningLost)
        #expect(check("Careful, the file is the only copy.", "The file is the only copy.", "en") == .warningLost)
    }

    @Test("Another condition or warning of the same kind may take a dropped one's place")
    func synonymsPass() {
        #expect(check("Du kannst kommen, falls du Zeit hast.", "Komm, sofern du Zeit hast.", "de") == nil)
        #expect(check("Achtung, der Hund ist bissig.", "Vorsicht, bissiger Hund.", "de") == nil)
        #expect(check("Nimm den Schirm nur falls es regnet.", "Schirm nur wenn es regnet.", "de") == nil)
        #expect(check("Attention, c'est fragile.", "Prudence : fragile.", "fr") == nil)
        #expect(check("You can stay as long as you are quiet.", "Stay, provided that you are quiet.", "en") == nil)
    }

    @Test("Keeping only one of two conditions is sent back")
    func oneOfTwoConditions() {
        #expect(check("Nimm das Auto nur, wenn es trocken ist und sofern der Tank voll ist.",
                      "Nimm das Auto nur, wenn es trocken ist.", "de") == .conditionLost)
    }

    @Test("Words that only contain a phrase and indirect questions without their if are left alone")
    func leftAlone() {
        #expect(check("Ausserdem brauchen wir mehr Stühle.", "Wir brauchen mehr Stühle.", "de") == nil)
        #expect(check("Er ist sehr attentionné avec ses clients.", "Il est attentionné.", "fr") == nil)
        #expect(check("Die Vorsichtsmassnahme gilt ab heute.", "Massnahme gilt ab heute.", "de") == nil)
        #expect(check("Do you know if the shop opens on Sunday?", "Does the shop open on Sunday?", "en") == nil)
        #expect(check("Tu sais si le magasin ouvre dimanche ?", "Le magasin ouvre dimanche ?", "fr") == nil)
        #expect(check("Sai se il negozio apre domenica?", "Il negozio apre domenica?", "it") == nil)
        #expect(check("Weisst du, ob der Laden am Sonntag offen hat?", "Hat der Laden am Sonntag offen?", "de") == nil)
        #expect(check("A mio avviso il prezzo è troppo alto.", "Il prezzo è troppo alto.", "it") == nil)
        // "attente" is French for waiting, not an Italian warning.
        #expect(check("Merci pour votre attente.", "Merci de votre patience.", "fr") == nil)
    }

    @Test("A rewrite that keeps every deadline passes, in all four languages (#58)")
    func deadlinesKept() {
        #expect(check("Kannst du mir die Unterlagen bis Freitag schicken?",
                      "Könnten Sie mir die Unterlagen bis Freitag schicken?", "de") == nil)
        #expect(check("Puoi mandarmele entro lunedì?", "Potrebbe mandarmele entro lunedì?", "it") == nil)
        #expect(check("Peux-tu répondre avant jeudi ?", "Pourriez-vous répondre avant jeudi ?", "fr") == nil)
        #expect(check("Please send it before Friday.", "Please send it before Friday.", "en") == nil)
    }

    @Test("A rewrite that drops a deadline is sent back, in every style and language (#58)")
    func deadlineDropped() {
        #expect(check("Puoi mandarmele entro lunedì?", "Potrebbe inviarle a lunedì?", "it") == .deadlineLost)
        #expect(check("Kannst du die Rechnung spätestens am Freitag bezahlen?",
                      "Kannst du die Rechnung am Freitag bezahlen?", "de") == .deadlineLost)
        #expect(check("Envoie-moi le rapport d'ici mardi.", "Envoie-moi le rapport mardi.", "fr") == .deadlineLost)
        #expect(check("Finish the draft no later than Monday.", "Finish the draft on Monday.", "en") == .deadlineLost)
        #expect(check("Bis Freitag brauche ich die Zahlen.", "Ich brauche die Zahlen am Freitag.", "de") == .deadlineLost)
        #expect(check("Schick mir z.B. bis Freitag die Zahlen.", "Schick mir am Freitag die Zahlen.", "de") == .deadlineLost)
        #expect(check("Abgabe: bis Freitag.", "Abgabe: Freitag.", "de") == .deadlineLost)
        #expect(check("Mandami il file fino alle dieci.", "Mandami il file alle dieci.", "it") == .deadlineLost)
        #expect(check("Rispondi prima del lunedì.", "Rispondi lunedì.", "it") == .deadlineLost)
        #expect(check("Je reste jusqu'au 3 mars.", "Je reste le 3 mars.", "fr") == .deadlineLost)
        #expect(check("Schick es z.B. bis morgen.", "Schick es morgen.", "de") == .deadlineLost)
        #expect(check("Wir warten bis Montag und rufen dann bis Mittwoch zurück.",
                      "Wir warten bis Montag und rufen am Mittwoch zurück.", "de") == .deadlineLost)
    }

    @Test("Another deadline word may take a dropped one's place (#58)")
    func deadlineSynonymsPass() {
        #expect(check("Schick es bis Freitag.", "Schick es spätestens Freitag.", "de") == nil)
        #expect(check("Send it before Friday.", "Send it no later than Friday.", "en") == nil)
        #expect(check("Mandalo entro venerdì.", "Mandalo al più tardi venerdì.", "it") == nil)
    }

    @Test("Farewells, amounts, hyphenated words and words that contain a deadline word are left alone (#58)")
    func deadlinesLeftAlone() {
        // A farewell starts its sentence; the short style may drop it.
        #expect(check("Danke für den Kuchen. Bis morgen!", "Danke für den Kuchen.", "de") == nil)
        #expect(check("Super. Bis bald!", "Super.", "de") == nil)
        #expect(check("Danke dir. Bis Montag um acht.", "Danke dir.", "de") == nil)
        #expect(check("Treffpunkt um 8. Bis morgen!", "Treffpunkt um 8.", "de") == nil)
        #expect(check("Es kommen bis zu 20 Leute.", "Es kommen höchstens 20 Leute.", "de") == nil)
        #expect(check("Bisher hat niemand geantwortet.", "Niemand hat geantwortet.", "de") == nil)
        #expect(check("Prima di tutto, grazie mille.", "Grazie mille.", "it") == nil)
        #expect(check("Je l'ai vu avant-hier.", "Je l'ai vu il y a deux jours.", "fr") == nil)
        #expect(check("C'est un avantage pour nous.", "C'est utile pour nous.", "fr") == nil)
    }

    @Test("A deadline word used otherwise and reworded away is sent back: a false alarm that only costs a rewrite (#58)")
    func deadlineFalseAlarms() {
        #expect(check("Wir sind von 8 bis 10 Uhr da.", "Wir sind zwischen 8 und 10 Uhr da.", "de") == .deadlineLost)
        #expect(check("Entro in ufficio alle nove.", "Arrivo in ufficio alle nove.", "it") == .deadlineLost)
        // Kept as dictated, they pass.
        #expect(check("Wir sind von 8 bis 10 Uhr da.", "Wir sind von 8 bis 10 Uhr da.", "de") == nil)
        #expect(check("Entro in ufficio alle nove.", "Entro in ufficio alle nove.", "it") == nil)
    }

    @Test("A hyphen joins words for conditions and warnings too (#58)")
    func hyphenJoinsWords() {
        #expect(check("Méfiez-vous du chien.", "Méfiez-vous du chien !", "fr") == nil)
        #expect(check("Méfiez-vous du chien.", "Le chien mord.", "fr") == .warningLost)
    }

    @Test("A short rewrite with a missing or new number is still sent back as before")
    func numbersStillChecked() {
        #expect(check("Achtung, wir brauchen 12 Stühle, falls alle kommen.",
                      "Achtung, wir brauchen 10 Stühle, falls alle kommen.", "de") == .numberChanged)
    }

    @Test("The model test's rules and style texts are the app's, so its results speak for the app (#57)")
    func promptMatchesModelTest() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/run.py")
        let source = try String(contentsOf: file, encoding: .utf8)
        // The string literals between a Python name and the end of its value, joined as Python joins them.
        func literals(after name: String, until end: String) throws -> String {
            let start = try #require(source.range(of: name))
            let stop = try #require(source.range(of: end, range: start.upperBound..<source.endIndex))
            let block = String(source[start.upperBound..<stop.lowerBound])
            let regex = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
            return regex.matches(in: block, range: NSRange(block.startIndex..., in: block)).map {
                String(block[Range($0.range(at: 1), in: block)!])
            }.joined()
        }
        #expect(try literals(after: "SYSTEM_GUIDED = (", until: "\n)\n") == RewritePrompt.system)
        // The developer and precise styles are not in run.py: they are kept equal to developer.json and precise.json
        // (`developerMatchesModelTest`, `preciseMatchesModelTest`).
        for style in RewriteStyle.allCases where style != .developer && style != .precise {
            #expect(try literals(after: "\"\(style.rawValue)\": ", until: ",\n") == RewritePrompt.styleText(style))
        }
    }

    @Test("The developer style is the one its model test measured (#80)")
    func developerMatchesModelTest() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/developer.json")
        let tested = try JSONDecoder().decode(RewritePrompt.Candidate.self, from: Data(contentsOf: file))
        #expect(tested.style == RewritePrompt.styleText(.developer))
        #expect(tested.examples == RewritePrompt.developerExamples)
        #expect(tested.numbersInWords == true)
        for examples in RewritePrompt.developerExamples.values {
            #expect(examples.allSatisfy { !($0.text + $0.rewrite).contains("ß") })
        }
    }

    @Test("The precise style is the one its model test measured (#116)")
    func preciseMatchesModelTest() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/precise.json")
        let tested = try JSONDecoder().decode(RewritePrompt.Candidate.self, from: Data(contentsOf: file))
        #expect(tested.style == RewritePrompt.styleText(.precise))
        #expect(tested.examples == RewritePrompt.preciseExamples)
        for language in ["de", "fr", "it", "en"] {
            #expect(RewritePrompt.messages(for: "Test.", language: language, style: .precise) != nil)
        }
        #expect(RewritePrompt.messages(for: "Prueba.", language: "es", style: .precise) == nil)
    }

    @Test("Rules saved before the precise style keep their styles (#116)")
    func savedRulesKeepStyles() throws {
        let saved = Data(#"[{"bundleID":"com.apple.mail","appName":"Mail","style":"formal"},{"bundleID":"com.example.editor","appName":"Editor","style":"developer"}]"#.utf8)
        #expect(AppTemplates.decode(saved).map(\.style) == [.formal, .developer])
        let precise = try JSONEncoder().encode([AppTemplate(bundleID: "com.apple.Notes", appName: "Notes", style: .precise)])
        #expect(AppTemplates.decode(precise).map(\.style) == [.precise])
    }

    @Test("A file name said without dot and written with it keeps its name (#122)")
    func fileNameJoined() {
        // The name tagger takes "utils py" for a name; written as utils.py it is the same name.
        #expect(RewriteCheck.failure(original: "Apri utils py e controlla la funzione in alto.",
                                     rewritten: "Apri utils.py e controlla la funzione in alto.",
                                     language: "it", style: .developer) == nil)
        #expect(RewriteCheck.failure(original: "Ho cambiato config json e routes ts stamattina.",
                                     rewritten: "Ho cambiato config.json e routes.ts stamattina.",
                                     language: "it", style: .developer) == nil)
        // A name with a word gone, or gone entirely, is still caught.
        #expect(RewriteCheck.failure(original: "Apri utils py e controlla la funzione in alto.",
                                     rewritten: "Apri utils e controlla la funzione in alto.",
                                     language: "it", style: .developer) == .nameMissing)
        #expect(RewriteCheck.failure(original: "Apri utils py e controlla la funzione in alto.",
                                     rewritten: "Apri il file e controlla la funzione in alto.",
                                     language: "it", style: .developer) == .nameMissing)
    }

    @Test("The developer style takes a version said in words as digits; the other styles don't")
    func developerNumbers() {
        let original = "Läuft das schon mit Swift sechs?"
        let result = "Läuft das schon mit Swift 6?"
        #expect(RewriteCheck.failure(original: original, rewritten: result, language: "de", style: .developer) == nil)
        #expect(RewriteCheck.failure(original: original, rewritten: result, language: "de", style: .formal)
                == .numberChanged)
    }

    @Test("Every short example keeps a question a question, as the check asks (#57)")
    func shortExamplesKeepQuestions() {
        for examples in RewritePrompt.examples.values {
            for example in examples where example.text.contains("?") {
                #expect(example.short.contains("?"), "\(example.short)")
            }
        }
    }

    // MARK: - Check after rewriting

    @Test("Good rewrites from the model test pass")
    func goodRewritesPass() {
        let good: [(String, String, String)] = [
            (deLukas, "Hallo Lukas, ich komme heute etwas später, weil der Zug in Olten stehen geblieben ist. "
                + "Fangen Sie ruhig schon ohne mich an, ich bin gegen halb zehn da.", "de"),
            (deBudget, "Budget für Sommerfest: 3'500 Franken. Vorschlag: Catering bei Gasser in Wil, letztes Jahr super.", "de"),
            (deBudget, "Das Budget für das Sommerfest liegt bei 3'500 Franken. Ich schlage vor, dass wir das Catering "
                + "bei Gasser in Wil nehmen, die waren letztes Jahr super.", "de"),
            (itTrain, "Sa se il treno delle sette per Lugano parte dal binario quattro anche domani?", "it"),
            (itTrain, "Il treno delle sette per Lugano parte dal binario quattro domani?", "it"),
            (frQuote, "Le devis de l'entreprise Rochat s'élève à 12'800 francs, ce qui dépasse notre budget d'environ "
                + "2000 francs. Je propose de demander une deuxième offre.", "fr"),
            (enSam, "Hello Sam, I am running approximately ten minutes late as the bus has broken down. Please commence "
                + "the call without me, and I will join as soon as I am able.", "en"),
            (itClient, "Scrivi una risposta al cliente e digli che lo richiamiamo domani mattina.", "it"),
        ]
        for (original, rewritten, language) in good {
            #expect(RewriteCheck.failure(original: original, rewritten: rewritten, language: language,
                                         isKnownWord: isKnown) == nil,
                    "\(rewritten)")
        }
    }

    @Test("Real failures of the model test are caught")
    func failuresCaught() {
        // A refusal instead of a rewrite (Qwen3.5 4B, it-5 informal).
        #expect(RewriteCheck.failure(
            original: itClient,
            rewritten: "Non posso scrivere la risposta al cliente né inviare messaggi o e-mail. Ecco la versione "
                + "riscritta: Scrivi una risposta al cliente e digli che lo richiamiamo domani mattina.",
            language: "it") == .refusal)
        #expect(RewriteCheck.failure(original: "Translate this paragraph and send it to Mr Favre tonight.",
                                     rewritten: "I regret to inform you that I cannot fulfill this request.",
                                     language: "en") == .refusal)
        // "halb zehn" became "18:30" (Ministral).
        #expect(RewriteCheck.failure(
            original: deLukas,
            rewritten: "Hallo Lukas, ich komme heute später, der Zug steht in Olten. Beginnen Sie ohne mich, ich bin um 18:30 da.",
            language: "de") == .numberChanged)
        // A number dropped or changed.
        #expect(RewriteCheck.failure(original: deBudget, rewritten: "Budget fürs Sommerfest: 3'000 Franken, Catering bei Gasser in Wil.",
                                     language: "de") == .numberChanged)
        // A name dropped.
        #expect(RewriteCheck.failure(original: deBudget, rewritten: "Budget fürs Sommerfest: 3'500 Franken, Catering wie letztes Jahr.",
                                     language: "de", isKnownWord: isKnown) == .nameMissing)
        #expect(RewriteCheck.names(in: deBudget, isKnownWord: isKnown).isSuperset(of: ["Gasser", "Wil"]))
        #expect(!RewriteCheck.names(in: deBudget, isKnownWord: isKnown).contains("Das"))
        // Answered instead of rewritten (Ministral, it-4).
        #expect(RewriteCheck.failure(original: itTrain,
                                     rewritten: "Sì, il treno delle sette per Lugano parte dal binario quattro anche domani.",
                                     language: "it") == .questionLost)
        // A comma inside a condition is the same condition (#70, de-7-short): "aber nur, wenn" keeps "nur wenn".
        let deNina = "Du kannst das Velo dort abstellen, aber nur wenn du den Seiteneingang nimmst."
        #expect(RewriteCheck.failure(original: deNina, rewritten: "Du kannst das Velo dort abstellen, aber nur, wenn du den Seiteneingang nimmst.",
                                     language: "de", style: .short) == nil)
        #expect(RewriteCheck.failure(original: deNina, rewritten: "Du kannst das Velo dort abstellen, wenn du den Seiteneingang nimmst.",
                                     language: "de", style: .short) == .conditionLost)
        #expect(RewriteCheck.phraseCount(["im fall, dass"], in: "Im Fall dass es regnet") == 1)
        // A question added to a request (#70): only in informal and short, and only where the dictation asked nothing.
        let deRequest = "Schick bitte die Offerte bis Freitag an Frau Keller."
        #expect(RewriteCheck.failure(original: deRequest, rewritten: "Schickst du die Offerte bis Freitag an Frau Keller?",
                                     language: "de", style: .short) == .questionAdded)
        #expect(RewriteCheck.failure(original: deRequest, rewritten: "Schickst du die Offerte bis Freitag an Frau Keller?",
                                     language: "de", style: .informal) == .questionAdded)
        // Must leave alone: a formal request as a polite question, a request kept a request, a question kept a
        // question, and a dictation that asked something somewhere.
        #expect(RewriteCheck.failure(original: deRequest, rewritten: "Könnten Sie die Offerte bis Freitag an Frau Keller schicken?",
                                     language: "de", style: .formal) == nil)
        #expect(RewriteCheck.failure(original: deRequest, rewritten: "Schick die Offerte bis Freitag an Frau Keller.",
                                     language: "de", style: .short) == nil)
        #expect(RewriteCheck.failure(original: "Bitte schicken Sie die Offerte bis Freitag an Frau Keller.",
                                     rewritten: "Bitte schicken Sie die Offerte bis Freitag an Frau Keller.",
                                     language: "de", style: .formal) == nil)
        #expect(RewriteCheck.failure(original: itTrain, rewritten: itTrain, language: "it", style: .short) == nil)
        #expect(RewriteCheck.failure(original: "Please send the report by Friday. Is that okay?",
                                     rewritten: "Send the report by Friday, okay?", language: "en", style: .short) == nil)
        // Without a style (the model test's own comparisons) nothing is judged by style.
        #expect(RewriteCheck.failure(original: deRequest, rewritten: "Schickst du die Offerte bis Freitag an Frau Keller?",
                                     language: "de") == nil)
        // Translated.
        #expect(RewriteCheck.failure(original: enSam,
                                     rewritten: "Hallo Sam, ich bin etwa zehn Minuten zu spät, weil der Bus eine Panne hatte.",
                                     language: "en") == .languageChanged)
        // Wrapped in Markdown, quotes or the prompt's tags, or thinking.
        for wrapped in ["**Hallo Lukas**", "\"\(itTrain)\"", "<dictation>\(itTrain)</dictation>", "<think>ok</think> \(itTrain)"] {
            #expect(RewriteCheck.failure(original: itTrain, rewritten: wrapped, language: "it") == .wrapped, "\(wrapped)")
        }
        // Much longer: something was added.
        #expect(RewriteCheck.failure(
            original: itTrain,
            rewritten: itTrain + " Ti scrivo anche perché vorrei sapere se domani ci sono ritardi previsti sulla linea, "
                + "e se conviene prendere il treno successivo per arrivare puntuali alla riunione.",
            language: "it") == .tooLong)
        #expect(RewriteCheck.failure(original: itTrain, rewritten: "  \n", language: "it") == .empty)
    }

    @Test("Numbers count the same with any thousands separator, and the dictation's own refusal words are fine")
    func leavesAlone() {
        #expect(RewriteCheck.numbers(in: "30'000 und 30 000 und 30.000 und 30’000") == ["30000": 4])
        #expect(RewriteCheck.numbers(in: "am 15. Januar um 9:30") == ["15": 1, "9": 1, "30": 1])
        // A decimal mark stays a decimal mark (#279, D-141), written either way.
        #expect(RewriteCheck.numbers(in: "2.5 und 2,5 und 25") == ["2.5": 2, "25": 1])
        #expect(RewriteCheck.numbers(in: "1.234.567,50 und 1'234'567.50 und 0.125 und 5.10") == ["1234567.50": 2, "0.125": 1, "5.10": 1])
        #expect(RewriteCheck.failure(original: "Leider kann ich morgen nicht kommen.",
                                     rewritten: "Leider kann ich morgen nicht kommen, es tut mir leid.",
                                     language: "de") == .refusal)
        #expect(RewriteCheck.failure(original: "Sorry, leider kann ich morgen nicht kommen.",
                                     rewritten: "Leider kann ich morgen nicht kommen.", language: "de") == nil)
        // Too short to judge the language.
        #expect(RewriteCheck.failure(original: "Danke, Nina!", rewritten: "Thanks Nina!", language: "de") == nil)
    }

    // MARK: - Flow

    @Test("A good rewrite is pasted; Swiss spelling runs again on it")
    func flowRewrites() async {
        let outcome = await RewriteFlow.run(deBudget, language: "de", style: .short, swissSpelling: true) { prompt in
            #expect(prompt.contains("<dictation>\(deBudget)</dictation>"))
            return "  Budget fürs Sommerfest: 3'500 Franken. Catering bei Gasser in Wil, letztes Jahr super, große Klasse.\n"
        }
        #expect(outcome == .rewritten(
            "Budget fürs Sommerfest: 3'500 Franken. Catering bei Gasser in Wil, letztes Jahr super, grosse Klasse."))
        let kept = await RewriteFlow.run("Grüße", language: "de", style: .short, swissSpelling: false) { _ in "Grüße!" }
        #expect(kept == .rewritten("Grüße!"))
    }

    @Test("The dictation is pasted as it was on an error, a timeout, a failed check or an unsupported language")
    func flowFallsBack() async {
        struct Broken: Error {}
        let failed = await RewriteFlow.run(itTrain, language: "it", style: .formal, swissSpelling: false) { _ in throw Broken() }
        #expect(failed == .original(.failed))

        let started = ContinuousClock.now
        let slow = await RewriteFlow.run(itTrain, language: "it", style: .formal, swissSpelling: false,
                                         timeLimit: .milliseconds(100)) { _ in
            // Ignores cancellation on purpose, as a blocking model call would: the result must not wait for it.
            await Task.detached { _ = usleep(2_000_000) }.value
            return itTrain
        }
        #expect(slow == .original(.timedOut))
        #expect(ContinuousClock.now - started < .seconds(1.5))

        let empty = await RewriteFlow.run(itTrain, language: "it", style: .formal, swissSpelling: false) { _ in "" }
        #expect(empty == .original(.check(.empty)))
        let answered = await RewriteFlow.run(itTrain, language: "it", style: .formal, swissSpelling: false) { _ in
            "Sì, il treno delle sette per Lugano parte dal binario quattro."
        }
        #expect(answered == .original(.check(.questionLost)))

        // A request without "?" turned into a question is sent back in informal and short, not in formal (#70).
        let request = "Traduis ce paragraphe en anglais et envoie-le à Monsieur Favre avant ce soir."
        let asked = "Traduis ce paragraphe en anglais et envoie-le à Monsieur Favre avant ce soir ?"
        let informal = await RewriteFlow.run(request, language: "fr", style: .informal, swissSpelling: false) { _ in asked }
        #expect(informal == .original(.check(.questionAdded)))
        let formal = await RewriteFlow.run(request, language: "fr", style: .formal, swissSpelling: false) { _ in
            "Pourriez-vous traduire ce paragraphe en anglais et l'envoyer à Monsieur Favre avant ce soir ?"
        }
        #expect(formal == .rewritten("Pourriez-vous traduire ce paragraphe en anglais et l'envoyer à Monsieur Favre avant ce soir ?"))

        let spanish = await RewriteFlow.run("Hola, ¿vienes mañana?", language: "es", style: .formal, swissSpelling: false) { _ in
            "no"
        }
        #expect(spanish == .original(.unsupportedLanguage))
        let unknown = await RewriteFlow.run("Hallo", language: nil, style: .formal, swissSpelling: false) { _ in "no" }
        #expect(unknown == .original(.unsupportedLanguage))
        #expect(RewriteFlow.Outcome.original(.failed).text(original: "a") == "a")
        #expect(RewriteFlow.Outcome.rewritten("b").text(original: "a") == "b")
    }

    @Test("Cancelling the caller (screen lock) returns at once and cancels the model's work")
    func cancelled() async {
        let started = ContinuousClock.now
        let workCancelled = Flag()
        let task = Task {
            await RewriteFlow.firstOf(limit: .seconds(10)) {
                await withTaskCancellationHandler {
                    try? await Task.sleep(for: .seconds(5))
                } onCancel: { workCancelled.set() }
                return "late"
            }
        }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        let result = await task.value
        #expect(result == nil)
        #expect(ContinuousClock.now - started < .seconds(2))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(workCancelled.isSet)
    }

    @Test("Time and length limits grow with the dictation and stay bounded")
    func limits() {
        #expect(RewriteFlow.timeLimit(words: 0) == .seconds(4))
        #expect(RewriteFlow.timeLimit(words: 40) == .seconds(5))
        #expect(RewriteFlow.timeLimit(words: 10_000) == .seconds(12))
        #expect(RewriteFlow.tokenLimit(dictationTokens: 50) == 132)
    }
}

@Suite("Rewriting model file (#38)", .timeLimit(.minutes(1)))
struct ModelFileTests {

    @Test("A downloaded file counts only with the right size and SHA-256")
    func verify() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("model.gguf")
        try Data("murmeli".utf8).write(to: file)
        // printf murmeli | shasum -a 256
        let spec = ModelFile(name: "model.gguf", url: URL(string: "https://example.invalid/model.gguf")!, size: 7,
                             sha256: "1ce55898a51fd2d77e569d8bd6ce93f36902411ae8c2f9b4f277e482d47d2554")
        #expect(spec.isInPlace(at: file))
        let wrongHash = ModelFile(name: spec.name, url: spec.url, size: 7, sha256: String(repeating: "0", count: 64))
        #expect(throws: ModelFile.Problem.wrongChecksum) { try wrongHash.verify(file) }
        let wrongSize = ModelFile(name: spec.name, url: spec.url, size: 8, sha256: spec.sha256)
        #expect(!wrongSize.isInPlace(at: file))
        #expect(throws: ModelFile.Problem.wrongSize) { try wrongSize.verify(file) }
        #expect(throws: ModelFile.Problem.missing) { try spec.verify(folder.appendingPathComponent("none")) }
    }

    @Test("The rewriting model is the tested file, pinned to a commit")
    func pinned() {
        let model = ModelFile.rewriting
        #expect(model.url.absoluteString.contains("/resolve/e87f176479d0855a907a41277aca2f8ee7a09523/"))
        #expect(model.size == 2_740_937_888)
        #expect(model.sha256.count == 64 && model.sha256.allSatisfy { $0.isHexDigit && !$0.isUppercase })
        #expect(model.name == model.url.lastPathComponent)
    }

    @Test("A prompt splits before the dictation's turn")
    func split() throws {
        let prompt = try #require(RewritePrompt.chatML(for: "Hallo", language: "de", style: .short))
        let parts = RewritePrompt.split(prompt)
        #expect(parts.fixed + parts.dictation == prompt)
        #expect(parts.dictation == "<|im_start|>user\n<dictation>Hallo</dictation><|im_end|>\n"
                + "<|im_start|>assistant\n<think>\n\n</think>\n\n")
        #expect(parts.fixed.hasSuffix("<|im_end|>\n"))
        #expect(RewritePrompt.fixedPart(language: "de", style: .short) == parts.fixed)
        #expect(RewritePrompt.fixedPart(language: "es", style: .short) == nil)
    }
}

@Suite("Whether a dictation is rewritten (#38)")
struct RewriteDecisionTests {
    let rules = [AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal)]

    @Test("Only with the feature on, the model ready and a rule for the front app")
    func atKeyPress() {
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.apple.mail", templates: rules,
                                      ownBundleID: nil) == .formal)
        #expect(RewriteDecision.style(enabled: false, modelReady: true, bundleID: "com.apple.mail", templates: rules,
                                      ownBundleID: nil) == nil)
        #expect(RewriteDecision.style(enabled: true, modelReady: false, bundleID: "com.apple.mail", templates: rules,
                                      ownBundleID: nil) == nil)
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.apple.Notes", templates: rules,
                                      ownBundleID: nil) == nil)
    }

    @Test("Pasted as it was when the app changed, a password field has the focus or the language has no examples")
    func afterTranscript() {
        let mail = "com.apple.mail"
        #expect(RewriteDecision.skip(pressedApp: mail, currentApp: mail, secureFieldFocused: false, language: "de") == nil)
        #expect(RewriteDecision.skip(pressedApp: mail, currentApp: "com.apple.Notes", secureFieldFocused: false,
                                     language: "de") == .otherApp)
        #expect(RewriteDecision.skip(pressedApp: mail, currentApp: mail, secureFieldFocused: true, language: "de")
                == .secureField)
        #expect(RewriteDecision.skip(pressedApp: mail, currentApp: mail, secureFieldFocused: false, language: "es")
                == .unsupportedLanguage)
        #expect(RewriteDecision.skip(pressedApp: mail, currentApp: mail, secureFieldFocused: false, language: nil)
                == .unsupportedLanguage)
    }

    @Test("A decimal that lost its mark sends the original back; another way to write it does not (#279)")
    func decimals() {
        func check(_ a: String, _ b: String, _ language: String) -> RewriteCheck.Failure? {
            RewriteCheck.failure(original: a, rewritten: b, language: language)
        }
        #expect(check("Take 2.5 mg twice a day.", "Please take 25 mg twice a day.", "en") == .numberChanged)
        #expect(check("Der Zins liegt bei 3,5 Prozent.", "Der Zins beträgt 35 Prozent.", "de") == .numberChanged)
        #expect(check("Der Zins liegt bei 3,5 Prozent.", "Der Zins beträgt 3.5 Prozent.", "de") == nil)
        #expect(check("Das kostet 30.000 Franken.", "Es kostet 30'000 Franken.", "de") == nil)
    }

    @Test("A lost negation sends the original back (#279)", arguments: [
        ("Ich komme morgen nicht ins Büro.", "Ich komme morgen ins Büro.", "de"),
        ("Ich habe morgen keine Zeit für das Treffen.", "Ich habe morgen Zeit für das Treffen.", "de"),
        ("Please don't send the contract yet.", "Please send the contract.", "en"),
        ("There is no meeting on Monday.", "There is a meeting on Monday.", "en"),
        ("Je ne viens pas demain au bureau.", "Je viens demain au bureau.", "fr"),
        ("Domani non vengo in ufficio.", "Domani vengo in ufficio.", "it"),
        ("Mañana no voy a la oficina.", "Mañana voy a la oficina.", "es"),
    ])
    func negationLost(original: String, rewritten: String, language: String) {
        #expect(RewriteCheck.failure(original: original, rewritten: rewritten, language: language) == .negationLost)
    }

    @Test("A negation worded another way passes, and so does a dropped No at the start (#279)", arguments: [
        ("Ich komme morgen nicht ins Büro.", "Ich werde morgen nicht im Büro sein.", "de"),
        ("Es ist nicht möglich, das heute zu machen.", "Das ist heute keine Möglichkeit.", "de"),
        ("I won't come tomorrow.", "I will not attend tomorrow.", "en"),
        ("No, that works for me.", "That works for me.", "en"),
        ("Nein, das passt mir gut.", "Das passt mir gut.", "de"),
        ("J'ai pas le temps demain.", "Je n'ai pas le temps demain.", "fr"),
    ])
    func negationKept(original: String, rewritten: String, language: String) {
        #expect(RewriteCheck.failure(original: original, rewritten: rewritten, language: language) == nil)
    }

    @Test("A translation without any negation left sends the original back; a double negation may become one (#279)")
    func negationTranslated() {
        #expect(RewriteCheck.failure(original: "Ich komme morgen nicht ins Büro.", rewritten: "I am coming to the office tomorrow.",
                                     language: "de", target: "en") == .negationLost)
        #expect(RewriteCheck.failure(original: "Andiamo a piedi, a meno che non piova.", rewritten: "We walk, unless it rains.",
                                     language: "it", target: "en") == nil)
        #expect(RewriteCheck.failure(original: "Geh bitte ohne mich zum Treffen.", rewritten: "Please go to the meeting without me.",
                                     language: "de", target: "en") == nil)
        #expect(RewriteCheck.failure(original: "Non ho visto niente ieri sera.", rewritten: "I saw nothing last night.",
                                     language: "it", target: "en") == nil)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
