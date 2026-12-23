import Foundation

enum GameMode: String, CaseIterable, Identifiable {
    case match
    case quiz
    case oddOneOut
    case review

    var id: Self { self }

    var title: String {
        switch self {
        case .match: "Eşleştir"
        case .quiz: "Seç"
        case .oddOneOut: "Farklıyı At"
        case .review: "Tekrar"
        }
    }

    var systemImage: String {
        switch self {
        case .match: "square.grid.2x2.fill"
        case .quiz: "bolt.circle.fill"
        case .oddOneOut: "scope"
        case .review: "arrow.trianglehead.2.clockwise"
        }
    }
}
