import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class AppIconSync {
    @ObservationIgnored
    private let isEnabled: Bool
    @ObservationIgnored
    private let supportsAlternateIcons: () -> Bool
    @ObservationIgnored
    private let isApplicationActive: () -> Bool
    @ObservationIgnored
    private let currentIconName: () -> String?
    @ObservationIgnored
    private let applyIconName: (String?) async throws -> Void

    @ObservationIgnored
    private var desiredIconName: String?
    @ObservationIgnored
    private var hasDesiredIcon = false
    @ObservationIgnored
    private var isApplying = false
    @ObservationIgnored
    private var syncTask: Task<Void, Never>?

    private static var isRunningForPreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    init(
        isEnabled: Bool? = nil,
        supportsAlternateIcons: @escaping () -> Bool = { UIApplication.shared.supportsAlternateIcons },
        isApplicationActive: @escaping () -> Bool = { UIApplication.shared.applicationState == .active },
        currentIconName: @escaping () -> String? = { UIApplication.shared.alternateIconName },
        applyIconName: @escaping (String?) async throws -> Void = { iconName in
            try await UIApplication.shared.setAlternateIconName(iconName)
        }
    ) {
        self.isEnabled = isEnabled ?? !Self.isRunningForPreviews
        self.supportsAlternateIcons = supportsAlternateIcons
        self.isApplicationActive = isApplicationActive
        self.currentIconName = currentIconName
        self.applyIconName = applyIconName
    }

    func sync(to theme: LevelTheme) {
        desiredIconName = theme.alternateIconName
        hasDesiredIcon = true
        triggerSyncIfPossible()
    }

    func syncPendingIfNeeded() {
        guard hasDesiredIcon else { return }
        triggerSyncIfPossible()
    }

    private func triggerSyncIfPossible() {
        guard isEnabled, !isApplying, hasDesiredIcon else { return }
        guard supportsAlternateIcons(), isApplicationActive() else { return }
        guard currentIconName() != desiredIconName else { return }

        isApplying = true
        syncTask = Task { [weak self] in
            await self?.drainPendingUpdates()
        }
    }

    private func drainPendingUpdates() async {
        defer {
            isApplying = false
            syncTask = nil
        }

        while hasDesiredIcon && isEnabled && supportsAlternateIcons() && isApplicationActive() {
            let target = desiredIconName
            if currentIconName() == target {
                return
            }

            do {
                try await applyIconName(target)
            } catch {
                return
            }

            if desiredIconName == target {
                return
            }
        }
    }
}
