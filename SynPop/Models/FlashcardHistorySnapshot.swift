import Foundation

struct FlashcardHistorySnapshot: Equatable {
    let remainingCards: [FlashcardCard]
    let unknownGroupIDs: [String]
}
