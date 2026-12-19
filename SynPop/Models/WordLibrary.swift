import Foundation
import Observation

@Observable
@MainActor
final class WordLibrary {
    static let maxGroupsPerLevel = 100

    private(set) var groups: [SynonymGroup] = []
    private(set) var levels: [GameLevel] = []

    private var groupsByID: [String: SynonymGroup] = [:]
    private var relatedWords: [String: Set<String>] = [:]
    private let groupsPerLevel = WordLibrary.maxGroupsPerLevel

    init() {
        let parsed = Self.loadBundleCSV()
        configure(with: parsed)
    }

    init(groups: [SynonymGroup]) {
        configure(with: groups)
    }

    var totalGroupCount: Int {
        groups.count
    }

    func group(withID id: String) -> SynonymGroup? {
        groupsByID[id]
    }

    func areRelated(_ lhs: SynonymTerm, _ rhs: SynonymTerm) -> Bool {
        let a = lhs.normalizedWord
        let b = rhs.normalizedWord
        if a == b { return true }
        return relatedWords[a]?.contains(b) == true
    }

    func groupsConflict(_ lhs: SynonymGroup, _ rhs: SynonymGroup) -> Bool {
        if lhs.id == rhs.id { return true }
        for termA in lhs.terms {
            for termB in rhs.terms {
                if areRelated(termA, termB) {
                    return true
                }
            }
        }
        return false
    }

    func level(numbered number: Int) -> GameLevel? {
        levels.first { $0.number == number }
    }

    func reshuffleLevels() {
        levels = Self.partitionIntoLevels(groups.shuffled(), chunkSize: groupsPerLevel)
    }

    func randomizedLevel(for levelNumber: Int, excluding excludedGroupIDs: Set<String> = []) -> GameLevel? {
        guard let existing = level(numbered: levelNumber) else { return nil }
        let targetCount = existing.groups.count
        guard targetCount > 0 else { return nil }

        let primaryPool = groups.filter { !excludedGroupIDs.contains($0.id) }.shuffled()
        var picked = Array(primaryPool.prefix(targetCount))

        if picked.count < targetCount {
            let pickedIDs = Set(picked.map(\.id))
            let remainder = groups.filter { !pickedIDs.contains($0.id) }.shuffled()
            picked.append(contentsOf: remainder.prefix(targetCount - picked.count))
        }

        return GameLevel(
            number: levelNumber,
            groups: picked.shuffled(),
            theme: LevelTheme.forLevel(levelNumber)
        )
    }

    func resolveRounds(from checkpoint: LevelCheckpoint) -> [[SynonymGroup]]? {
        guard checkpoint.completedEtapCount > 0,
              checkpoint.completedEtapCount < checkpoint.roundGroupIDs.count else {
            return nil
        }

        let resolved = checkpoint.roundGroupIDs.map { ids in
            ids.compactMap { groupsByID[$0] }
        }

        let remainingRounds = resolved[checkpoint.completedEtapCount...]
        guard !remainingRounds.isEmpty,
              remainingRounds.allSatisfy({ !$0.isEmpty }) else {
            return nil
        }

        return resolved
    }

    func level(from checkpoint: LevelCheckpoint) -> GameLevel? {
        guard let rounds = resolveRounds(from: checkpoint) else { return nil }
        var seen: Set<String> = []
        let allGroups = rounds.flatMap { $0 }.filter { seen.insert($0.id).inserted }
        guard !allGroups.isEmpty else { return nil }

        return GameLevel(
            number: checkpoint.levelNumber,
            groups: allGroups,
            theme: LevelTheme.forLevel(checkpoint.levelNumber)
        )
    }

    private func configure(with rawGroups: [SynonymGroup]) {
        var unique: [SynonymGroup] = []
        var byID: [String: SynonymGroup] = [:]
        var seenIDs: Set<String> = []
        var adjacency: [String: Set<String>] = [:]

        for group in rawGroups {
            guard group.terms.count >= 2, seenIDs.insert(group.id).inserted else { continue }
            unique.append(group)
            byID[group.id] = group

            let normalized = group.terms.map(\.normalizedWord)
            for word in normalized {
                var set = adjacency[word, default: []]
                for other in normalized {
                    set.insert(other)
                }
                adjacency[word] = set
            }
        }

        self.groups = unique
        self.groupsByID = byID
        self.relatedWords = adjacency
        self.levels = Self.partitionIntoLevels(unique.shuffled(), chunkSize: groupsPerLevel)
    }

    private static func partitionIntoLevels(_ groups: [SynonymGroup], chunkSize: Int) -> [GameLevel] {
        guard !groups.isEmpty else { return [] }
        var result: [GameLevel] = []
        var startIndex = 0
        var levelNumber = 1

        while startIndex < groups.count {
            let endIndex = min(startIndex + chunkSize, groups.count)
            let slice = Array(groups[startIndex..<endIndex])
            result.append(
                GameLevel(
                    number: levelNumber,
                    groups: slice,
                    theme: LevelTheme.forLevel(levelNumber)
                )
            )
            startIndex = endIndex
            levelNumber += 1
        }

        return result
    }

    private static func loadBundleCSV() -> [SynonymGroup] {
        guard let url = Bundle.main.url(forResource: "synonyms", withExtension: "csv"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return parseCSV(content)
    }

    static func parseCSV(_ content: String) -> [SynonymGroup] {
        var result: [SynonymGroup] = []
        let rows = content.components(separatedBy: .newlines)

        for (index, rawRow) in rows.enumerated() {
            let row = rawRow.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !row.isEmpty else { continue }

            let delimiter: Character = row.contains(";") && !row.contains(",") ? ";" : ","
            let rawColumns = row.split(separator: delimiter).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }

            guard rawColumns.count >= 2 else { continue }

            if index == 0, isHeaderRow(rawColumns) {
                continue
            }

            var terms: [SynonymTerm] = []
            var seenInRow: Set<String> = []
            for column in rawColumns {
                let term = SynonymTerm(raw: column)
                guard !term.word.isEmpty, seenInRow.insert(term.normalizedFull).inserted else { continue }
                terms.append(term)
            }

            if terms.count >= 2 {
                result.append(SynonymGroup(terms: terms))
            }
        }

        return result
    }

    private static func isHeaderRow(_ columns: [String]) -> Bool {
        let headers: Set<String> = ["word", "worda", "word_a", "a", "synonym", "wordb", "word_b", "b", "kelime", "es anlamli"]
        return columns.allSatisfy { headers.contains($0.lowercased()) }
    }
}
