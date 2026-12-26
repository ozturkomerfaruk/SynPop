import Foundation

nonisolated struct SynonymTerm: Identifiable, Hashable, Codable, Sendable {
    let raw: String
    let word: String
    let hint: String?

    var id: String { raw.lowercased() }

    var normalizedWord: String {
        word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var normalizedFull: String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    init(raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.raw = trimmed

        if let openParen = trimmed.lastIndex(of: "("),
           trimmed.hasSuffix(")"),
           openParen > trimmed.startIndex {
            let mainPart = trimmed[..<openParen].trimmingCharacters(in: .whitespacesAndNewlines)
            let hintStart = trimmed.index(after: openParen)
            let hintEnd = trimmed.index(before: trimmed.endIndex)
            let hintPart = trimmed[hintStart..<hintEnd].trimmingCharacters(in: .whitespacesAndNewlines)

            if !mainPart.isEmpty && !hintPart.isEmpty {
                self.word = mainPart
                self.hint = hintPart
                return
            }
        }

        self.word = trimmed
        self.hint = nil
    }
}
