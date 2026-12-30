import Foundation

enum GameMode: String, CaseIterable, Identifiable {
    case flashcard
    case basket
    case match
    case quiz
    case oddOneOut
    case groupFind
    case review

    var id: Self { self }

    var title: String {
        switch self {
        case .flashcard: "Kartlar"
        case .basket: "Özet"
        case .match: "Eşleştir"
        case .quiz: "Seç"
        case .oddOneOut: "Farklıyı At"
        case .groupFind: "Grubu Bul"
        case .review: "Tekrar"
        }
    }

    var systemImage: String {
        switch self {
        case .flashcard: "rectangle.stack.fill"
        case .basket: "checklist"
        case .match: "square.grid.2x2.fill"
        case .quiz: "bolt.circle.fill"
        case .oddOneOut: "scope"
        case .groupFind: "rectangle.3.group.fill"
        case .review: "arrow.trianglehead.2.clockwise"
        }
    }
}
