import Foundation
import NaturalLanguage

struct SemanticInsights {
    let vector: [Float]
    let language: String
    let tags: [String]
}

/// On-device Apple NaturalLanguage engine using Neural Engine sentence/word embeddings
/// and NLTagger named-entity extraction — zero external LLM API calls.
final class SemanticEngine {
    static let shared = SemanticEngine()

    private let sentenceEmbedding = NLEmbedding.sentenceEmbedding(for: .english)
    private let wordEmbedding = NLEmbedding.wordEmbedding(for: .english)

    private init() {}

    func embedText(_ text: String) -> [Float] {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let sample = String(cleaned.prefix(512))

        if let sentenceEmbedding, let vec = sentenceEmbedding.vector(for: sample) {
            return vec.map { Float($0) }
        }
        if let wordEmbedding {
            // Fallback: average word vectors
            let tokens = sample
                .lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 2 }
            var accum: [Double] = []
            var count = 0
            for tok in tokens.prefix(24) {
                if let wv = wordEmbedding.vector(for: tok) {
                    if accum.isEmpty {
                        accum = wv
                    } else {
                        for i in 0..<min(accum.count, wv.count) {
                            accum[i] += wv[i]
                        }
                    }
                    count += 1
                }
            }
            if count > 0 {
                let inv = 1.0 / Double(count)
                return accum.map { Float($0 * inv) }
            }
        }
        return []
    }

    func analyze(_ text: String, allowEmbedding: Bool) -> SemanticInsights {
        let sample = String(text.prefix(600))
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let lang = recognizer.dominantLanguage?.rawValue.uppercased() ?? "EN"

        var extracted: [String] = []
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = sample
        let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .joinNames]
        tagger.enumerateTags(in: sample.startIndex..<sample.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
            if let tag, tag == .personalName || tag == .organizationName || tag == .placeName {
                let ent = String(sample[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if ent.count >= 2 && !extracted.contains(ent) && extracted.count < 4 {
                    extracted.append(ent)
                }
            }
            return true
        }

        let vec = allowEmbedding ? embedText(sample) : []
        return SemanticInsights(vector: vec, language: lang, tags: extracted)
    }
}
