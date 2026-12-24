import Foundation
import Observation

@Observable
@MainActor
final class ProgressStore {
    private(set) var records: [Int: LevelRecord] = [:]
    private(set) var checkpoints: [Int: LevelCheckpoint] = [:]
    private(set) var hasLoaded = false

    private let storageKey = "SynPop.LevelProgress.v3"
    private let checkpointStorageKey = "SynPop.LevelCheckpoints.v1"
    private let dailySignatureStorageKey = "SynPop.DailyDeckSignature.v1"
    private let etapThemeBagStorageKey = "SynPop.EtapThemeBag.v1"
    private let persistsToUserDefaults: Bool

    @ObservationIgnored
    private var etapThemeBag: [Int] = []
    @ObservationIgnored
    private var lastDrawnEtapThemeIndex: Int?

    init(deferLoad: Bool = false) {
        self.persistsToUserDefaults = true
        if !deferLoad {
            load()
            hasLoaded = true
        }
    }

    init(
        previewRecords: [Int: LevelRecord],
        previewCheckpoints: [Int: LevelCheckpoint] = [:]
    ) {
        self.persistsToUserDefaults = false
        self.records = previewRecords
        self.checkpoints = previewCheckpoints
        ensureEtapThemeBagReady(persistIfChanged: false)
        self.hasLoaded = true
    }

    func loadIfNeeded() async {
        guard persistsToUserDefaults, !hasLoaded else { return }

        let recordsKey = storageKey
        let checkpointsKey = checkpointStorageKey
        let bagKey = etapThemeBagStorageKey
        let rawPayload = await Task.detached(priority: .userInitiated) {
            let defaults = UserDefaults.standard
            let bagDict = defaults.dictionary(forKey: bagKey)
            return (
                recordsData: defaults.data(forKey: recordsKey),
                checkpointsData: defaults.data(forKey: checkpointsKey),
                themeBagRemaining: bagDict?["remaining"] as? [Int],
                themeBagLast: bagDict?["last"] as? Int
            )
        }.value

        guard !hasLoaded else { return }
        applyLoadedData(
            recordsData: rawPayload.recordsData,
            checkpointsData: rawPayload.checkpointsData,
            themeBagRemaining: rawPayload.themeBagRemaining,
            themeBagLast: rawPayload.themeBagLast
        )
        hasLoaded = true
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

    func peekNextEtapThemeIndex(paletteCount: Int = LevelTheme.etapPalette.count) -> Int {
        guard paletteCount > 0 else { return 0 }
        if let candidate = etapThemeBag.last, candidate >= 0, candidate < paletteCount {
            return candidate
        }
        return 0
    }

    func drawNextEtapThemeIndex(paletteCount: Int = LevelTheme.etapPalette.count) -> Int {
        guard paletteCount > 0 else { return 0 }
        ensureEtapThemeBagReady(paletteCount: paletteCount, persistIfChanged: false)

        let drawn = etapThemeBag.removeLast()
        lastDrawnEtapThemeIndex = drawn

        if etapThemeBag.isEmpty {
            refillEtapThemeBag(paletteCount: paletteCount, avoiding: drawn)
        }

        saveEtapThemeBag()
        return drawn
    }

    private func ensureEtapThemeBagReady(
        paletteCount: Int = LevelTheme.etapPalette.count,
        persistIfChanged: Bool
    ) {
        guard paletteCount > 0 else {
            etapThemeBag = []
            lastDrawnEtapThemeIndex = nil
            return
        }

        let originalBag = etapThemeBag
        var seen: Set<Int> = []
        etapThemeBag = originalBag.filter { $0 >= 0 && $0 < paletteCount && seen.insert($0).inserted }
        var didMutate = etapThemeBag != originalBag

        if let last = lastDrawnEtapThemeIndex, !(0..<paletteCount).contains(last) {
            lastDrawnEtapThemeIndex = nil
            didMutate = true
        }

        if etapThemeBag.isEmpty {
            refillEtapThemeBag(paletteCount: paletteCount, avoiding: lastDrawnEtapThemeIndex)
            didMutate = true
        }

        if persistIfChanged && didMutate {
            saveEtapThemeBag()
        }
    }

    private func refillEtapThemeBag(paletteCount: Int, avoiding previousIndex: Int?) {
        guard paletteCount > 0 else {
            etapThemeBag = []
            return
        }
        var fresh = Array(0..<paletteCount).shuffled()
        if paletteCount > 1, let previousIndex, fresh.last == previousIndex {
            fresh.swapAt(0, fresh.count - 1)
        }
        etapThemeBag = fresh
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

    private func saveEtapThemeBag() {
        guard persistsToUserDefaults else { return }
        var payload: [String: Any] = ["remaining": etapThemeBag]
        if let lastDrawnEtapThemeIndex {
            payload["last"] = lastDrawnEtapThemeIndex
        }
        UserDefaults.standard.set(payload, forKey: etapThemeBagStorageKey)
    }

    private func load() {
        let defaults = UserDefaults.standard
        let bagDict = defaults.dictionary(forKey: etapThemeBagStorageKey)
        applyLoadedData(
            recordsData: defaults.data(forKey: storageKey),
            checkpointsData: defaults.data(forKey: checkpointStorageKey),
            themeBagRemaining: bagDict?["remaining"] as? [Int],
            themeBagLast: bagDict?["last"] as? Int
        )
    }

    private func applyLoadedData(
        recordsData: Data?,
        checkpointsData: Data?,
        themeBagRemaining: [Int]?,
        themeBagLast: Int?
    ) {
        if let recordsData,
           let decoded = try? JSONDecoder().decode([Int: LevelRecord].self, from: recordsData) {
            records = decoded
        }

        if let checkpointsData,
           let decoded = try? JSONDecoder().decode([Int: LevelCheckpoint].self, from: checkpointsData) {
            checkpoints = decoded
        }

        if let themeBagRemaining {
            etapThemeBag = themeBagRemaining
        }
        lastDrawnEtapThemeIndex = themeBagLast
        ensureEtapThemeBagReady(persistIfChanged: false)
    }
}
