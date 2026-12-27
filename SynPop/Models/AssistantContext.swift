import Foundation

struct AssistantContext: Identifiable, Equatable {
    let id = UUID()
    let theme: LevelTheme
    let levelTitle: String?
    let visibleTerms: [SynonymTerm]
    let termLookups: [String: AssistantTermLookup]
    let contextKey: AssistantContextKey?

    init(
        theme: LevelTheme,
        levelTitle: String?,
        visibleTerms: [SynonymTerm],
        termLookups: [String: AssistantTermLookup] = [:],
        contextKey: AssistantContextKey? = nil
    ) {
        self.theme = theme
        self.levelTitle = levelTitle
        self.visibleTerms = visibleTerms
        self.termLookups = termLookups
        self.contextKey = contextKey
    }

    func lookup(for term: SynonymTerm) -> AssistantTermLookup {
        termLookups[term.normalizedFull] ?? AssistantTermLookup(term: term)
    }
}
