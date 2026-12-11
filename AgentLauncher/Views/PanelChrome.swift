import SwiftUI

/// The panel's surface: the desktop blurred behind a black wash, rounded, with a hairline edge.
struct PanelBackground: View {
    /// How black the wash is. Text stays readable by its shadow.
    var opacity: Double = 0.15

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            BehindWindowBlur()
                .opacity(0.75)
            Color.black.opacity(opacity)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

extension View {
    /// The shadow that keeps white text readable over whatever is behind the panel.
    func legible() -> some View {
        shadow(color: .black.opacity(0.75), radius: 1, y: 1)
    }
}

/// A button that lights up under the pointer and has no other chrome.
struct HoverButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration, isOn: isOn)
    }

    private struct HoverLabel: View {
        let configuration: Configuration
        let isOn: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.white.opacity(configuration.isPressed ? 0.2 : isOn ? 0.18 : hovering ? 0.12 : 0))
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// Fill conveys unread state; the halo pulses for the duration of a working turn.
struct StatusDot: View {
    let status: SessionStatus
    let isUnread: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let working = Color(red: 0.37, green: 0.88, blue: 0.54)
    static let waiting = Color(red: 1.0, green: 0.76, blue: 0.30)
    private static let unread = Color(red: 0.45, green: 0.75, blue: 1)

    private var color: Color {
        if isUnread { return Self.unread }
        switch status {
        case .working: return Self.working
        case .waiting: return Self.waiting
        case .idle: return .white.opacity(0.7)
        }
    }

    var body: some View {
        ZStack {
            if status == .working {
                if reduceMotion {
                    Circle().stroke(color, lineWidth: 1).scaleEffect(1.6)
                } else {
                    WorkingPulse(color: color)
                }
            }
            if status == .idle && !isUnread {
                Circle().strokeBorder(color, lineWidth: 1.5)
            } else {
                Circle().fill(color)
            }
        }
        .frame(width: 8, height: 8)
        .accessibilityHidden(true)
    }
}

private struct WorkingPulse: View {
    let color: Color
    @State private var expanded = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: 2)
            .scaleEffect(expanded ? 2.4 : 1)
            .opacity(expanded ? 0 : 0.7)
            .onAppear {
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                    expanded = true
                }
            }
    }
}

/// "OLDER THAN 2 HOURS", "NEW CODEX SESSION IN".
struct SectionLabel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 4) { content }
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.4)
            .textCase(.uppercase)
            .foregroundStyle(.white.opacity(0.8))
            .legible()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
    }
}
