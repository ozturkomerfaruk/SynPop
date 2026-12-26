import Foundation

enum GameMode: String, CaseIterable, Identifiable {
    case flashcard
    case basket
    case match
    case quiz
    case oddOneOut
    case review

    var id: Self { self }

    var title: String {
        switch self {
        case .flashcard: "Kartlar"
        case .basket: "Sepet"
        case .match: "Eşleştir"
        case .quiz: "Seç"
        case .oddOneOut: "Farklıyı At"
        case .review: "Tekrar"
        }
    }

    var systemImage: String {
        switch self {
        case .flashcard: "rectangle.stack.fill"
        case .basket: "tray.full.fill"
        case .match: "square.grid.2x2.fill"
        case .quiz: "bolt.circle.fill"
        case .oddOneOut: "scope"
        case .review: "arrow.trianglehead.2.clockwise"
        }
    }
}
