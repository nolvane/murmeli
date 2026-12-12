import Foundation
import NaturalLanguage

/// The two checks a reply to a received message needs beyond the rewrite check (#119, D-89): the model test of D-65
/// found a reply that spoke as the message's sender ("wir können Ihnen den 21. Juni anbieten" instead of accepting
/// it), and an Italian instruction to a French message answered in French. Both send the reply back, so the dictation
/// is pasted as it was.
enum ReplyChecks {

    /// First-person offers and proposals, per language, written in lowercase. A reply that makes an offer the message
    /// made and the instruction didn't ask for speaks for the sender.
    static let offerPhrases: [String: [String]] = [
        "de": ["anbieten", "bieten ihnen", "bieten dir", "bieten euch", "können ihnen", "könnten ihnen",
               "schlagen ihnen", "schlage ihnen", "schlagen vor", "schlage vor", "vorschlagen"],
        "fr": ["vous proposer", "vous propose", "vous proposons", "nous pouvons vous", "nous pourrions vous",
               "vous offrir", "je propose", "nous proposons"],
        "it": ["proporle", "proporti", "proporvi", "offrirle", "offrirti", "offrirvi", "le proponiamo",
               "vi proponiamo", "ti propongo", "le propongo", "possiamo offrir"],
        "en": ["we can offer", "we could offer", "i can offer", "i could offer", "offer you", "we propose",
               "i propose", "we suggest", "i suggest", "we would suggest"],
    ]

    /// The reply repeats an offer of the message that the instruction doesn't make: it speaks as the sender.
    static func takesSenderRole(reply: String, message: String, instruction: String, language: String) -> Bool {
        guard let phrases = offerPhrases[language] else { return false }
        let reply = folded(reply), message = folded(message), instruction = folded(instruction)
        return phrases.contains { phrase in
            reply.contains(phrase) && message.contains(phrase) && !instruction.contains(phrase)
        }
    }

    /// The reply, or one of its sentences of four words or more, is in the message's language when the message is in
    /// another language than the reply should be. The rewrite check judges the whole text from eight words on; a reply
    /// to a message in another language is where the model slips, so it is judged sentence by sentence here.
    static func followsMessageLanguage(reply: String, message: String, language: String) -> Bool {
        guard let messageLanguage = dominant(message), messageLanguage != language else { return false }
        if DictationStats.wordCount(of: reply) >= 3, dominant(reply) == messageLanguage { return true }
        return sentences(of: reply).contains { sentence in
            DictationStats.wordCount(of: sentence) >= 4 && dominant(sentence) == messageLanguage
        }
    }

    static func dominant(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = ["de", "fr", "it", "en", "es"].map { NLLanguage(rawValue: $0) }
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue
    }

    static func sentences(of text: String) -> [String] {
        var result: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence { result.append(sentence) }
        }
        return result
    }

    private static func folded(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
    }
}
