import SwiftUI

/// The whole window: the panel pinned to its top left, and the new-session menu,
/// which drops below the collapsed panel and rises above the footer of the expanded one.
struct LauncherView: View {
    @ObservedObject var model: LauncherModel

    /// AL_SLOW in the environment slows the animations ten times, to look at their frames.
    private static let slow: Double = ProcessInfo.processInfo.environment["AL_SLOW"] == nil ? 1 : 10
    private static let spring = Animation.spring(response: 0.36 * slow, dampingFraction: 0.8)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            panel
                .frame(width: model.panelWidth)
                .frame(idealHeight: model.panelHeight, maxHeight: model.panelHeight)
                .overlay(alignment: .bottomLeading) {
                    if model.isExpanded, let agent = model.menuAgent {
                        NewSessionMenu(model: model, agent: agent)
                            .padding(.bottom, Metrics.footerHeight + 4)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .trailing) {
                    PanelResizeHandle(model: model)
                        .frame(width: 10)
                        .offset(x: 5)
                }
            if !model.isExpanded, let agent = model.menuAgent {
                NewSessionMenu(model: model, agent: agent)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .animation(Self.spring, value: model.isExpanded)
        .animation(Self.spring, value: model.collapsedPanelHeight)
        .animation(.easeOut(duration: 0.15 * Self.slow), value: model.menuAgent)
        .padding(Metrics.inset)
        // Pinned to the window's top left and never animated: only the panel inside moves.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func sessionRows(_ sessions: [AgentSession]) -> some View {
        if sessions.isEmpty {
            EmptySessionsRow()
                .overlay { PanelDragSurface().accessibilityHidden(true) }
        } else {
            ForEach(sessions) { session in
                SessionRow(session: session, now: model.now) { model.open(session) }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: sessions.map(\.id))
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if model.isExpanded {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        sessionRows(model.displayedSessions)
                    }
                    .padding(.horizontal, 4)
                }
            } else {
                let sessions = model.displayedSessions
                ViewThatFits(in: .vertical) {
                    VStack(spacing: 0) { sessionRows(sessions) }
                    ScrollView {
                        LazyVStack(spacing: 0) { sessionRows(sessions) }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, Metrics.listTopPadding)
            }
            FooterBar(model: model)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(PanelBackground())
        .contextMenu {
            Button("Quit Agent Launcher") { NSApp.terminate(nil) }
        }
    }
}

#Preview {
    let model = LauncherModel()
    SampleBackend().start(updating: model)
    return LauncherView(model: model)
        .frame(width: 304, height: 600)
        .background(Color(red: 0.56, green: 0.65, blue: 0.77))
}
