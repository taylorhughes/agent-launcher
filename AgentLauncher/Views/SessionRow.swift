import SwiftUI

/// One session: status, title, where it runs and in which agent, and how long ago it was active.
struct SessionRow: View {
    let session: AgentSession
    let now: Date
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                StatusDot(status: session.status, isUnread: session.isUnread)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title)
                        .font(.system(size: 13, weight: session.isUnread ? .bold : .semibold))
                        .lineLimit(1)
                    HStack(spacing: 0) {
                        Text("\(session.folderName ?? "No repo") · ")
                            .foregroundStyle(.white.opacity(0.82))
                        Text(session.agent.displayName)
                            .fontWeight(.semibold)
                            .foregroundStyle(session.agent.tint)
                            .layoutPriority(1)
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(session.ago(from: now))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(agoColor)
            }
            .legible()
            .padding(.horizontal, 12)
            .frame(height: Metrics.rowHeight)
        }
        .buttonStyle(HoverButtonStyle())
        .overlay { PanelDragSurface(click: action).accessibilityHidden(true) }
        .help(session.isUnread ? "Unread · \(statusWord)" : statusWord)
        .accessibilityLabel("\(session.title), \(session.agent.displayName), \(statusWord)\(session.isUnread ? ", unread" : "")")
    }

    private var agoColor: Color {
        switch session.status {
        case .working: StatusDot.working
        case .waiting: StatusDot.waiting
        case .idle: .white.opacity(0.82)
        }
    }

    private var statusWord: String {
        switch session.status {
        case .working: "working"
        case .waiting: "waiting for you"
        case .idle: "idle"
        }
    }
}

struct EmptySessionsRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                .frame(width: 8, height: 8)
            Text("No sessions")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 0)
        }
        .legible()
        .padding(.horizontal, 12)
        .frame(height: Metrics.rowHeight)
    }
}
