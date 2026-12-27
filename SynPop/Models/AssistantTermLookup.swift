import Foundation

nonisolated struct AssistantTermLookup: Equatable, Hashable, Sendable {
    let term: SynonymTerm
    let groupID: String?
    let siblingTerms: [SynonymTerm]

    init(
        term: SynonymTerm,
        groupID: String? = nil,
        siblingTerms: [SynonymTerm] = []
    ) {
        self.term = term
        self.groupID = groupID
        self.siblingTerms = siblingTerms
    }

    init(term: SynonymTerm, group: SynonymGroup?) {
        self.term = term
        self.groupID = group?.id
        if let group {
            self.siblingTerms = group.terms.filter { $0.id != term.id }
        } else {
            self.siblingTerms = []
        }
    }

    var hasGroupContext: Bool {
        !siblingTerms.isEmpty
    }
}
