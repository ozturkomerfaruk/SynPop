import Foundation
import Observation

@Observable
@MainActor
final class ProgressStore {
    private(set) var records: [Int: LevelRecord] = [:]
    private(set) var checkpoints: [Int: LevelCheckpoint] = [:]
    private(set) var activeThemeIndex: Int
    private(set) var hasLoaded = false

    private let storageKey = "SynPop.LevelProgress.v3"
    private let checkpointStorageKey = "SynPop.LevelCheckpoints.v1"
    private let dailySignatureStorageKey = "SynPop.DailyDeckSignature.v1"
    private let activeThemeIndexStorageKey = "SynPop.ActiveThemeIndex.v1"
    private let etapThemeBagStorageKey = "SynPop.EtapThemeBag.v1"
    private let persistsToUserDefaults: Bool

    @ObservationIgnored
    private var etapThemeBag: [Int] = []
    @ObservationIgnored
    private var lastDrawnEtapThemeIndex: Int?

    var activeTheme: LevelTheme {
        LevelTheme.forEtap(activeThemeIndex)
    }

    init(deferLoad: Bool = false) {
        self.persistsToUserDefaults = true
        let paletteCount = LevelTheme.etapPalette.count
        let savedIndex = UserDefaults.standard.object(forKey: activeThemeIndexStorageKey) as? Int
        if let savedIndex, (0..<paletteCount).contains(savedIndex) {
            self.activeThemeIndex = savedIndex
            self.lastDrawnEtapThemeIndex = savedIndex
        } else {
            let initial = paletteCount > 0 ? Int.random(in: 0..<paletteCount) : 0
            self.activeThemeIndex = initial
            self.lastDrawnEtapThemeIndex = initial
        }

        if !deferLoad {
            load()
            hasLoaded = true
        }
    }

    init(
        previewRecords: [Int: LevelRecord],
        previewCheckpoints: [Int: LevelCheckpoint] = [:],
        previewThemeIndex: Int = 0
    ) {
        self.persistsToUserDefaults = false
        let paletteCount = max(1, LevelTheme.etapPalette.count)
        let normalized = ((previewThemeIndex % paletteCount) + paletteCount) % paletteCount
        self.records = previewRecords
        self.checkpoints = previewCheckpoints
        self.activeThemeIndex = normalized
        self.lastDrawnEtapThemeIndex = normalized
        ensureEtapThemeBagReady(
            paletteCount: LevelTheme.etapPalette.count,
            excludingOnInitialFill: normalized,
            persistIfChanged: false
        )
        self.hasLoaded = true
    }

    func loadIfNeeded() async {
        guard persistsToUserDefaults, !hasLoaded else { return }

        let recordsKey = storageKey
        let checkpointsKey = checkpointStorageKey
        let themeIndexKey = activeThemeIndexStorageKey
        let bagKey = etapThemeBagStorageKey
        let rawPayload = await Task.detached(priority: .userInitiated) {
            let defaults = UserDefaults.standard
            let bagDict = defaults.dictionary(forKey: bagKey)
            return (
                recordsData: defaults.data(forKey: recordsKey),
                checkpointsData: defaults.data(forKey: checkpointsKey),
                savedThemeIndex: defaults.object(forKey: themeIndexKey) as? Int,
                themeBagRemaining: bagDict?["remaining"] as? [Int],
                themeBagLast: bagDict?["last"] as? Int
            )
        }.value

        guard !hasLoaded else { return }
        applyLoadedData(
            recordsData: rawPayload.recordsData,
            checkpointsData: rawPayload.checkpointsData,
            savedThemeIndex: rawPayload.savedThemeIndex,
            themeBagRemaining: rawPayload.themeBagRemaining,
            themeBagLast: rawPayload.themeBagLast
        )
        hasLoaded = true
    }

    func totalStars(for levels: [GameLevel]) -> Int {
        levels.reduce(0) { $0 + stars(for: $1.number) }
    }

    func completedCount(for levels: [GameLevel]) -> Int {
        levels.count { isCompleted(levelNumber: $0.number) }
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

    func resetCurrentEtap(for levelNumber: Int) {
        guard let existing = checkpoints[levelNumber] else { return }
        let updated = existing.resettingCurrentEtap()
        if updated.hasProgress {
            checkpoints[levelNumber] = updated
        } else {
            checkpoints.removeValue(forKey: levelNumber)
        }
        saveCheckpoints()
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

    /// Advances the global app theme to the next non-repeating theme in the shuffled bag.
    /// Called on every completed phase, game, or etap transition so re-entering or restarting
    /// preserves the persisted theme while progression refreshes the whole app palette.
    @discardableResult
    func advanceAppTheme(paletteCount: Int? = nil) -> LevelTheme {
        let resolvedPaletteCount = paletteCount ?? LevelTheme.etapPalette.count
        guard resolvedPaletteCount > 0 else { return activeTheme }
        ensureEtapThemeBagReady(
            paletteCount: resolvedPaletteCount,
            excludingOnInitialFill: activeThemeIndex,
            persistIfChanged: false
        )

        let drawn = etapThemeBag.removeLast()
        activeThemeIndex = drawn
        lastDrawnEtapThemeIndex = drawn

        if etapThemeBag.isEmpty {
            refillEtapThemeBag(paletteCount: resolvedPaletteCount, avoiding: drawn)
        }

        saveThemeState()
        return activeTheme
    }

    private func ensureEtapThemeBagReady(
        paletteCount: Int? = nil,
        excludingOnInitialFill excludedIndex: Int? = nil,
        persistIfChanged: Bool
    ) {
        let resolvedPaletteCount = paletteCount ?? LevelTheme.etapPalette.count
        guard resolvedPaletteCount > 0 else {
            etapThemeBag = []
            lastDrawnEtapThemeIndex = nil
            return
        }

        let originalBag = etapThemeBag
        var seen: Set<Int> = []
        etapThemeBag = originalBag.filter { $0 >= 0 && $0 < resolvedPaletteCount && seen.insert($0).inserted }
        var didMutate = etapThemeBag != originalBag

        if let last = lastDrawnEtapThemeIndex, !(0..<resolvedPaletteCount).contains(last) {
            lastDrawnEtapThemeIndex = nil
            didMutate = true
        }

        if etapThemeBag.isEmpty {
            if let excludedIndex, (0..<resolvedPaletteCount).contains(excludedIndex), resolvedPaletteCount > 1 {
                etapThemeBag = (0..<resolvedPaletteCount).filter { $0 != excludedIndex }.shuffled()
            } else {
                refillEtapThemeBag(paletteCount: resolvedPaletteCount, avoiding: lastDrawnEtapThemeIndex)
            }
            didMutate = true
        }

        if persistIfChanged && didMutate {
            saveThemeState()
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

    private func saveThemeState() {
        guard persistsToUserDefaults else { return }
        let defaults = UserDefaults.standard
        defaults.set(activeThemeIndex, forKey: activeThemeIndexStorageKey)
        var payload: [String: Any] = ["remaining": etapThemeBag]
        if let lastDrawnEtapThemeIndex {
            payload["last"] = lastDrawnEtapThemeIndex
        }
        defaults.set(payload, forKey: etapThemeBagStorageKey)
    }

    private func load() {
        let defaults = UserDefaults.standard
        let bagDict = defaults.dictionary(forKey: etapThemeBagStorageKey)
        applyLoadedData(
            recordsData: defaults.data(forKey: storageKey),
            checkpointsData: defaults.data(forKey: checkpointStorageKey),
            savedThemeIndex: defaults.object(forKey: activeThemeIndexStorageKey) as? Int,
            themeBagRemaining: bagDict?["remaining"] as? [Int],
            themeBagLast: bagDict?["last"] as? Int
        )
    }

    private func applyLoadedData(
        recordsData: Data?,
        checkpointsData: Data?,
        savedThemeIndex: Int?,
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

        let paletteCount = LevelTheme.etapPalette.count
        var needsInitialThemeSave = false
        if let savedThemeIndex, (0..<paletteCount).contains(savedThemeIndex) {
            if activeThemeIndex != savedThemeIndex {
                activeThemeIndex = savedThemeIndex
            }
        } else {
            needsInitialThemeSave = true
        }

        if let themeBagRemaining {
            etapThemeBag = themeBagRemaining
        }
        lastDrawnEtapThemeIndex = themeBagLast ?? activeThemeIndex

        ensureEtapThemeBagReady(
            paletteCount: paletteCount,
            excludingOnInitialFill: activeThemeIndex,
            persistIfChanged: false
        )

        if needsInitialThemeSave {
            saveThemeState()
        }
    }
}
