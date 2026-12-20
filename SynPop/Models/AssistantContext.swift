import Foundation

struct AssistantContext: Identifiable, Equatable {
    let id = UUID()
    let theme: LevelTheme
    let levelTitle: String?
    let isInActiveGame: Bool
    let visibleTerms: [SynonymTerm]
    let contextKey: AssistantContextKey?

    init(
        theme: LevelTheme,
        levelTitle: String?,
        isInActiveGame: Bool,
        visibleTerms: [SynonymTerm],
        contextKey: AssistantContextKey? = nil
    ) {
        self.theme = theme
        self.levelTitle = levelTitle
        self.isInActiveGame = isInActiveGame
        self.visibleTerms = visibleTerms
        self.contextKey = contextKey
    }
}
