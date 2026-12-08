import SwiftUI

/// Mak8r-ilme: neutraalit ja fontit tulevat Mak8rBrand-tokeneista, korostus on Mak8r Mailin terrakotta.
enum Theme {
    static let accent = Mak8rBrand.accent(.mail)
    static let background = Mak8rBrand.bg
    static let sidebar = Mak8rBrand.alt
    static let line = Mak8rBrand.line
    static let text = Mak8rBrand.ink
    static let muted = Mak8rBrand.muted
    static let faint = Mak8rBrand.faint
    static let danger = Mak8rBrand.danger
    /// Hover and the keyboard cursor row: a wash of ink, so it reads on both the list and the sidebar.
    static let hover = Mak8rBrand.ink.opacity(0.05)
    static let selected = Mak8rBrand.ink.opacity(0.08)
    /// Checked rows in multi-select.
    static let checked = Mak8rBrand.accentTint(.mail)

    #if os(macOS)
    static let body = Mak8rBrand.sans(13)
    static let meta = Mak8rBrand.sans(12)
    static let emphasis = Mak8rBrand.sans(13, weight: .medium)
    static let title = Mak8rBrand.sans(14, weight: .semibold)
    static let caption = Mak8rBrand.sans(11)
    static let mono = Mak8rBrand.mono(12)
    #else
    static let body = Mak8rBrand.sans(16)
    static let meta = Mak8rBrand.sans(14)
    static let emphasis = Mak8rBrand.sans(16, weight: .medium)
    static let title = Mak8rBrand.sans(17, weight: .semibold)
    static let caption = Mak8rBrand.sans(13, weight: .medium)
    static let mono = Mak8rBrand.mono(14)
    #endif
    static let radius: CGFloat = Mak8rBrand.Radius.sm

    /// The brand spring, or nil (no motion) when Reduce Motion is on: a keyboard toggle then just switches.
    static func spring(_ reduceMotion: Bool, _ animation: Animation = Mak8rBrand.Motion.spring) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// Slide from an edge, or a plain cross-fade under Reduce Motion.
    static func slide(_ edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }
}

extension View {
    /// `shadow.pop` from the tokens (0 18px 50px rgba(40,30,20,.18)), for floating cards only.
    func popShadow() -> some View {
        shadow(color: Color(red: 40 / 255, green: 30 / 255, blue: 20 / 255).opacity(0.18), radius: 25, y: 18)
    }
}

/// Borderless row or icon control: hover wash, and a stronger wash the moment it is pressed,
/// so the press is felt on mouse-down rather than on release.
struct QuietButtonStyle: ButtonStyle {
    var selected = false
    var radius: CGFloat = Theme.radius

    func makeBody(configuration: Configuration) -> some View {
        QuietButtonBody(configuration: configuration, selected: selected, radius: radius)
    }
}

private struct QuietButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    let radius: CGFloat
    @State private var hovering = false

    var body: some View {
        configuration.label
            .background(fill, in: RoundedRectangle(cornerRadius: radius))
            .onHover { hovering = $0 }
    }

    private var fill: Color {
        if configuration.isPressed { return Mak8rBrand.ink.opacity(0.12) }
        if selected { return Theme.selected }
        return hovering ? Theme.hover : .clear
    }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
}

/// Text and chip buttons: dim the instant they are pressed, unlike `.plain`, which gives nothing.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

/// Thin 1 px rule in the theme's line colour.
struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Mak8r primary button: ink background, onInk text. The accent is never a button fill.
struct InkButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Mak8rBrand.sans(large ? 15 : 13, weight: .medium))
            .foregroundStyle(Mak8rBrand.onInk)
            .padding(.horizontal, large ? 18 : 12)
            .padding(.vertical, large ? 9 : 5)
            .background(Mak8rBrand.ink, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md))
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md))
    }
}

extension ButtonStyle where Self == InkButtonStyle {
    static var ink: InkButtonStyle { InkButtonStyle() }
    static var inkLarge: InkButtonStyle { InkButtonStyle(large: true) }
}

/// "Mak8r Mail · Mak8r" lockup and the `Mak8r-tuote` link, for Settings and the sign-in screen.
struct Mak8rLockup: View {
    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("Mak8r Mail")
                    .font(Mak8rBrand.sans(17, weight: .semibold))
                    .foregroundStyle(Mak8rBrand.ink)
                Text("Mak\(Text("8").foregroundStyle(Theme.accent))r")
                    .foregroundStyle(Mak8rBrand.muted)
            }
            .font(Mak8rBrand.sans(12, weight: .medium))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mak8r Mail, Mak8r")
            Link("Mak8r-tuote", destination: URL(string: "https://mak8r.fi")!)
                .font(Mak8rBrand.mono(11, weight: .medium))
                .tint(Theme.accent)
        }
        .frame(maxWidth: .infinity)
    }
}
