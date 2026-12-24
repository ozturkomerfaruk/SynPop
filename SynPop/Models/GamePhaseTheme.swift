import SwiftUI

struct GamePhaseTheme: Equatable, Hashable {
    let primary: Color
    let secondary: Color

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primary, secondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static let palette: [GamePhaseTheme] = [
        GamePhaseTheme(
            primary: Color("PhaseEmeraldPrimary"),
            secondary: Color("PhaseEmeraldSecondary")
        ),
        GamePhaseTheme(
            primary: Color("PhaseCobaltPrimary"),
            secondary: Color("PhaseCobaltSecondary")
        ),
        GamePhaseTheme(
            primary: Color("PhaseVioletPrimary"),
            secondary: Color("PhaseVioletSecondary")
        ),
        GamePhaseTheme(
            primary: Color("PhaseRosePrimary"),
            secondary: Color("PhaseRoseSecondary")
        ),
        GamePhaseTheme(
            primary: Color("PhaseLagoonPrimary"),
            secondary: Color("PhaseLagoonSecondary")
        ),
        GamePhaseTheme(
            primary: Color("PhaseOlivePrimary"),
            secondary: Color("PhaseOliveSecondary")
        ),
    ]

    static func forPhase(_ index: Int) -> GamePhaseTheme {
        let count = palette.count
        guard count > 0 else {
            return GamePhaseTheme(primary: ForestColor.primary, secondary: ForestColor.secondary)
        }
        let normalized = ((index % count) + count) % count
        return palette[normalized]
    }
}
