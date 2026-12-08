import AppWiring
import SwiftUI

/// A second feature. It adds a sidebar row and a screen without touching Notes or the app shell.
struct AboutModule: FeatureModule {
    func register(in app: AppRegistry) {
        app.register(OpenAbout.self) { _, tools in AboutView(router: tools.router) }
    }

    func contribute(to registrar: inout Registrar) {
        registrar.plug(\.menuItems) {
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
