import Foundation
import Observation

@Observable
@MainActor
final class ProgressStore {
    private(set) var records: [Int: LevelRecord] = [:]
    private(set) var checkpoints: [Int: LevelCheckpoint] = [:]

    private let storageKey = "SynPop.LevelProgress.v3"
    private let checkpointStorageKey = "SynPop.LevelCheckpoints.v1"
    private let dailySignatureStorageKey = "SynPop.DailyDeckSignature.v1"
    private let persistsToUserDefaults: Bool

    init() {
        self.persistsToUserDefaults = true
        load()
    }

    init(
        previewRecords: [Int: LevelRecord],
        previewCheckpoints: [Int: LevelCheckpoint] = [:]
    ) {
        self.persistsToUserDefaults = false
        self.records = previewRecords
        self.checkpoints = previewCheckpoints
    }

    func totalStars(for levels: [GameLevel]) -> Int {
        levels.reduce(0) { $0 + stars(for: $1.number) }
    }

    func completedCount(for levels: [GameLevel]) -> Int {
        levels.filter { isCompleted(levelNumber: $0.number) }.count
    }

    func isUnlocked(levelNumber: Int) -> Bool {
        if levelNumber <= 1 { return true }
        return records[levelNumber - 1]?.isCompleted == true
    }

    func isCompleted(levelNumber: Int) -> Bool {
        records[levelNumber]?.isCompleted == true
    }

    func stars(for levelNumber: Int) -> Int {
        records[levelNumber]?.bestStars ?? 0
    }

    func accuracy(for levelNumber: Int) -> Int? {
        records[levelNumber]?.bestAccuracy
    }

    func checkpoint(for levelNumber: Int) -> LevelCheckpoint? {
        checkpoints[levelNumber]
    }

    func activeCheckpointGroupIDs(excludingLevel excludedLevel: Int) -> Set<String> {
        var result: Set<String> = []
        for (levelNumber, checkpoint) in checkpoints where levelNumber != excludedLevel && levelNumber != GameLevel.dailyNumber {
            for round in checkpoint.roundGroupIDs {
                result.formUnion(round)
            }
        }
        return result
    }

    func syncDailyDeck(signature: String) {
        guard persistsToUserDefaults else { return }

        if signature.isEmpty {
            resetLevel(GameLevel.dailyNumber)
            UserDefaults.standard.removeObject(forKey: dailySignatureStorageKey)
            return
        }

        let previous = UserDefaults.standard.string(forKey: dailySignatureStorageKey)
        if let previous, previous != signature {
            resetLevel(GameLevel.dailyNumber)
        }

        if previous != signature {
            UserDefaults.standard.set(signature, forKey: dailySignatureStorageKey)
        }
    }

    func saveCheckpoint(_ checkpoint: LevelCheckpoint) {
        checkpoints[checkpoint.levelNumber] = checkpoint
        saveCheckpoints()
    }

    func clearCheckpoint(for levelNumber: Int) {
        guard checkpoints.removeValue(forKey: levelNumber) != nil else { return }
        saveCheckpoints()
    }

    func resetLevel(_ levelNumber: Int) {
        let removedRecord = records.removeValue(forKey: levelNumber) != nil
        let removedCheckpoint = checkpoints.removeValue(forKey: levelNumber) != nil

        if removedRecord {
            saveRecords()
        }
        if removedCheckpoint {
            saveCheckpoints()
        }
    }

    func recordCompletion(levelNumber: Int, stars: Int, accuracy: Int) {
        let clampedStars = min(3, max(1, stars))
        let clampedAccuracy = min(100, max(0, accuracy))

        if var existing = records[levelNumber] {
            existing.isCompleted = true
            existing.bestStars = max(existing.bestStars, clampedStars)
            existing.bestAccuracy = max(existing.bestAccuracy, clampedAccuracy)
            records[levelNumber] = existing
        } else {
            records[levelNumber] = LevelRecord(
                isCompleted: true,
                bestStars: clampedStars,
                bestAccuracy: clampedAccuracy
            )
        }

        checkpoints.removeValue(forKey: levelNumber)
        saveRecords()
        saveCheckpoints()
    }

    private func saveRecords() {
        guard persistsToUserDefaults else { return }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func saveCheckpoints() {
        guard persistsToUserDefaults else { return }
        if let data = try? JSONEncoder().encode(checkpoints) {
            UserDefaults.standard.set(data, forKey: checkpointStorageKey)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([Int: LevelRecord].self, from: data) {
            records = decoded
        }

        if let data = UserDefaults.standard.data(forKey: checkpointStorageKey),
           let decoded = try? JSONDecoder().decode([Int: LevelCheckpoint].self, from: data) {
            checkpoints = decoded
        }
    }
}
