import SwiftUI

struct AssistantComposerBar: View {
    @Binding var text: String
    let theme: LevelTheme
    let isGenerating: Bool
    let isInputFocused: FocusState<Bool>.Binding
    let onSend: () -> Void
    let onStop: () -> Void

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isGenerating
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("Başka kelime yaz...", text: $text)
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .focused(isInputFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .onSubmit(onSend)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ForestColor.surfaceElevated, in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(ForestColor.border, lineWidth: 1)
                }

            if isGenerating {
                Button("Durdur", systemImage: "stop.fill", action: onStop)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(ForestColor.error, in: .circle)
                    .buttonStyle(.plain)
            } else {
                Button("Gönder", systemImage: "arrow.up", action: onSend)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(
                        canSend ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(ForestColor.textMuted.opacity(0.35)),
                        in: .circle
                    )
                    .buttonStyle(.plain)
                    .disabled(!canSend)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(ForestColor.bgBottom)
        .overlay(alignment: .top) {
            Divider()
                .overlay(ForestColor.border.opacity(0.65))
        }
    }
}
