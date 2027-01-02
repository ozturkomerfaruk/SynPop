import Foundation

nonisolated struct SynonymGroup: Identifiable, Hashable, Sendable {
    let id: String
    let terms: [SynonymTerm]

    /// Number of unordered synonym pairs played per symmetric game (`Match`, `OddOneOut`):
    /// - 2-term groups form 1 pair (`A - B`).
    /// - 3+ term groups form a fresh random `n`-pair cycle (`t[0] - t[1] - ... - t[n-1] - t[0]`),
    ///   so every term connects to 2 distinct synonyms per game while scaling linearly (`O(n)`)
    ///   instead of quadratically (`n(n-1)/2`).
    var pairCombinationCount: Int {
        guard terms.count >= 2 else { return 0 }
        return terms.count == 2 ? 1 : terms.count
    }

    /// Number of Quiz questions generated for this group so every term in the group
    /// appears exactly once as the prompt and exactly once as the correct answer:
    /// - 2-term groups generate both directions (`A -> B` and `B -> A`, 2 questions).
    /// - 3+ term groups generate a directed `n`-question cycle (`t[0] -> t[1] -> ... -> t[0]`).
    var quizQuestionCount: Int {
        guard terms.count >= 2 else { return 0 }
        return terms.count
    }

    /// Total base practice steps contributed by this group across all 4 etap games
    /// (`Match + Quiz + OddOneOut + GroupFind`), used to balance workload evenly
    /// across levels and etaps.
    var workloadWeight: Int {
        guard terms.count >= 2 else { return 0 }
        return pairCombinationCount * 2 + quizQuestionCount + 1
    }

    init(terms: [SynonymTerm]) {
        self.terms = terms
        let canonical = terms.map(\.normalizedFull).sorted().joined(separator: "|")
        self.id = canonical
    }
}
