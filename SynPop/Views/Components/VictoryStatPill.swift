import SwiftUI

struct VictoryStatPill: View {
    let title: String
    let value: String
    let accent: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .black))
                .foregroundStyle(accent)
                .monospacedDigit()

            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(ForestColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(ForestColor.surfaceMuted, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(ForestColor.border, lineWidth: 1)
        }
    }
}

#Preview {
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        VictoryStatPill(title: "DOĞRULUK", value: "%100", accent: ForestColor.success)
            .padding()
    }
}
