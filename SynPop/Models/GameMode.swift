import Foundation

enum GameMode: String, CaseIterable, Identifiable {
    case match
    case quiz
    case review

    var id: Self { self }

    var title: String {
        switch self {
        case .match: "Eşleştir"
        case .quiz: "Seç"
        case .review: "Tekrar"
        }
    }

    var systemImage: String {
        switch self {
        case .match: "square.grid.2x2.fill"
        case .quiz: "bolt.circle.fill"
        case .review: "arrow.trianglehead.2.clockwise"
        }
    }
}
