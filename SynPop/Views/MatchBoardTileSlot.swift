import SwiftUI

struct MatchBoardTileSlot: View {
    let tile: MatchTile
    let rect: CGRect
    let maxTileWidth: CGFloat
    let theme: LevelTheme
    let isSelected: Bool
    let isWrong: Bool
    let isDisabled: Bool
    let reduceMotion: Bool
    let onTap: () -> Void

    @State private var hasAppeared = false

    private var restingAngle: Angle {
        guard !reduceMotion else { return .zero }
        let bytes = tile.id.uuid
        let hash = Int(bytes.0) ^ (Int(bytes.5) << 4) ^ Int(bytes.11)
        let normalized = Double(hash % 11 - 5) / 5.0 // -1.0 ... +1.0
        return .degrees(normalized * 2.4)
    }

    var body: some View {
        MatchTileButton(
            term: tile.term,
            theme: theme,
            isSelected: isSelected,
            isWrong: isWrong,
            isDisabled: isDisabled,
            action: onTap
        )
        .frame(maxWidth: maxTileWidth)
        .rotationEffect(isSelected ? .zero : restingAngle)
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isSelected)
        .position(x: rect.midX, y: rect.midY)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: rect)
        .opacity(hasAppeared ? 1 : 0)
        .zIndex(isSelected ? 10 : (isWrong ? 8 : 1))
        .onAppear {
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    hasAppeared = true
                }
            }
        }
    }
}
