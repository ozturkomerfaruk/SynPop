import SwiftUI

struct ResetMenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? ForestColor.errorSurface
                    : Color.clear
            )
            .contentShape(.rect)
    }
}
