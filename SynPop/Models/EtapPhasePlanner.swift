import Foundation

enum EtapPhasePlanner {
    static let maxPairsPerPhase = 15

    /// Returns the number of sub-phases required for symmetric pair games (`Match`, `OddOneOut`)
    /// so that:
    /// 1. Every `SynonymGroup` appears at most once per sub-phase (even for 4-, 5-, 6-, or 10-term
    ///    groups, sub-phase count scales to at least `maxGroupPairs`).
    /// 2. Sub-phase sizes stay balanced and within `maxPairsPerPhase` (15) on average.
    static func pairPhaseCount(for groups: [SynonymGroup]) -> Int {
        let totalPairs = groups.reduce(0) { $0 + $1.pairCombinationCount }
        guard totalPairs > 0 else { return 0 }

        let maxGroupPairs = groups.map(\.pairCombinationCount).max() ?? 1
        let capacityPhases = (totalPairs + maxPairsPerPhase - 1) / maxPairsPerPhase
        return max(1, max(maxGroupPairs, capacityPhases))
    }

    /// Returns the number of sub-phases required for Quiz (`Seç`) so that:
    /// 1. Every 2-term group is asked in both directions (`A -> B` and `B -> A`) across spaced waves,
    ///    and every 3+ term group covers all `n(n-1)/2` pairs with balanced prompt/answer orientation.
    /// 2. Every `SynonymGroup` appears at most once per sub-phase (`phaseCount >= maxGroupQuestions`).
    /// 3. Sub-phase sizes stay balanced and within `maxPairsPerPhase` (15) on average.
    static func quizPhaseCount(for groups: [SynonymGroup]) -> Int {
        let totalQuestions = groups.reduce(0) { $0 + $1.quizQuestionCount }
        guard totalQuestions > 0 else { return 0 }

        let maxGroupQuestions = groups.map(\.quizQuestionCount).max() ?? 1
        let capacityPhases = (totalQuestions + maxPairsPerPhase - 1) / maxPairsPerPhase
        return max(1, max(maxGroupQuestions, capacityPhases))
    }

    /// Returns the number of sub-phases required for Group-Find (`Grubu Bul`) where each
    /// `SynonymGroup` is tested as a single complete question containing all `N` of its terms
    /// plus `2M - N` non-conflicting distractors (`2M` buttons total, where `M` is the level's
    /// maximum group size).
    static func groupFindPhaseCount(for groups: [SynonymGroup]) -> Int {
        let totalQuestions = groups.count { $0.terms.count >= 2 }
        guard totalQuestions > 0 else { return 0 }
        return max(1, (totalQuestions + maxPairsPerPhase - 1) / maxPairsPerPhase)
    }

    /// Partitions `groups` across `groupFindPhaseCount(for:)` balanced sub-phases, spreading
    /// conflicting polysemous groups across distinct sub-phases whenever possible.
    static func buildGroupFindPhaseBuckets(
        from groups: [SynonymGroup],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> [[SynonymGroup]] {
        let validGroups = groups.filter { $0.terms.count >= 2 }
        let count = groupFindPhaseCount(for: validGroups)
        guard count > 0 else { return [] }

        var buckets: [[SynonymGroup]] = Array(repeating: [], count: count)
        let orderedGroups = validGroups
            .shuffled()
            .sorted { $0.terms.count > $1.terms.count }

        for group in orderedGroups {
            let scored = Array(buckets.indices).shuffled().map { idx -> (index: Int, conflicts: Int, size: Int) in
                let conflicts = buckets[idx].reduce(0) { acc, existing in
                    acc + (conflictsWith(group, existing) ? 1 : 0)
                }
                return (idx, conflicts, buckets[idx].count)
            }

            if let bestIndex = scored.min(by: { lhs, rhs in
                if lhs.conflicts != rhs.conflicts {
                    return lhs.conflicts < rhs.conflicts
                }
                return lhs.size < rhs.size
            })?.index {
                buckets[bestIndex].append(group)
            }
        }

        return buckets
            .filter { !$0.isEmpty }
            .shuffled()
            .sorted { $0.count > $1.count }
            .map { $0.shuffled() }
    }

    /// Partitions all unordered synonym pairs of `groups` across `pairPhaseCount(for:)` balanced
    /// sub-phases such that no `SynonymGroup` appears more than once in the same sub-phase.
    /// Conflicting polysemous groups are also spread across distinct sub-phases whenever possible.
    static func buildPairPhaseBuckets(
        from groups: [SynonymGroup],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> [[EtapPairEntry]] {
        let count = pairPhaseCount(for: groups)
        guard count > 0 else { return [] }

        var buckets: [[EtapPairEntry]] = Array(repeating: [], count: count)
        var bucketGroups: [[SynonymGroup]] = Array(repeating: [], count: count)

        let orderedGroups = groups
            .filter { $0.terms.count >= 2 }
            .shuffled()
            .sorted { $0.pairCombinationCount > $1.pairCombinationCount }

        for group in orderedGroups {
            let pairs = makeBalancedPairs(for: group).shuffled()
            let chosenBucketIndices = selectDistinctBuckets(
                needed: pairs.count,
                for: group,
                buckets: buckets,
                bucketGroups: bucketGroups,
                conflictsWith: conflictsWith
            )

            for (pair, bucketIndex) in zip(pairs, chosenBucketIndices) {
                buckets[bucketIndex].append(pair)
                bucketGroups[bucketIndex].append(group)
            }
        }

        return buckets
            .filter { !$0.isEmpty }
            .shuffled()
            .sorted { $0.count > $1.count }
            .map { $0.shuffled() }
    }

    /// Partitions all Quiz questions of `groups` across `quizPhaseCount(for:)` ordered sub-phases:
    /// - 3+ term groups distribute all `n(n-1)/2` balanced pairs across distinct sub-phases
    ///   (at most 1 question per group per sub-phase).
    /// - 2-term groups generate both directions (`A -> B` and `B -> A`) and place them in spaced
    ///   sub-phases (`secondIndex - firstIndex >= phaseCount / 2`) so the reverse direction never
    ///   appears in the same sub-phase and is separated across waves.
    /// - Preserves sub-phase index order so wave spacing holds during gameplay.
    static func buildQuizPhaseBuckets(
        from groups: [SynonymGroup],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> [[EtapPairEntry]] {
        let count = quizPhaseCount(for: groups)
        guard count > 0 else { return [] }

        var buckets: [[EtapPairEntry]] = Array(repeating: [], count: count)
        var bucketGroups: [[SynonymGroup]] = Array(repeating: [], count: count)

        let multiGroups = groups
            .filter { $0.terms.count > 2 }
            .shuffled()
            .sorted { $0.pairCombinationCount > $1.pairCombinationCount }

        let pairGroups = groups
            .filter { $0.terms.count == 2 }
            .shuffled()

        for group in multiGroups {
            let pairs = makeBalancedPairs(for: group).shuffled()
            let chosenBucketIndices = selectDistinctBuckets(
                needed: pairs.count,
                for: group,
                buckets: buckets,
                bucketGroups: bucketGroups,
                conflictsWith: conflictsWith
            )

            for (pair, bucketIndex) in zip(pairs, chosenBucketIndices) {
                buckets[bucketIndex].append(pair)
                bucketGroups[bucketIndex].append(group)
            }
        }

        let minWaveGap = max(1, count / 2)
        for group in pairGroups {
            let shuffledTerms = group.terms.shuffled()
            guard shuffledTerms.count >= 2 else { continue }

            let forward = EtapPairEntry(
                group: group,
                firstTerm: shuffledTerms[0],
                secondTerm: shuffledTerms[1]
            )
            let reverse = EtapPairEntry(
                group: group,
                firstTerm: shuffledTerms[1],
                secondTerm: shuffledTerms[0]
            )

            if let (firstBucket, secondBucket) = selectSpacedBucketPair(
                minGap: minWaveGap,
                for: group,
                buckets: buckets,
                bucketGroups: bucketGroups,
                conflictsWith: conflictsWith
            ) {
                buckets[firstBucket].append(forward)
                bucketGroups[firstBucket].append(group)
                buckets[secondBucket].append(reverse)
                bucketGroups[secondBucket].append(group)
            }
        }

        return buckets
            .filter { !$0.isEmpty }
            .map { $0.shuffled() }
    }

    /// Generates all `n(n-1)/2` unordered synonym pairs of `group` with balanced tournament
    /// orientation so every term appears evenly as prompt (`firstTerm`) and answer (`secondTerm`).
    static func makeBalancedPairs(for group: SynonymGroup) -> [EtapPairEntry] {
        let shuffledTerms = group.terms.shuffled()
        let n = shuffledTerms.count
        guard n >= 2 else { return [] }

        var pairs: [EtapPairEntry] = []
        pairs.reserveCapacity((n * (n - 1)) / 2)

        for i in 0..<n {
            for j in (i + 1)..<n {
                let distance = j - i
                let askIFirst = (2 * distance < n) || (2 * distance == n && i < n / 2)
                let first = askIFirst ? shuffledTerms[i] : shuffledTerms[j]
                let second = askIFirst ? shuffledTerms[j] : shuffledTerms[i]
                pairs.append(
                    EtapPairEntry(group: group, firstTerm: first, secondTerm: second)
                )
            }
        }

        return pairs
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

    private static func selectSpacedBucketPair(
        minGap: Int,
        for group: SynonymGroup,
        buckets: [[EtapPairEntry]],
        bucketGroups: [[SynonymGroup]],
        conflictsWith: (SynonymGroup, SynonymGroup) -> Bool
    ) -> (first: Int, second: Int)? {
        let count = buckets.count
        guard count >= 2 else { return nil }

        let conflictsPerBucket = buckets.indices.map { idx in
            bucketGroups[idx].reduce(0) { acc, existing in
                acc + (conflictsWith(group, existing) ? 1 : 0)
            }
        }
        let sizesPerBucket = buckets.map(\.count)

        var bestPairs: [(first: Int, second: Int)] = []
        var bestScore: (conflicts: Int, maxSize: Int, sumSize: Int, gapExcess: Int)?

        for first in 0..<count {
            let startSecond = first + minGap
            guard startSecond < count else { break }

            for second in startSecond..<count {
                let candidateScore = (
                    conflicts: conflictsPerBucket[first] + conflictsPerBucket[second],
                    maxSize: max(sizesPerBucket[first], sizesPerBucket[second]),
                    sumSize: sizesPerBucket[first] + sizesPerBucket[second],
                    gapExcess: (second - first) - minGap
                )

                if let currentBest = bestScore {
                    if candidateScore < currentBest {
                        bestScore = candidateScore
                        bestPairs = [(first, second)]
                    } else if candidateScore == currentBest {
                        bestPairs.append((first, second))
                    }
                } else {
                    bestScore = candidateScore
                    bestPairs = [(first, second)]
                }
            }
        }

        return bestPairs.randomElement()
    }
}
