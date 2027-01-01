import SwiftUI

/// Rendering runs on a Mac, where the standard text styles are smaller than on an
/// iPhone. These stand-ins shadow SwiftUI's own names inside the render program
/// only, and give phone views the iPhone sizes at the default text setting.
/// Sliders, toggles and menus still draw as Mac controls.
enum PhoneText {
    nonisolated(unsafe) static var on = false
    static func style(_ style: Font.TextStyle, _ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        on ? .system(size: size, weight: weight) : .system(style)
    }
}

extension Font {
    static var title: Font { PhoneText.style(.title, 28) }
    static var title2: Font { PhoneText.style(.title2, 22) }
    static var title3: Font { PhoneText.style(.title3, 20) }
    static var headline: Font { PhoneText.style(.headline, 17, .semibold) }
    static var body: Font { PhoneText.style(.body, 17) }
    static var callout: Font { PhoneText.style(.callout, 16) }
    static var subheadline: Font { PhoneText.style(.subheadline, 15) }
    static var footnote: Font { PhoneText.style(.footnote, 13) }
    static var caption: Font { PhoneText.style(.caption, 12) }
}

/// Close to the iPhone's bordered button: 12 by 7 points of padding around the label.
/// The exact size on a given iOS version is not checked here.
struct PhoneBordered: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var enabled
    /// A generic style reaches SwiftUI's own modifier and not the overload below.
    private func native<S: PrimitiveButtonStyle>(_ button: some View, _ style: S) -> some View { button.buttonStyle(style) }
    func makeBody(configuration: Configuration) -> some View {
        if PhoneText.on {
            configuration.label.lineLimit(1)
                .foregroundStyle(enabled ? Color.ember : .secondary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.ember.opacity(enabled ? 0.15 : 0.06), in: Capsule())
        } else {
            native(Button(configuration), BorderedButtonStyle())
        }
    }
}
/// The iPhone's default button: tinted text with no box. The Mac one can't be drawn off screen.
struct PhonePlain: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(enabled ? Color.ember : .secondary)
    }
}
/// The Mac share button can't be drawn off screen. Only phone views use one.
struct ShareLink<Label: View>: View {
    let item: URL
    @ViewBuilder let label: () -> Label
    var body: some View { Button(action: {}, label: label) }
}
extension View {
    /// Phone text and the iPhone's plain default button, which has no box around it.
    @ViewBuilder func phoneDefaults(_ phone: Bool) -> some View {
        if phone { environment(\.font, .system(size: 17)).buttonStyle(PhonePlain()) } else { self }
    }
    /// Chosen over SwiftUI's generic version for `.buttonStyle(.bordered)`.
    func buttonStyle(_ style: BorderedButtonStyle) -> some View { buttonStyle(PhoneBordered()) }
}
