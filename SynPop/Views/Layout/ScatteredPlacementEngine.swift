import CoreGraphics
import Foundation

nonisolated enum ScatteredPlacementEngine {
    static let edgeInset: CGFloat = 10
    static let preferredGap: CGFloat = 9

    static func placeFresh(
        items: [ScatteredTileItem],
        previousPlacements: [UUID: CGRect],
        in boundsSize: CGSize,
        rngState: inout UInt64
    ) -> [UUID: CGRect] {
        guard !items.isEmpty, boundsSize.width > 40, boundsSize.height > 40 else {
            return [:]
        }

        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let minRelocationDistance = min(boundsSize.width, boundsSize.height) * 0.16

        for gap in [preferredGap, 6, 4, 2] {
            for _ in 0..<2 {
                if let layout = attemptCenterBiasedPack(
                    items: items,
                    itemByID: itemByID,
                    previousPlacements: previousPlacements,
                    minRelocationDistance: minRelocationDistance,
                    boundsSize: boundsSize,
                    gap: gap,
                    rngState: &rngState
                ) {
                    return recenterGroup(layout, in: boundsSize, rngState: &rngState)
                }
            }
        }

        return fallbackCenteredPack(items: items, boundsSize: boundsSize, rngState: &rngState)
    }

    private static func attemptCenterBiasedPack(
        items: [ScatteredTileItem],
        itemByID: [UUID: ScatteredTileItem],
        previousPlacements: [UUID: CGRect],
        minRelocationDistance: CGFloat,
        boundsSize: CGSize,
        gap: CGFloat,
        rngState: inout UInt64
    ) -> [UUID: CGRect]? {
        // Shuffle ordering with mild area weighting so large phrases pack reliably
        // while keeping placement order genuinely random each round.
        let ordered = items.map { item -> (ScatteredTileItem, CGFloat) in
            let area = item.size.width * item.size.height
            let noise = CGFloat(nextUnit(&rngState)) * 6500
            return (item, area + noise)
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)

        var placed: [UUID: CGRect] = [:]
        var existingRects: [CGRect] = []
        existingRects.reserveCapacity(items.count)

        for item in ordered {
            let partnerRect = placed.first { key, _ in
                key != item.id && itemByID[key]?.groupID == item.groupID
            }?.value

            guard let rect = sampleCenterBiasedRect(
                size: item.size,
                previousRect: previousPlacements[item.id],
                partnerRect: partnerRect,
                minRelocationDistance: minRelocationDistance,
                existing: existingRects,
                boundsSize: boundsSize,
                gap: gap,
                rngState: &rngState
            ) else {
                return nil
            }

            placed[item.id] = rect
            existingRects.append(rect)
        }

        return placed
    }

    private static func sampleCenterBiasedRect(
        size: CGSize,
        previousRect: CGRect?,
        partnerRect: CGRect?,
        minRelocationDistance: CGFloat,
        existing: [CGRect],
        boundsSize: CGSize,
        gap: CGFloat,
        rngState: inout UInt64
    ) -> CGRect? {
        let minX = edgeInset
        let maxX = max(edgeInset, boundsSize.width - edgeInset - size.width)
        let minY = edgeInset
        let maxY = max(edgeInset, boundsSize.height - edgeInset - size.height)

        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2
        let halfSpanX = max(1, (maxX - minX) / 2)
        let halfSpanY = max(1, (maxY - minY) / 2)

        // Spread generously horizontally across the arena while staying generally near the vertical center.
        let stages: [(sigmaX: CGFloat, sigmaY: CGFloat, tries: Int)] = [
            (0.76, 0.44, 68),
            (0.95, 0.64, 64),
            (1.00, 1.00, 56),
        ]

        for stage in stages {
            var valid: [CGRect] = []
            for _ in 0..<stage.tries {
                let x: CGFloat
                let y: CGFloat
                if stage.sigmaX >= 1.0 {
                    x = minX + CGFloat(nextUnit(&rngState)) * (maxX - minX)
                    y = minY + CGFloat(nextUnit(&rngState)) * (maxY - minY)
                } else {
                    let gx = centerX + nextGaussian(&rngState) * halfSpanX * stage.sigmaX
                    let gy = centerY + nextGaussian(&rngState) * halfSpanY * stage.sigmaY
                    if gx < minX || gx > maxX || gy < minY || gy > maxY { continue }
                    x = gx
                    y = gy
                }

                let rect = CGRect(origin: CGPoint(x: x, y: y), size: size)
                if !overlapsAny(rect, existing: existing, gap: gap) {
                    valid.append(rect)
                    if valid.count >= 8 { break }
                }
            }

            if !valid.isEmpty {
                return pickRandomCandidate(
                    from: valid,
                    previousRect: previousRect,
                    partnerRect: partnerRect,
                    minRelocationDistance: minRelocationDistance,
                    rngState: &rngState
                )
            }
        }

        let scanned = denseScanValid(
            size: size,
            existing: existing,
            boundsSize: boundsSize,
            gap: gap,
            rngState: &rngState
        )

        guard !scanned.isEmpty else { return nil }

        let poolCount = max(1, min(14, scanned.count / 3 + 1))
        let topNearCenter = Array(scanned.prefix(poolCount))
        return pickRandomCandidate(
            from: topNearCenter,
            previousRect: previousRect,
            partnerRect: partnerRect,
            minRelocationDistance: minRelocationDistance,
            rngState: &rngState
        )
    }

    private static func pickRandomCandidate(
        from candidates: [CGRect],
        previousRect: CGRect?,
        partnerRect: CGRect?,
        minRelocationDistance: CGFloat,
        rngState: inout UInt64
    ) -> CGRect {
        var pool = candidates

        // Encourage existing tiles to move to a genuinely different position after a match.
        if let previousRect {
            let moved = pool.filter { centerDistance($0, previousRect) >= minRelocationDistance }
            if !moved.isEmpty {
                pool = moved
            }
        }

        // Light soft nudge so synonym pairs aren't always glued edge-to-edge,
        // while still allowing them to be near each other naturally.
        if let partnerRect, pool.count > 1 {
            let notTouching = pool.filter { edgeDistance($0, partnerRect) >= 14 }
            if !notTouching.isEmpty {
                pool = notTouching
            }
        }

        let index = Int(nextUnit(&rngState) * Double(pool.count)) % pool.count
        return pool[index]
    }

    private static func denseScanValid(
        size: CGSize,
        existing: [CGRect],
        boundsSize: CGSize,
        gap: CGFloat,
        rngState: inout UInt64
    ) -> [CGRect] {
        let minX = edgeInset
        let maxX = max(edgeInset, boundsSize.width - edgeInset - size.width)
        let minY = edgeInset
        let maxY = max(edgeInset, boundsSize.height - edgeInset - size.height)
        let centerX = boundsSize.width / 2
        let centerY = boundsSize.height / 2

        let step: CGFloat = 9
        let jitterX = CGFloat(nextUnit(&rngState)) * step
        let jitterY = CGFloat(nextUnit(&rngState)) * step

        var results: [(CGRect, CGFloat)] = []
        var y = minY + min(jitterY, max(0, maxY - minY))
        while y <= maxY + 0.5 {
            let clampedY = min(y, maxY)
            var x = minX + min(jitterX, max(0, maxX - minX))
            while x <= maxX + 0.5 {
                let clampedX = min(x, maxX)
                let rect = CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: size)
                if !overlapsAny(rect, existing: existing, gap: gap) {
                    let distToCenter = hypot(rect.midX - centerX, rect.midY - centerY)
                    results.append((rect, distToCenter))
                }
                x += step
            }
            y += step
        }

        results.sort { $0.1 < $1.1 }
        return results.map(\.0)
    }

    private static func recenterGroup(
        _ placements: [UUID: CGRect],
        in boundsSize: CGSize,
        rngState: inout UInt64
    ) -> [UUID: CGRect] {
        guard !placements.isEmpty else { return placements }

        var minBX = CGFloat.greatestFiniteMagnitude
        var maxBX = -CGFloat.greatestFiniteMagnitude
        var minBY = CGFloat.greatestFiniteMagnitude
        var maxBY = -CGFloat.greatestFiniteMagnitude

        for rect in placements.values {
            minBX = min(minBX, rect.minX)
            maxBX = max(maxBX, rect.maxX)
            minBY = min(minBY, rect.minY)
            maxBY = max(maxBY, rect.maxY)
        }

        let targetCenter = CGPoint(x: boundsSize.width / 2, y: boundsSize.height / 2)
        let groupCenter = CGPoint(x: (minBX + maxBX) / 2, y: (minBY + maxBY) / 2)

        let jitterX = CGFloat(nextUnit(&rngState) * 2 - 1) * min(20, boundsSize.width * 0.05)
        let jitterY = CGFloat(nextUnit(&rngState) * 2 - 1) * min(26, boundsSize.height * 0.05)

        var dx = (targetCenter.x - groupCenter.x) * 0.72 + jitterX
        var dy = (targetCenter.y - groupCenter.y) * 0.72 + jitterY

        let minAllowedDX = edgeInset - minBX
        let maxAllowedDX = (boundsSize.width - edgeInset) - maxBX
        let minAllowedDY = edgeInset - minBY
        let maxAllowedDY = (boundsSize.height - edgeInset) - maxBY

        dx = min(max(dx, minAllowedDX), maxAllowedDX)
        dy = min(max(dy, minAllowedDY), maxAllowedDY)

        var centered: [UUID: CGRect] = [:]
        centered.reserveCapacity(placements.count)
        for (id, rect) in placements {
            centered[id] = rect.offsetBy(dx: dx, dy: dy)
        }
        return centered
    }

    private static func fallbackCenteredPack(
        items: [ScatteredTileItem],
        boundsSize: CGSize,
        rngState: inout UInt64
    ) -> [UUID: CGRect] {
        let shuffled = items.map { ($0, nextUnit(&rngState)) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)

        let gap: CGFloat = 5
        var rows: [[ScatteredTileItem]] = []
        var currentRow: [ScatteredTileItem] = []
        var currentWidth: CGFloat = 0
        let maxRowWidth = max(40, boundsSize.width - edgeInset * 2)

        for item in shuffled {
            let needed = currentRow.isEmpty ? item.size.width : (currentWidth + gap + item.size.width)
            if needed > maxRowWidth && !currentRow.isEmpty {
                rows.append(currentRow)
                currentRow = [item]
                currentWidth = item.size.width
            } else {
                currentRow.append(item)
                currentWidth = needed
            }
        }
        if !currentRow.isEmpty {
            rows.append(currentRow)
        }

        let rowHeights = rows.map { row in row.map(\.size.height).max() ?? 0 }
        let totalHeight = rowHeights.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * gap
        var cursorY = max(edgeInset, (boundsSize.height - totalHeight) / 2)

        var result: [UUID: CGRect] = [:]
        for (rowIndex, row) in rows.enumerated() {
            let rowHeight = rowHeights[rowIndex]
            let rowWidth = row.reduce(CGFloat(0)) { $0 + $1.size.width } + CGFloat(max(0, row.count - 1)) * gap
            var cursorX = max(edgeInset, (boundsSize.width - rowWidth) / 2)

            for item in row {
                let jitterY = CGFloat(nextUnit(&rngState) * 2 - 1) * 3
                let maxX = max(edgeInset, boundsSize.width - edgeInset - item.size.width)
                let maxY = max(edgeInset, boundsSize.height - edgeInset - item.size.height)
                let x = min(max(edgeInset, cursorX), maxX)
                let y = min(max(edgeInset, cursorY + (rowHeight - item.size.height) / 2 + jitterY), maxY)
                result[item.id] = CGRect(origin: CGPoint(x: x, y: y), size: item.size)
                cursorX += item.size.width + gap
            }
            cursorY += rowHeight + gap
        }

        return result
    }

    private static func overlapsAny(_ candidate: CGRect, existing: [CGRect], gap: CGFloat) -> Bool {
        for other in existing {
            if candidate.minX < other.maxX + gap
                && candidate.maxX + gap > other.minX
                && candidate.minY < other.maxY + gap
                && candidate.maxY + gap > other.minY {
                return true
            }
        }
        return false
    }

    private static func centerDistance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        hypot(lhs.midX - rhs.midX, lhs.midY - rhs.midY)
    }

    private static func edgeDistance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let dx = max(0, max(rhs.minX - lhs.maxX, lhs.minX - rhs.maxX))
        let dy = max(0, max(rhs.minY - lhs.maxY, lhs.minY - rhs.maxY))
        return hypot(dx, dy)
    }

    private static func nextGaussian(_ state: inout UInt64) -> CGFloat {
        let u1 = max(1e-7, nextUnit(&state))
        let u2 = nextUnit(&state)
        return CGFloat(sqrt(-2.0 * log(u1)) * cos(2.0 * .pi * u2))
    }

    private static func nextUnit(_ state: inout UInt64) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}
