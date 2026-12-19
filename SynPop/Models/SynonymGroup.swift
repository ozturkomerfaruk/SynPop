import Foundation

struct SynonymGroup: Identifiable, Hashable {
    let id: String
    let terms: [SynonymTerm]

    var isMultiSynonym: Bool {
        terms.count > 2
    }

    init(terms: [SynonymTerm]) {
        self.terms = terms
        let canonical = terms.map(\.normalizedFull).sorted().joined(separator: "|")
        self.id = canonical
    }
}
