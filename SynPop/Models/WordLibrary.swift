import Foundation
import Observation

@Observable
@MainActor
final class WordLibrary {
    nonisolated static let maxGroupsPerLevel = 100
    nonisolated static let maxGroupsPerEtap = 25
    nonisolated static let mainCSVName = "synonyms"
    nonisolated static let dailyCSVName = "daily_synonyms"

    private(set) var groups: [SynonymGroup] = []
    private(set) var levels: [GameLevel] = []
    private(set) var dailyGroups: [SynonymGroup] = []
    private(set) var dailyLevel: GameLevel?
    private(set) var hasLoaded = false

    private var groupsByID: [String: SynonymGroup] = [:]
    private var groupsByNormalizedTerm: [String: [SynonymGroup]] = [:]
    private var dailyGroupIDs: Set<String> = []
    private var relatedWords: [String: Set<String>] = [:]
    private let groupsPerLevel = WordLibrary.maxGroupsPerLevel

    init(deferLoad: Bool = false) {
        guard !deferLoad else { return }
        let parsedMain = Self.loadBundleCSV(named: Self.mainCSVName)
        let parsedDaily = Self.loadBundleCSV(named: Self.dailyCSVName)
        configure(with: parsedMain, dailyRawGroups: parsedDaily)
        hasLoaded = true
    }

    init(groups: [SynonymGroup], dailyGroups: [SynonymGroup] = []) {
        configure(with: groups, dailyRawGroups: dailyGroups)
        hasLoaded = true
    }

    func loadBundleIfNeeded() async {
        guard !hasLoaded else { return }

        let mainName = Self.mainCSVName
        let dailyName = Self.dailyCSVName

        let parsed = await Task.detached(priority: .userInitiated) {
            (
                main: Self.loadBundleCSV(named: mainName),
                daily: Self.loadBundleCSV(named: dailyName)
            )
        }.value

        guard !hasLoaded else { return }
        configure(with: parsed.main, dailyRawGroups: parsed.daily)
        hasLoaded = true
    }

    var totalGroupCount: Int {
        groups.count
    }

    var dailyDeckSignature: String {
        dailyGroupIDs.sorted().joined(separator: "\n")
    }

    func group(withID id: String) -> SynonymGroup? {
        groupsByID[id]
    }

    func group(
        containing term: SynonymTerm,
        preferredGroups: [SynonymGroup] = []
    ) -> SynonymGroup? {
        let key = term.normalizedFull
        if let preferred = preferredGroups.first(where: { group in
            group.terms.contains { $0.normalizedFull == key }
        }) {
            return preferred
        }
        return groupsByNormalizedTerm[key]?.first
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
        if number == GameLevel.dailyNumber {
            return dailyLevel
        }
        return levels.first { $0.number == number }
    }

    func resolveRounds(from checkpoint: LevelCheckpoint) -> [[SynonymGroup]]? {
        guard let targetLevel = level(numbered: checkpoint.levelNumber) else {
            return nil
        }

        let expectedRounds = Self.partitionIntoEtaps(targetLevel.groups)
        guard checkpoint.hasProgress,
              checkpoint.completedEtapCount >= 0,
              checkpoint.completedEtapCount < expectedRounds.count,
              checkpoint.roundGroupIDs.count == expectedRounds.count else {
            return nil
        }

        let validatedEndIndex = min(expectedRounds.count, checkpoint.completedEtapCount + 1)
        for index in 0..<validatedEndIndex {
            let savedIDs = Set(checkpoint.roundGroupIDs[index])
            let expectedIDs = Set(expectedRounds[index].map(\.id))
            guard savedIDs == expectedIDs else {
                return nil
            }
        }

        if targetLevel.isDaily {
            let savedAllIDs = Set(checkpoint.roundGroupIDs.flatMap { $0 })
            guard savedAllIDs == dailyGroupIDs else {
                return nil
            }
        }

        return expectedRounds
    }

    func level(from checkpoint: LevelCheckpoint) -> GameLevel? {
        guard resolveRounds(from: checkpoint) != nil else { return nil }
        return level(numbered: checkpoint.levelNumber)
    }

    /// Deterministically partitions `groups` into `ceil(groups.count / chunkSize)` balanced etaps
    /// of equalized group count (`±1`) and balanced multi-term practice workload, keeping larger
    /// synonym families spread evenly across etaps instead of front-loading them into Etap 1.
    static func partitionIntoEtaps(
        _ groups: [SynonymGroup],
        chunkSize: Int = maxGroupsPerEtap
    ) -> [[SynonymGroup]] {
        balancedPartition(groups, maxBucketSize: chunkSize)
    }

    /// Deterministically distributes `groups` across `ceil(groups.count / maxBucketSize)` buckets
    /// with balanced item capacities (`base + 1` / `base`) and greedy min-workload assignment
    /// (breaking ties by fewest shared base words, fewest items, and lowest bucket index).
    nonisolated static func balancedPartition(
        _ groups: [SynonymGroup],
        maxBucketSize: Int
    ) -> [[SynonymGroup]] {
        guard !groups.isEmpty, maxBucketSize > 0 else { return [] }
        let ordered = orderGroupsByTermCount(groups)
        let bucketCount = (ordered.count + maxBucketSize - 1) / maxBucketSize
        guard bucketCount > 1 else { return [ordered] }

        let baseCapacity = ordered.count / bucketCount
        let remainder = ordered.count % bucketCount
        let capacities = (0..<bucketCount).map { index in
            baseCapacity + (index < remainder ? 1 : 0)
        }

        var buckets: [[SynonymGroup]] = Array(repeating: [], count: bucketCount)
        var weights = Array(repeating: 0, count: bucketCount)
        var bucketWords: [Set<String>] = Array(repeating: [], count: bucketCount)

        for group in ordered {
            let groupWeight = group.workloadWeight
            let normalizedWords = Set(group.terms.map(\.normalizedWord))

            var bestIndex: Int?
            var bestScore: (weight: Int, overlap: Int, count: Int, index: Int)?

            for index in 0..<bucketCount where buckets[index].count < capacities[index] {
                let overlap = normalizedWords.reduce(0) { acc, word in
                    acc + (bucketWords[index].contains(word) ? 1 : 0)
                }
                let candidateScore = (
                    weight: weights[index],
                    overlap: overlap,
                    count: buckets[index].count,
                    index: index
                )

                if let currentBest = bestScore {
                    if candidateScore < currentBest {
                        bestScore = candidateScore
                        bestIndex = index
                    }
                } else {
                    bestScore = candidateScore
                    bestIndex = index
                }
            }

            if let chosen = bestIndex {
                buckets[chosen].append(group)
                weights[chosen] += groupWeight
                bucketWords[chosen].formUnion(normalizedWords)
            }
        }

        return buckets.filter { !$0.isEmpty }
    }

    nonisolated static func orderGroupsByTermCount(_ groups: [SynonymGroup]) -> [SynonymGroup] {
        groups.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.terms.count != rhs.element.terms.count {
                    return lhs.element.terms.count > rhs.element.terms.count
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func configure(with rawGroups: [SynonymGroup], dailyRawGroups: [SynonymGroup]) {
        var uniqueMain: [SynonymGroup] = []
        var uniqueDaily: [SynonymGroup] = []
        var byID: [String: SynonymGroup] = [:]
        var byTerm: [String: [SynonymGroup]] = [:]
        var seenGroupByTerm: [String: Set<String>] = [:]
        var seenMainIDs: Set<String> = []
        var seenDailyIDs: Set<String> = []
        var adjacency: [String: Set<String>] = [:]

        func indexGroup(_ group: SynonymGroup) {
            byID[group.id] = group
            for term in group.terms {
                let termKey = term.normalizedFull
                if seenGroupByTerm[termKey, default: []].insert(group.id).inserted {
                    byTerm[termKey, default: []].append(group)
                }
            }
            let normalized = group.terms.map(\.normalizedWord)
            for word in normalized {
                var set = adjacency[word, default: []]
                for other in normalized {
                    set.insert(other)
                }
                adjacency[word] = set
            }
        }

        for group in rawGroups {
            guard group.terms.count >= 2, seenMainIDs.insert(group.id).inserted else { continue }
            uniqueMain.append(group)
            indexGroup(group)
        }

        for group in dailyRawGroups {
            guard group.terms.count >= 2, seenDailyIDs.insert(group.id).inserted else { continue }
            let canonical = byID[group.id] ?? group
            uniqueDaily.append(canonical)
            indexGroup(canonical)
        }

        let orderedMain = Self.orderGroupsByTermCount(uniqueMain)
        let orderedDaily = Self.orderGroupsByTermCount(uniqueDaily)

        self.groups = orderedMain
        self.dailyGroups = orderedDaily
        self.dailyGroupIDs = seenDailyIDs
        self.groupsByID = byID
        self.groupsByNormalizedTerm = byTerm
        self.relatedWords = adjacency
        self.levels = Self.partitionIntoLevels(orderedMain, chunkSize: groupsPerLevel)
        self.dailyLevel = Self.makeDailyLevel(from: orderedDaily)
    }

    private static func makeDailyLevel(from groups: [SynonymGroup]) -> GameLevel? {
        guard !groups.isEmpty else { return nil }
        return GameLevel(
            number: GameLevel.dailyNumber,
            groups: groups,
            theme: .daily
        )
    }

    private static func partitionIntoLevels(_ groups: [SynonymGroup], chunkSize: Int) -> [GameLevel] {
        let levelSlices = balancedPartition(groups, maxBucketSize: chunkSize)
        return levelSlices.enumerated().map { index, slice in
            let levelNumber = index + 1
            return GameLevel(
                number: levelNumber,
                groups: slice,
                theme: LevelTheme.forLevel(levelNumber)
            )
        }
    }

    nonisolated private static func readBundleCSVContent(named resourceName: String) -> String? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "csv") else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    nonisolated private static func loadBundleCSV(named resourceName: String) -> [SynonymGroup] {
        guard let content = readBundleCSVContent(named: resourceName) else {
            return []
        }
        return parseCSV(content)
    }

    nonisolated static func parseCSV(_ content: String) -> [SynonymGroup] {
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

    nonisolated private static func isHeaderRow(_ columns: [String]) -> Bool {
        let headers: Set<String> = ["word", "worda", "word_a", "a", "synonym", "wordb", "word_b", "b", "kelime", "es anlamli"]
        return columns.allSatisfy { headers.contains($0.lowercased()) }
    }
}
