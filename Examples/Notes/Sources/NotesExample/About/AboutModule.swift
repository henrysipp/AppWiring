import AppWiring
import SwiftUI

/// A second feature. It adds a sidebar row and a screen without touching Notes or the app shell.
struct AboutModule: Feature {
    func wire(_ app: Wiring<Self>) {
        app.screen(OpenAbout.self) { _, _, router in AboutView(router: router) }
        app.contribute(\.menuItems) { _ in
            MenuItem(id: "about", title: "About", systemImage: "info.circle", order: 20, intent: OpenAbout())
        }
    }
}

struct AboutView: View {
    let router: any Routing

    var body: some View {
        VStack(spacing: 12) {
            Text("Built with AppWiring").font(.title2)
            if router.canDismiss {
                Button("Done") { router.dismiss() }
            }
        }
        .padding(40)
    }
}
