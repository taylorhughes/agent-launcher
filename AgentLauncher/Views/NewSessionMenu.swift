import SwiftUI

/// The dropdown under a + button: recent project folders to start a session in.
struct NewSessionMenu: View {
    @ObservedObject var model: LauncherModel
    let agent: Agent

    var body: some View {
        VStack(spacing: 0) {
            SectionLabel {
                Text("New")
                Text(agent.displayName).foregroundStyle(agent.tint)
                Text("session in")
            }
            .frame(height: 30, alignment: .bottom)
            .padding(.bottom, 4)

            ForEach(model.recentFolders) { folder in
                Button { model.startSession(agent: agent, in: folder) } label: {
                    item(icon: "folder") {
                        Text(folder.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text(folder.displayPath)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.82))
                            .truncationMode(.head)
                    }
                }
                .buttonStyle(HoverButtonStyle())
            }

            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            Button { model.startSession(agent: agent, in: nil) } label: {
                item(icon: "square.dashed") {
                    Text("No project")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(HoverButtonStyle())
        }
        .padding(4)
        .frame(width: model.panelWidth)
        .background(PanelBackground(opacity: 0.30))
    }

    private func item<Label: View>(icon: String, @ViewBuilder label: () -> Label) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2, content: label)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .legible()
        .padding(.horizontal, 12)
        .frame(height: Metrics.rowHeight)
    }
}
