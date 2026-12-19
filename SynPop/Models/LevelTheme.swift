import SwiftUI

struct LevelTheme: Equatable, Hashable {
    let primary: Color
    let secondary: Color
    let icon: String

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primary, secondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static let palette: [LevelTheme] = [
        LevelTheme(
            primary: Color("WoodlandPinePrimary"),
            secondary: Color("WoodlandPineSecondary"),
            icon: "leaf.fill"
        ),
        LevelTheme(
            primary: Color("WoodlandFernPrimary"),
            secondary: Color("WoodlandFernSecondary"),
            icon: "tree.fill"
        ),
        LevelTheme(
            primary: Color("WoodlandEucalyptusPrimary"),
            secondary: Color("WoodlandEucalyptusSecondary"),
            icon: "wind"
        ),
        LevelTheme(
            primary: Color("WoodlandMossPrimary"),
            secondary: Color("WoodlandMossSecondary"),
            icon: "camera.macro"
        ),
        LevelTheme(
            primary: Color("WoodlandCedarPrimary"),
            secondary: Color("WoodlandCedarSecondary"),
            icon: "mountain.2.fill"
        ),
        LevelTheme(
            primary: Color("WoodlandOlivePrimary"),
            secondary: Color("WoodlandOliveSecondary"),
            icon: "sun.max.fill"
        ),
    ]

    static let daily = LevelTheme(
        primary: Color("WoodlandDailyPrimary"),
        secondary: Color("WoodlandDailySecondary"),
        icon: "sun.horizon.fill"
    )

    static func forLevel(_ number: Int) -> LevelTheme {
        if number == GameLevel.dailyNumber {
            return .daily
        }
        let index = max(0, number - 1) % palette.count
        return palette[index]
    }
}
