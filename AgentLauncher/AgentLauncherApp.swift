import SwiftUI

@main
struct AgentLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The app has no ordinary windows: the panel is made in AppDelegate.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LauncherModel()
    private var backend: LauncherBackend?
    private var panel: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let backend: LauncherBackend
        #if DEBUG
        backend = ProcessInfo.processInfo.environment["AL_SAMPLE"] != nil ? SampleBackend() : LocalBackend()
        #else
        backend = LocalBackend()
        #endif
        self.backend = backend
        model.backend = backend
        backend.start(updating: model)

        panel = PanelController(model: model)
        panel?.show()

        #if DEBUG
        // Open in a given state, for screenshots: AL_STATE=expanded, menu-claude or menu-codex,
        // joined by commas; expand-soon and menu-soon act after three seconds, to watch the animation.
        // AL_AUTOCOLLAPSE is the auto-collapse delay in seconds.
        let states = (ProcessInfo.processInfo.environment["AL_STATE"] ?? "").split(separator: ",")
        if states.contains("expanded") { model.toggleExpanded() }
        if states.contains("expand-soon") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.model.toggleExpanded() }
        }
        if states.contains("menu-soon") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.model.toggleMenu(for: .codex) }
        }
        if let delay = ProcessInfo.processInfo.environment["AL_AUTOCOLLAPSE"].flatMap(Double.init) {
            model.autoCollapseDelay = delay
        }
        if states.contains("menu-claude") { model.toggleMenu(for: .claudeCode) }
        if states.contains("menu-codex") { model.toggleMenu(for: .codex) }
        #endif
    }
}
