import SwiftUI

struct MistakeReviewBannerView: View {
    let remainingWords: Int
    let cleanHits: Int
    let requiredCleanHits: Int

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.trianglehead.2.clockwise")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(ForestColor.warning)

                Text("Yanlış Tekrarı")
                    .font(.system(.subheadline, design: .rounded, weight: .black))
                    .foregroundStyle(ForestColor.textPrimary)
            }

            Spacer(minLength: 8)

            if requiredCleanHits > 1 {
                HStack(spacing: 5) {
                    ForEach(0..<requiredCleanHits, id: \.self) { index in
                        let filled = index < cleanHits
                        Circle()
                            .fill(filled ? ForestColor.success : ForestColor.border.opacity(0.55))
                            .frame(width: 10, height: 10)
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        filled ? ForestColor.success : ForestColor.warning.opacity(0.55),
                                        lineWidth: 1
                                    )
                            }
                    }
                }
                .accessibilityLabel("Bu kelime için \(cleanHits) / \(requiredCleanHits) doğru")
            } else {
                Text("\(remainingWords) kelime kaldı")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(ForestColor.warning)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(ForestColor.warningSurface, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(ForestColor.warning.opacity(0.42), lineWidth: 1)
        }
    }
}

#Preview("Gündüz") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        MistakeReviewBannerView(remainingWords: 3, cleanHits: 0, requiredCleanHits: 1)
            .padding()
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        MistakeReviewBannerView(remainingWords: 3, cleanHits: 0, requiredCleanHits: 1)
            .padding()
    }
    .preferredColorScheme(.dark)
}
