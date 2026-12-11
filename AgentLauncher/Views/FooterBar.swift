import SwiftUI

/// Show all / Show less, and a + button for each agent.
struct FooterBar: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            HStack(spacing: 2) {
                Button(action: model.toggleExpanded) {
                    HStack(spacing: 4) {
                        // One label and one chevron that change, not two that swap: a swapped
                        // view fades out where it was while the footer moves down.
                        Text(model.isExpanded ? "Show less" : "Show all")
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(model.isExpanded ? 180 : 0))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .legible()
                    .padding(.horizontal, model.panelWidth < 200 ? 6 : 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                }
                .buttonStyle(HoverButtonStyle())

                ForEach(Agent.allCases) { agent in
                    Button { model.toggleMenu(for: agent) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .legible()
                            Image(agent.iconName)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 18, height: 18)
                        }
                        .frame(width: model.panelWidth < 200 ? 40 : 46, height: 32)
                    }
                    .buttonStyle(HoverButtonStyle(isOn: model.menuAgent == agent))
                    .accessibilityLabel("New \(agent.displayName) session")
                }
            }
            .padding(4)
        }
        .frame(height: Metrics.footerHeight, alignment: .top)
    }
}
