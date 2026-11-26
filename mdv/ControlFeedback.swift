import SwiftUI

/// Draw pointer feedback over the control so it also reads on a selected row.
struct ControlHover: ViewModifier {
    let isPressed: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    init(isPressed: Bool = false) {
        self.isPressed = isPressed
    }

    func body(content: Content) -> some View {
        let visible = isEnabled && (isHovered || isPressed)
        let ink: Color = colorScheme == .dark ? .white : .black
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return content
            .overlay {
                shape.fill(ink.opacity(isPressed ? 0.13 : 0.07))
                    .overlay(shape.strokeBorder(ink.opacity(0.16), lineWidth: 1))
                    .opacity(visible ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: visible)
    }
}

struct MDVButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .modifier(ControlHover(isPressed: configuration.isPressed))
            .opacity(isEnabled ? 1 : 0.42)
    }
}

/// Keep the foreground paired with its intended fill when a native sidebar
/// list loses focus and macOS dims its own selection.
struct SidebarFileHighlight: ViewModifier {
    let selected: Bool
    let accent: Color

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(ControlHover())
            .listRowInsets(EdgeInsets())
            .listRowBackground(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(selected ? accent : .clear)
                    .padding(.horizontal, 10)
            )
    }
}
