import Foundation

nonisolated struct SynonymGroup: Identifiable, Hashable, Sendable {
    let id: String
    let terms: [SynonymTerm]

    var pairCombinationCount: Int {
        guard terms.count >= 2 else { return 0 }
        return (terms.count * (terms.count - 1)) / 2
    }

    /// Number of Quiz questions generated for this group so every term in the group
    /// appears at least once as the prompt and once as the correct answer:
    /// - 2-term groups generate both directions (`A -> B` and `B -> A`, 2 questions).
    /// - 3+ term groups generate all `n(n-1)/2` pairs with balanced tournament orientation.
    var quizQuestionCount: Int {
        guard terms.count >= 2 else { return 0 }
        return terms.count == 2 ? 2 : pairCombinationCount
    }

    init(terms: [SynonymTerm]) {
        self.terms = terms
        let canonical = terms.map(\.normalizedFull).sorted().joined(separator: "|")
        self.id = canonical
    }
}
