import Foundation

struct AssistantContext: Identifiable, Equatable {
    let id = UUID()
    let theme: LevelTheme
    let levelTitle: String?
    let isInActiveGame: Bool
    let visibleTerms: [SynonymTerm]
}
