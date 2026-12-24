import SwiftUI

struct PopBurstView: View {
    let trigger: Int
    let theme: LevelTheme
    let isCelebration: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstStart: Date?

    private var duration: TimeInterval {
        isCelebration ? 1.15 : 0.58
    }

    var body: some View {
        Group {
            if let start = burstStart, !reduceMotion {
                TimelineView(.animation) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(start)
                    let progress = min(1, max(0, elapsed / duration))

                    if progress < 1 {
                        Canvas { context, size in
                            drawBurst(in: &context, size: size, progress: progress)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) {
            guard trigger > 0,
                  !reduceMotion,
                  ProcessInfo.processInfo.thermalState != .critical else {
                return
            }
            burstStart = .now
        }
        .task(id: burstStart) {
            guard burstStart != nil else { return }
            try? await Task.sleep(for: .seconds(duration + 0.05))
            guard !Task.isCancelled else { return }
            burstStart = nil
        }
        .onDisappear {
            burstStart = nil
        }
    }

    private func drawBurst(in context: inout GraphicsContext, size: CGSize, progress: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height * (isCelebration ? 0.36 : 0.48))
        let eased = 1 - pow(1 - progress, 3)
        let alpha = max(0, (1 - progress) * 0.78)

        let ringRadius = (isCelebration ? 190.0 : 105.0) * eased
        let ringRect = CGRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2,
            height: ringRadius * 2
        )
        context.stroke(
            Path(ellipseIn: ringRect),
            with: .color(theme.primary.opacity(alpha * 0.42)),
            lineWidth: max(1, (isCelebration ? 4 : 2.5) * (1 - progress))
        )

        let count = isCelebration ? 26 : 14
        let colors: [Color] = [
            theme.primary,
            theme.secondary,
            theme.hintAccent,
            ForestColor.gold,
            ForestColor.success,
        ]

        for i in 0..<count {
            let seed = Double(trigger * 37 + i * 19)
            let angle = (Double(i) / Double(count)) * .pi * 2 + sin(seed) * 0.25
            let maxDistance = (isCelebration ? 165.0 : 95.0) * (0.55 + abs(cos(seed * 1.3)) * 0.6)
            let gravity = isCelebration ? (progress * progress * 70) : (progress * progress * 20)

            let x = center.x + cos(angle) * maxDistance * eased
            let y = center.y + sin(angle) * maxDistance * eased + gravity
            let particleSize = (isCelebration ? 8.5 : 6.5) * (0.6 + abs(sin(seed * 2.1)) * 0.45) * (1 - progress * 0.6)

            let color = colors[i % colors.count].opacity(alpha)
            let rect = CGRect(
                x: x - particleSize / 2,
                y: y - particleSize / 2,
                width: particleSize,
                height: particleSize
            )

            context.fill(Path(ellipseIn: rect), with: .color(color))
        }
    }
}

#Preview {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        PopBurstView(trigger: 1, theme: LevelTheme.forLevel(1), isCelebration: true)
    }
}
