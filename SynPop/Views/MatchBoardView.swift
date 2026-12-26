import SwiftUI

private struct TileSizesPreferenceKey: PreferenceKey {
    nonisolated static let defaultValue: [UUID: CGSize] = [:]

    nonisolated static func reduce(value: inout [UUID: CGSize], nextValue: () -> [UUID: CGSize]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

struct MatchBoardView: View {
    let boardID: UUID
    let layoutRevision: Int
    let tiles: [MatchTile]
    let matchedCount: Int
    let totalPairs: Int
    let isMistakeReview: Bool
    let theme: LevelTheme
    let selectedTile: MatchTile?
    let wrongTileIDs: Set<UUID>
    let onTap: (MatchTile) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var boardSize: CGSize = .zero
    @State private var measuredSizes: [UUID: CGSize] = [:]
    @State private var placements: [UUID: CGRect] = [:]
    @State private var placedRevision = -1
    @State private var rngState: UInt64 = UInt64.random(in: 1...UInt64.max)

    private var maxTileWidth: CGFloat {
        min(210, max(120, boardSize.width * 0.52))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if isMistakeReview {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.trianglehead.2.clockwise")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(ForestColor.warning)

                        Text("Yanlış Tekrarı")
                            .font(.system(.subheadline, design: .rounded, weight: .black))
                            .foregroundStyle(ForestColor.warning)
                    }
                } else {
                    Text("Eş anlamlı çiftleri eşleştir")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primary)
                }

                Spacer()

                Text("\(matchedCount)/\(totalPairs) çift")
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .foregroundStyle(isMistakeReview ? ForestColor.warning : theme.primary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.14) : .easeInOut(duration: 0.22),
                value: isMistakeReview
            )
            .animation(
                reduceMotion ? .easeInOut(duration: 0.14) : .easeInOut(duration: 0.28),
                value: theme
            )

            ZStack {
                // Soft game arena backdrop with warm center focus
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                (isMistakeReview ? ForestColor.warning : theme.primary)
                                    .opacity(colorScheme == .dark ? 0.16 : 0.12),
                                theme.surface(for: colorScheme)
                                    .opacity(colorScheme == .dark ? 0.56 : 0.62),
                            ],
                            center: .center,
                            startRadius: 24,
                            endRadius: 340
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(
                                (isMistakeReview ? ForestColor.warning : theme.primary)
                                    .opacity(colorScheme == .dark ? 0.22 : 0.18),
                                lineWidth: 1.2
                            )
                    }
                    .animation(
                        reduceMotion ? .easeInOut(duration: 0.14) : .easeInOut(duration: 0.22),
                        value: isMistakeReview
                    )
                    .animation(
                        reduceMotion ? .easeInOut(duration: 0.14) : .easeInOut(duration: 0.28),
                        value: theme
                    )

                if boardSize.width > 40, boardSize.height > 40 {
                    // Lightweight hidden measurement pass: batches all tile sizes into a single
                    // PreferenceKey update per layout pass instead of per-tile state mutations.
                    ZStack {
                        ForEach(tiles) { tile in
                            TermLabelView(
                                term: tile.term,
                                alignment: .center,
                                font: MatchTileButton.labelFont,
                                accentColor: theme.hintAccent,
                                compact: true
                            )
                            .padding(.horizontal, MatchTileButton.horizontalPadding)
                            .padding(.vertical, MatchTileButton.verticalPadding)
                            .padding(.bottom, MatchTileButton.bottomLipPadding)
                            .background {
                                GeometryReader { proxy in
                                    let size = proxy.size
                                    Color.clear.preference(
                                        key: TileSizesPreferenceKey.self,
                                        value: (size.width > 1 && size.height > 1)
                                            ? [tile.id: CGSize(width: ceil(size.width), height: ceil(size.height))]
                                            : [:]
                                    )
                                }
                            }
                            .frame(maxWidth: maxTileWidth)
                        }
                    }
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onPreferenceChange(TileSizesPreferenceKey.self, perform: applyMeasuredSizes)

                    // Visible placed tiles: existing tiles glide calmly; new tiles fade directly in place.
                    ForEach(tiles) { tile in
                        if let rect = placements[tile.id] {
                            MatchBoardTileSlot(
                                tile: tile,
                                rect: rect,
                                maxTileWidth: maxTileWidth,
                                theme: theme,
                                isSelected: selectedTile?.id == tile.id,
                                isWrong: wrongTileIDs.contains(tile.id),
                                reduceMotion: reduceMotion
                            ) {
                                onTap(tile)
                            }
                            .transition(.opacity)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                guard newSize.width > 40, newSize.height > 40 else { return }
                let changed = abs(newSize.width - boardSize.width) > 4
                    || abs(newSize.height - boardSize.height) > 4
                if changed {
                    boardSize = newSize
                    placedRevision = -1
                    recomputePlacementsIfReady()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: boardID) {
            pruneStaleMeasurements()
            placedRevision = -1
            recomputePlacementsIfReady()
        }
        .onChange(of: layoutRevision) {
            recomputePlacementsIfReady()
        }
        .onChange(of: tiles) {
            pruneStaleMeasurements()
            recomputePlacementsIfReady()
        }
    }

    private func applyMeasuredSizes(_ reportedSizes: [UUID: CGSize]) {
        var didChange = false
        var resizedExistingTile = false

        for (tileID, snappedSize) in reportedSizes {
            guard snappedSize.width > 1, snappedSize.height > 1 else { continue }
            let previousSize = measuredSizes[tileID]
            let changed = previousSize.map {
                abs($0.width - snappedSize.width) > 0.5
                    || abs($0.height - snappedSize.height) > 0.5
            } ?? true
            if changed {
                measuredSizes[tileID] = snappedSize
                didChange = true
                if previousSize != nil {
                    resizedExistingTile = true
                }
            }
        }

        guard didChange else { return }
        if resizedExistingTile {
            placedRevision = -1
        }
        recomputePlacementsIfReady()
    }

    private func pruneStaleMeasurements() {
        let activeIDs = Set(tiles.map(\.id))
        measuredSizes = measuredSizes.filter { activeIDs.contains($0.key) }
        placements = placements.filter { activeIDs.contains($0.key) }
    }

    private func recomputePlacementsIfReady() {
        guard boardSize.width > 40, boardSize.height > 40 else { return }

        if tiles.isEmpty {
            if !placements.isEmpty {
                placements = [:]
            }
            placedRevision = layoutRevision
            return
        }

        let hasUnplacedTiles = tiles.contains { placements[$0.id] == nil }
        let needsNewLayout = placedRevision != layoutRevision || hasUnplacedTiles
        guard needsNewLayout, measuredSizes.count >= tiles.count else { return }

        var items: [ScatteredTileItem] = []
        items.reserveCapacity(tiles.count)

        for tile in tiles {
            guard let size = measuredSizes[tile.id] else {
                return
            }
            items.append(ScatteredTileItem(id: tile.id, groupID: tile.groupID, size: size))
        }

        let activeIDs = Set(tiles.map(\.id))
        let previousForExisting = placements.filter { activeIDs.contains($0.key) }

        let nextPlacements = ScatteredPlacementEngine.placeFresh(
            items: items,
            previousPlacements: previousForExisting,
            in: boardSize,
            rngState: &rngState
        )
        placedRevision = layoutRevision

        if hasUnplacedTiles && !reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                placements = nextPlacements
            }
        } else {
            placements = nextPlacements
        }
    }
}

#Preview {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        MatchBoardView(
            boardID: UUID(),
            layoutRevision: 1,
            tiles: [
                MatchTile(groupID: "1", term: SynonymTerm(raw: "indispensable")),
                MatchTile(groupID: "1", term: SynonymTerm(raw: "essential")),
                MatchTile(groupID: "2", term: SynonymTerm(raw: "contract (disease)")),
                MatchTile(groupID: "2", term: SynonymTerm(raw: "catch (disease)")),
                MatchTile(groupID: "3", term: SynonymTerm(raw: "overwhelming")),
                MatchTile(groupID: "3", term: SynonymTerm(raw: "intense")),
                MatchTile(groupID: "4", term: SynonymTerm(raw: "demanding")),
                MatchTile(groupID: "4", term: SynonymTerm(raw: "challenging")),
                MatchTile(groupID: "5", term: SynonymTerm(raw: "inventive")),
                MatchTile(groupID: "5", term: SynonymTerm(raw: "creative")),
            ],
            matchedCount: 3,
            totalPairs: 23,
            isMistakeReview: false,
            theme: LevelTheme.forLevel(1),
            selectedTile: nil,
            wrongTileIDs: []
        ) { _ in }
        .padding(.horizontal, 6)
    }
}
