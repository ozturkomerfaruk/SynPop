import Foundation

struct GameLevel: Identifiable, Hashable {
    static let dailyNumber = 0

    let number: Int
    let groups: [SynonymGroup]
    let theme: LevelTheme

    var id: Int { number }

    var isDaily: Bool {
        number == Self.dailyNumber
    }

    var title: String {
        isDaily ? "Günlük" : "Bölüm \(number)"
    }

    var previewWords: [String] {
        Array(groups.prefix(3).compactMap { $0.terms.first?.word })
    }
}
