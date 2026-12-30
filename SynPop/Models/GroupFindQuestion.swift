import Foundation

struct GroupFindQuestion: Identifiable, Equatable {
    let id: UUID
    let group: SynonymGroup
    let targetTermIDs: Set<String>
    let options: [SynonymTerm]

    var groupID: String { group.id }
    var targetCount: Int { targetTermIDs.count }

    init(
        group: SynonymGroup,
        options: [SynonymTerm]
    ) {
        self.id = UUID()
        self.group = group
        self.targetTermIDs = Set(group.terms.map(\.id))
        self.options = options
    }
}
