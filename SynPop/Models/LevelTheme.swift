import SwiftUI

struct LevelTheme: Equatable, Hashable {
    let primary: Color
    let secondary: Color
    let icon: String
    let alternateIconName: String?

    init(
        primary: Color,
        secondary: Color,
        icon: String,
        alternateIconName: String? = nil
    ) {
        self.primary = primary
        self.secondary = secondary
        self.icon = icon
        self.alternateIconName = alternateIconName
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primary, secondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var hintAccent: Color {
        primary.opacity(0.88)
    }

    func backgroundTop(for colorScheme: ColorScheme) -> Color {
        Color(.themeBaseTop).mix(
            with: primary,
            by: colorScheme == .dark ? 0.12 : 0.08,
            in: .perceptual
        )
    }

    func backgroundBottom(for colorScheme: ColorScheme) -> Color {
        Color(.themeBaseBottom).mix(
            with: secondary,
            by: colorScheme == .dark ? 0.16 : 0.12,
            in: .perceptual
        )
    }

    func surface(for colorScheme: ColorScheme) -> Color {
        Color(.themeBaseSurface).mix(
            with: primary,
            by: colorScheme == .dark ? 0.11 : 0.05,
            in: .perceptual
        )
    }

    func surfaceElevated(for colorScheme: ColorScheme) -> Color {
        Color(.themeBaseElevated).mix(
            with: primary,
            by: colorScheme == .dark ? 0.14 : 0.04,
            in: .perceptual
        )
    }

    func surfaceMuted(for colorScheme: ColorScheme) -> Color {
        Color(.themeBaseMuted).mix(
            with: primary,
            by: colorScheme == .dark ? 0.10 : 0.07,
            in: .perceptual
        )
    }

    func border(for colorScheme: ColorScheme) -> Color {
        primary.opacity(colorScheme == .dark ? 0.34 : 0.24)
    }

    static let palette: [LevelTheme] = [
        LevelTheme(
            primary: Color(.woodlandPinePrimary),
            secondary: Color(.woodlandPineSecondary),
            icon: "leaf.fill"
        ),
        LevelTheme(
            primary: Color(.woodlandFernPrimary),
            secondary: Color(.woodlandFernSecondary),
            icon: "tree.fill"
        ),
        LevelTheme(
            primary: Color(.woodlandEucalyptusPrimary),
            secondary: Color(.woodlandEucalyptusSecondary),
            icon: "wind"
        ),
        LevelTheme(
            primary: Color(.woodlandMossPrimary),
            secondary: Color(.woodlandMossSecondary),
            icon: "camera.macro"
        ),
        LevelTheme(
            primary: Color(.woodlandCedarPrimary),
            secondary: Color(.woodlandCedarSecondary),
            icon: "mountain.2.fill"
        ),
        LevelTheme(
            primary: Color(.woodlandOlivePrimary),
            secondary: Color(.woodlandOliveSecondary),
            icon: "sun.max.fill"
        ),
    ]

    static let etapPalette: [LevelTheme] = [
        LevelTheme(
            primary: Color(.woodlandPinePrimary),
            secondary: Color(.woodlandPineSecondary),
            icon: "leaf.fill",
            alternateIconName: nil
        ),
        LevelTheme(
            primary: Color(.etapOceanPrimary),
            secondary: Color(.etapOceanSecondary),
            icon: "water.waves",
            alternateIconName: "AppIconOcean"
        ),
        LevelTheme(
            primary: Color(.etapPlumPrimary),
            secondary: Color(.etapPlumSecondary),
            icon: "sparkles",
            alternateIconName: "AppIconPlum"
        ),
        LevelTheme(
            primary: Color(.etapBerryPrimary),
            secondary: Color(.etapBerrySecondary),
            icon: "camera.macro",
            alternateIconName: "AppIconBerry"
        ),
        LevelTheme(
            primary: Color(.woodlandEucalyptusPrimary),
            secondary: Color(.woodlandEucalyptusSecondary),
            icon: "wind",
            alternateIconName: "AppIconEucalyptus"
        ),
        LevelTheme(
            primary: Color(.etapIndigoPrimary),
            secondary: Color(.etapIndigoSecondary),
            icon: "mountain.2.fill",
            alternateIconName: "AppIconIndigo"
        ),
        LevelTheme(
            primary: Color(.woodlandOlivePrimary),
            secondary: Color(.woodlandOliveSecondary),
            icon: "sun.max.fill",
            alternateIconName: "AppIconOlive"
        ),
        LevelTheme(
            primary: Color(.etapOrchidPrimary),
            secondary: Color(.etapOrchidSecondary),
            icon: "sparkle",
            alternateIconName: "AppIconOrchid"
        ),
        LevelTheme(
            primary: Color(.etapSlatePrimary),
            secondary: Color(.etapSlateSecondary),
            icon: "cloud.fill",
            alternateIconName: "AppIconSlate"
        ),
        LevelTheme(
            primary: Color(.etapWalnutPrimary),
            secondary: Color(.etapWalnutSecondary),
            icon: "tree.fill",
            alternateIconName: "AppIconWalnut"
        ),
    ]

    static let daily = LevelTheme(
        primary: Color(.woodlandDailyPrimary),
        secondary: Color(.woodlandDailySecondary),
        icon: "sun.horizon.fill"
    )

    static func forLevel(_ number: Int) -> LevelTheme {
        if number == GameLevel.dailyNumber {
            return .daily
        }
        let index = max(0, number - 1) % palette.count
        return palette[index]
    }

    static func forEtap(_ index: Int) -> LevelTheme {
        let count = etapPalette.count
        guard count > 0 else { return palette[0] }
        let normalized = ((index % count) + count) % count
        return etapPalette[normalized]
    }
}
