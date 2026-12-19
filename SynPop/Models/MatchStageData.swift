import Foundation

struct MatchStageData: Identifiable, Equatable {
    let id = UUID()
    let pairs: [MatchPair]
}
