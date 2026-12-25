# AppWiring

Five Swift modules for iOS apps that share navigation and route intents between features.
The current branch requires Swift 6.2 or later and iOS 26. Apps using the previous
`AppWiring`, `AppWiringCore` or `AppWiringTesting` products can stay on the 1.1.0 tag.

| Product | Purpose |
| --- | --- |
| Intents | Send typed requests without importing their handlers. |
| Router | Register handlers and dispatch intents. |
| Toolkit | Resolve sockets, manage login scope and supply intent handlers. |
| Navigation | Present screens, collect results and dismiss them through a `Navigator`. |
| NavigationUIKit | Host SwiftUI screens in UIKit stacks, sheets, covers and tabs. |

Add `https://github.com/henrysipp/AppWiring.git` as a Swift package on branch `main`.
Link `Navigation` to the feature and `NavigationUIKit` to the app that owns the stack.

```swift
import Navigation
import NavigationUIKit
import SwiftUI

struct RootView: View {
    private static let home = StackID("home")
    @State private var engine = NavigationEngine(selectedStack: home)

    var body: some View {
        StackView(Self.home, engine: engine) {
            Button("Open details") {
                engine.present(.push) { Text("Details") }
            }
        }
    }
}
```

## Build and test

Use Xcode with an iPhone 17 simulator on Apple silicon. From a fresh clone run

```sh
xcodebuild test -scheme AppWiring-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

For Buck2, run `mise install` to install the pinned release, then run

```sh
buck2 build //:AppWiring
buck2 test //Modules/Wiring/NavigationUIKit:tests
```

Use `-c ios.device="iPhone 17e"` to select a different installed simulator.
The Buck build produces static libraries for the arm64 iOS simulator.
This repository receives one-way exports. Submit changes in the source monorepo.

## Buck module wiring

Load the macros from `//build_defs:defs.bzl`. The [Notes example](Examples/Notes/BUCK)
assembles the same feature with either on-disk storage or an in-memory preview.
Build both graphs and inspect the generated Swift with

```sh
buck2 build //Examples/Notes:production //Examples/Notes:preview
buck2 build --show-output //Examples/Notes:preview_source
```

| Macro | Responsibility |
| --- | --- |
| `hb_library` | Plain Swift under Sources. Libraries can import other libraries. |
| `hb_interface` | Declare protocols, intents, and `single` or `many` sockets under Interface. |
| `hb_service` | Provide a socket through a `plugin` backed by state or I/O. |
| `hb_feature` | Declare the sockets a feature reads and register each `intent_handler`. |
| `hb_fake` | Supply stand-ins under Fake for previews and tests. |
| `hb_app` | Resolve the graph and generate the Composition module with its Assembly. |

The [Notes feature](Examples/Notes/notes/BUCK) lists `NOTE_STORE_SOCKET` in
`sockets`. Buck generates a module-local `Sockets` enum. Every read of
`Sockets.noteStore` calls the selected plugin’s `static func plug()`.
The [memory store](Examples/Notes/storage/Fake/MemoryNoteStore.swift) returns a
shared instance. [PruneBlankNotes](Examples/Notes/notes/Sources/PruneBlankNotes.swift)
returns a new job each time. If a protocol defines `callAsFunction`, use the
socket directly as a function.

A module using static `plug()` can read a socket it also fills. Fetch the
socket from a method or event handler after construction. For a `many` socket
the returned list includes the module’s own contributions. Fetching the socket
recursively inside its own factory triggers a runtime diagnostic. Buck still
rejects construction cycles between sockets and legacy constructor injection
of a provider’s own socket.

Construct `Assembly(navigator: navigator)` once at startup. The router creates
a handler on the main actor for each send. Handlers receive `init(toolbox:)`.
Use `before_login = True` and `LoggedOutToolbox` for handlers like Notes
that only need a logger, dispatcher and navigator. Signed-in handlers take
`Toolbox`, which also carries the current session.

Import `SESSION_SOCKET` from `defs.bzl` and list it in a module’s `sockets`
to fetch `Sockets.session()`. A provider can return
`Sockets.session().shared { Store() }` for one instance per concrete type
per login. Capture the session when starting work. Its `token()` throws
`SessionEnded` after sign-out, including when refresh finishes late.
`assembly.signIn(session)` returns access to session-dependent sockets.
`assembly.signOut()` ends the login. Buck rejects pre-login dependencies
on a session, even through another provider.

For modules with a conventional `Tests/` folder, use
`@Test(.sockets(FakeSockets(noteStore: store)))` to override declared sockets
for one test. For multiple assemblies, use `await assembly.run { … }` to
select one for the task and its children. Detached tasks use the installed
assembly.

Put new module packages under `Modules/` and assembly targets under `Apps/` or
`Examples/`. The local Swift compiler rule targets the iOS simulator. The Xcode
test rule runs the package scheme. The Notes compositions are Buck targets only.
