import Foundation

struct LevelRecord: Codable, Equatable {
    var isCompleted: Bool
    var bestStars: Int
    var bestAccuracy: Int
}
