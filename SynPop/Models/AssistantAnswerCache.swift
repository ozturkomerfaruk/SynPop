import Foundation

@MainActor
final class AssistantAnswerCache {
    nonisolated static let defaultMaxEntries = 1_000

    nonisolated private static let directoryName = "SynPop"
    nonisolated private static let fileName = "assistant-answer-cache-v1.json"
    private static let saveDebounceInterval: Duration = .milliseconds(350)

    private let fileURL: URL?
    private let maxEntries: Int

    private var entries: [String: CachedAssistantAnswer]
    private var hasLoaded: Bool
    private var preloadTask: Task<Void, Never>?
    private var debounceSaveTask: Task<Void, Never>?
    private var activeWriteTask: Task<Void, Never>?
    private var hasPendingSave = false
    private var modifiedKeys: Set<String> = []
    private var removedKeys: Set<String> = []
    private var didClearBeforeLoad = false

    init(
        fileURL: URL? = AssistantAnswerCache.defaultFileURL(),
        maxEntries: Int = AssistantAnswerCache.defaultMaxEntries,
        initialEntries: [String: CachedAssistantAnswer] = [:]
    ) {
        self.fileURL = fileURL
        self.maxEntries = max(1, maxEntries)
        self.entries = initialEntries
        self.hasLoaded = (fileURL == nil) || !initialEntries.isEmpty
    }

    var count: Int {
        ensureLoadedSync()
        return entries.count
    }

    func preload() async {
        guard !hasLoaded, let fileURL else { return }

        if let existingTask = preloadTask {
            await existingTask.value
            return
        }

        let task = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                Self.readEntries(from: fileURL)
            }.value
            guard let self else { return }
            self.mergeLoadedEntries(loaded)
            self.preloadTask = nil
        }

        preloadTask = task
        await task.value
    }

    func entry(for key: String, promptVersion: Int) -> CachedAssistantAnswer? {
        ensureLoadedSync()
        guard var cached = entries[key] else { return nil }
        guard cached.promptVersion == promptVersion else {
            entries.removeValue(forKey: key)
            modifiedKeys.remove(key)
            removedKeys.insert(key)
            scheduleSave()
            return nil
        }

        cached.lastAccessedAt = .now
        entries[key] = cached
        return cached
    }

    func store(
        answer: String,
        languageCode: String,
        promptVersion: Int,
        for key: String
    ) {
        ensureLoadedSync()
        let now = Date.now
        entries[key] = CachedAssistantAnswer(
            answer: answer,
            languageCode: languageCode,
            promptVersion: promptVersion,
            updatedAt: now,
            lastAccessedAt: now
        )
        modifiedKeys.insert(key)
        removedKeys.remove(key)

        if entries.count > maxEntries {
            evictLeastRecentlyUsed()
        }

        scheduleSave()
    }

    func remove(for key: String) {
        ensureLoadedSync()
        guard entries.removeValue(forKey: key) != nil else { return }
        modifiedKeys.remove(key)
        removedKeys.insert(key)
        scheduleSave()
    }

    func clear() {
        didClearBeforeLoad = !hasLoaded
        hasLoaded = true
        preloadTask?.cancel()
        preloadTask = nil
        entries.removeAll(keepingCapacity: false)
        modifiedKeys.removeAll()
        removedKeys.removeAll()
        scheduleSave()
    }

    func flush() {
        guard hasPendingSave else { return }
        debounceSaveTask?.cancel()
        debounceSaveTask = nil
        commitSaveAsync()
    }

    private func ensureLoadedSync() {
        guard !hasLoaded, let fileURL else { return }
        preloadTask?.cancel()
        preloadTask = nil
        let loaded = Self.readEntries(from: fileURL)
        mergeLoadedEntries(loaded)
    }

    private func mergeLoadedEntries(_ loaded: [String: CachedAssistantAnswer]) {
        guard !hasLoaded else { return }
        hasLoaded = true

        guard !didClearBeforeLoad else {
            didClearBeforeLoad = false
            modifiedKeys.removeAll()
            removedKeys.removeAll()
            return
        }

        for (key, value) in loaded where !modifiedKeys.contains(key) && !removedKeys.contains(key) {
            entries[key] = value
        }
        modifiedKeys.removeAll()
        removedKeys.removeAll()

        if entries.count > maxEntries {
            evictLeastRecentlyUsed()
            scheduleSave()
        }
    }

    private func evictLeastRecentlyUsed() {
        let targetCount = max(1, maxEntries - max(1, maxEntries / 10))
        let overflow = entries.count - targetCount
        guard overflow > 0 else { return }

        let keysToEvict = entries
            .sorted { lhs, rhs in
                if lhs.value.lastAccessedAt != rhs.value.lastAccessedAt {
                    return lhs.value.lastAccessedAt < rhs.value.lastAccessedAt
                }
                return lhs.value.updatedAt < rhs.value.updatedAt
            }
            .prefix(overflow)
            .map(\.key)

        for key in keysToEvict {
            entries.removeValue(forKey: key)
            modifiedKeys.remove(key)
            removedKeys.insert(key)
        }
    }

    private func scheduleSave() {
        guard fileURL != nil else { return }
        hasPendingSave = true
        debounceSaveTask?.cancel()
        debounceSaveTask = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDebounceInterval)
            guard !Task.isCancelled, let self else { return }
            self.debounceSaveTask = nil
            self.commitSaveAsync()
        }
    }

    private func commitSaveAsync() {
        guard hasPendingSave, let fileURL else { return }
        hasPendingSave = false

        let payload = AssistantCachePayload(
            schemaVersion: AssistantCachePayload.currentSchemaVersion,
            entries: entries
        )
        let previousWrite = activeWriteTask
        activeWriteTask = Task.detached(priority: .utility) {
            _ = await previousWrite?.value
            Self.writePayload(payload, to: fileURL)
        }
    }

    nonisolated static func defaultFileURL() -> URL? {
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }

        return appSupport
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    nonisolated private static func readEntries(from url: URL) -> [String: CachedAssistantAnswer] {
        guard let data = try? Data(contentsOf: url) else {
            return [:]
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(AssistantCachePayload.self, from: data),
              payload.schemaVersion == AssistantCachePayload.currentSchemaVersion else {
            return [:]
        }

        return payload.entries
    }

    nonisolated private static func writePayload(_ payload: AssistantCachePayload, to url: URL) {
        let fileManager = FileManager.default
        let directory = url.deletingLastPathComponent()

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(payload)
            try data.write(to: url, options: [.atomic])

            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            var mutableURL = url
            try? mutableURL.setResourceValues(resourceValues)
        } catch {
            // Persistent write is best-effort; in-memory entries remain available.
        }
    }
}
