import Foundation

enum EtapPhasePlanner {
    static let maxPairsPerPhase = WordLibrary.maxGroupsPerEtap

    /// Returns the number of sub-phases required for an etap so that:
    /// 1. Every multi-synonym group's pairs decompose into word-disjoint rounds
    ///    (Circle Method / 1-factorization of `K_n`), preventing any word from repeating
    ///    within the same sub-phase.
    /// 2. Sub-phase sizes stay balanced and within `maxPairsPerPhase` (25) on average.
    static func phaseCount(for groups: [SynonymGroup]) -> Int {
        let totalPairs = groups.reduce(0) { $0 + $1.pairCombinationCount }
        guard totalPairs > 0 else { return 0 }

        let maxChromatic = groups.map(\.chromaticIndex).max() ?? 1
        let capacityPhases = (totalPairs + maxPairsPerPhase - 1) / maxPairsPerPhase
        return max(1, max(maxChromatic, capacityPhases))
    }

    /// Partitions all unordered synonym pairs of `groups` across `phaseCount(for:)` balanced,
    /// word-disjoint sub-phases. Multi-synonym groups are decomposed via the Circle Method so
    /// every combination (`a-b`, `b-c`, `a-c`, ...) is played across the game's phases without
    /// repeating any word inside a phase. Conflicting polysemous groups are also spread across
    /// distinct phases whenever multiple phases exist.
    static func buildPhaseBuckets(
        from groups: [SynonymGroup],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> [[EtapPairEntry]] {
        let count = phaseCount(for: groups)
        guard count > 0 else { return [] }

        var buckets: [[EtapPairEntry]] = Array(repeating: [], count: count)
        var bucketGroups: [[SynonymGroup]] = Array(repeating: [], count: count)

        let multiGroups = groups
            .filter { $0.terms.count > 2 }
            .shuffled()
            .sorted { lhs, rhs in
                if lhs.chromaticIndex != rhs.chromaticIndex {
                    return lhs.chromaticIndex > rhs.chromaticIndex
                }
                return lhs.pairCombinationCount > rhs.pairCombinationCount
            }

        let pairGroups = groups
            .filter { $0.terms.count == 2 }
            .shuffled()

        for group in multiGroups {
            let rounds = makeWordDisjointRounds(for: group).shuffled()
            let chosenBucketIndices = selectDistinctBuckets(
                needed: rounds.count,
                for: group,
                buckets: buckets,
                bucketGroups: bucketGroups,
                conflictsWith: conflictsWith
            )

            for (round, bucketIndex) in zip(rounds, chosenBucketIndices) {
                buckets[bucketIndex].append(contentsOf: round)
                bucketGroups[bucketIndex].append(group)
            }
        }

        for group in pairGroups {
            let shuffledTerms = group.terms.shuffled()
            guard shuffledTerms.count >= 2 else { continue }
            let entry = EtapPairEntry(
                group: group,
                firstTerm: shuffledTerms[0],
                secondTerm: shuffledTerms[1]
            )

            if let bucketIndex = selectDistinctBuckets(
                needed: 1,
                for: group,
                buckets: buckets,
                bucketGroups: bucketGroups,
                conflictsWith: conflictsWith
            ).first {
                buckets[bucketIndex].append(entry)
                bucketGroups[bucketIndex].append(group)
            }
        }

        return buckets
            .filter { !$0.isEmpty }
            .shuffled()
            .sorted { $0.count > $1.count }
            .map { $0.shuffled() }
    }

    /// Circle Method (1-factorization of `K_n`): decomposes all `n(n-1)/2` pairs of a group
    /// into `chromaticIndex` rounds such that no term appears more than once in the same round.
    /// Pair directions `(firstTerm, secondTerm)` use balanced tournament parity so every term
    /// appears evenly as prompt and answer in Quiz.
    static func makeWordDisjointRounds(for group: SynonymGroup) -> [[EtapPairEntry]] {
        let shuffledTerms = group.terms.shuffled()
        let n = shuffledTerms.count
        guard n >= 2 else { return [] }

        let hasBye = !n.isMultiple(of: 2)
        let vertexCount = hasBye ? n + 1 : n
        let roundCount = vertexCount - 1
        var ring = Array(1..<vertexCount)

        var rounds: [[EtapPairEntry]] = []
        rounds.reserveCapacity(roundCount)

        for _ in 0..<roundCount {
            var roundEntries: [EtapPairEntry] = []
            roundEntries.reserveCapacity(n / 2)

            let arrangement = [0] + ring
            for slot in 0..<(vertexCount / 2) {
                let rawA = arrangement[slot]
                let rawB = arrangement[vertexCount - 1 - slot]
                guard rawA < n, rawB < n else { continue }

                let i = min(rawA, rawB)
                let j = max(rawA, rawB)
                let distance = j - i
                let askIFirst = (2 * distance < n) || (2 * distance == n && i < n / 2)
                let first = askIFirst ? shuffledTerms[i] : shuffledTerms[j]
                let second = askIFirst ? shuffledTerms[j] : shuffledTerms[i]

                roundEntries.append(
                    EtapPairEntry(group: group, firstTerm: first, secondTerm: second)
                )
            }

            if !roundEntries.isEmpty {
                rounds.append(roundEntries)
            }

            if let last = ring.popLast() {
                ring.insert(last, at: 0)
            }
        }

        return rounds
    }

    private static func selectDistinctBuckets(
        needed: Int,
        for group: SynonymGroup,
        buckets: [[EtapPairEntry]],
        bucketGroups: [[SynonymGroup]],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> [Int] {
        guard needed > 0, !buckets.isEmpty else { return [] }

        let scored = Array(buckets.indices).shuffled().map { idx -> (index: Int, conflicts: Int, size: Int) in
            let conflicts = bucketGroups[idx].reduce(0) { acc, existing in
                acc + (conflictsWith(group, existing) ? 1 : 0)
            }
            return (idx, conflicts, buckets[idx].count)
        }

        let sorted = scored.sorted { lhs, rhs in
            if lhs.conflicts != rhs.conflicts {
                return lhs.conflicts < rhs.conflicts
            }
            return lhs.size < rhs.size
        }

        return Array(sorted.prefix(needed).map(\.index))
    }
}
