import Foundation

struct AssistantContext: Identifiable, Equatable {
    let id = UUID()
    let theme: LevelTheme
    let levelTitle: String?
    let visibleTerms: [SynonymTerm]
    let contextKey: AssistantContextKey?

    init(
        theme: LevelTheme,
        levelTitle: String?,
        visibleTerms: [SynonymTerm],
        contextKey: AssistantContextKey? = nil
    ) {
        self.theme = theme
        self.levelTitle = levelTitle
        self.visibleTerms = visibleTerms
        self.contextKey = contextKey
    }
}
