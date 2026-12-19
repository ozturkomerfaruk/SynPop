import Foundation

struct GameLevel: Identifiable, Hashable {
    let number: Int
    let groups: [SynonymGroup]
    let theme: LevelTheme

    var id: Int { number }

    var title: String {
        "Bölüm \(number)"
    }

    var previewWords: [String] {
        Array(groups.prefix(3).compactMap { $0.terms.first?.word })
    }
}
