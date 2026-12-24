import Foundation

struct SynonymGroup: Identifiable, Hashable {
    let id: String
    let terms: [SynonymTerm]

    var pairCombinationCount: Int {
        guard terms.count >= 2 else { return 0 }
        return (terms.count * (terms.count - 1)) / 2
    }

    /// Edge chromatic index of the complete graph `K_n`: the minimum number of
    /// word-disjoint rounds required to cover every pair in the group without
    /// repeating any word within the same round (`1` for 2 terms, `3` for 3–4 terms,
    /// `5` for 5–6 terms, etc.).
    var chromaticIndex: Int {
        guard terms.count >= 2 else { return 0 }
        return terms.count.isMultiple(of: 2) ? terms.count - 1 : terms.count
    }

    init(terms: [SynonymTerm]) {
        self.terms = terms
        let canonical = terms.map(\.normalizedFull).sorted().joined(separator: "|")
        self.id = canonical
    }
}
