import AppWiring
import SwiftUI

/// The app only composes modules: it lists them, assembles them once, and hosts what they provide.
@main
struct NotesApp: App {
    @State private var registry = AppRegistry(modules: [NotesModule(), AboutModule()])

    var body: some Scene {
        WindowGroup {
            ContentView(registry: registry)
        }
        // Screens opened with `.window` (OpenNote) appear here.
        RoutedWindowGroup(registry: registry.routes)
    }
}

/// A sidebar of every feature's `menuItems`, and the selected one's screen in its own stack.
struct ContentView: View {
    let registry: AppRegistry
    @State private var selection: String? = "notes"
    @State private var routers: [String: Router] = [:]

    private var items: [MenuItem] {
        registry.plugboard.plugs(\.menuItems).current.sorted { $0.order < $1.order }
    }

    var body: some View {
        NavigationSplitView {
            List(items, selection: $selection) { item in
                Label(item.title, systemImage: item.systemImage)
            }
        } detail: {
            if let item = items.first(where: { $0.id == selection }) {
                let router = router(for: item.id)
                RoutedStack(router: router) {
                    registry.routes.view(for: item.intent, router: router)
                }
                .id(item.id)
            }
        }
        .environment(\.routeRegistry, registry.routes)
    }

    /// Each sidebar entry keeps its own navigation stack.
    private func router(for id: String) -> Router {
        if let router = routers[id] { return router }
        let router = Router()
        Task { routers[id] = router }
        return router
    }
}
