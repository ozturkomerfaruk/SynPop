import Foundation

struct QuizQuestion: Identifiable, Equatable {
    let id: UUID
    let groupID: String
    let prompt: SynonymTerm
    let correctAnswer: SynonymTerm
    let options: [SynonymTerm]

    init(groupID: String, prompt: SynonymTerm, correctAnswer: SynonymTerm, options: [SynonymTerm]) {
        self.id = UUID()
        self.groupID = groupID
        self.prompt = prompt
        self.correctAnswer = correctAnswer
        self.options = options
    }
}
