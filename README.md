# AppWiring

A small SwiftUI library for apps built from independent feature modules. It covers two things:

- **Routing.** Features open each other's screens with *intents*: plain values like `OpenNote(id:)`. They never import each other. Each intent is shown as a push, a sheet, a new window, or a top-level screen.
- **Wiring.** Features plug into typed *sockets*: dependencies (one plug, like a repository) or contributions (many plugs, like sidebar rows). Everything is assembled and checked once, at launch. Each screen is handed a `Toolbox` holding its router and the app's sockets, so there are no globals and no property-wrapper injection.

Requires Swift 6.2, macOS 26 or iOS 26, and has no dependencies.

## Install

```swift
.package(url: "https://github.com/henrysipp/AppWiring", branch: "main")
```

## The pieces

**1. Declare intents and sockets** in a module every feature can import.

```swift
struct OpenNote: RouteIntent { let id: UUID }

extension SocketCatalog {
    var noteStore: Socket<any NoteStore> { Socket("notes.store", owner: "NotesModule", .exactlyOne) }
    var menuItems: Socket<MenuItem> { Socket("app.menuItems", owner: "App", .many) }
}

extension Toolbox {
    var noteStore: any NoteStore { self[\.noteStore] }
}
```

**2. Each feature is one `FeatureModule`.** It registers the screens it owns and plugs into sockets.

```swift
struct NotesModule: FeatureModule {
    func register(in app: AppRegistry) {
        app.register(OpenNotes.self) { _, tools in NotesView(tools: tools) }
        app.register(OpenNote.self, resolver: OpenNoteResolver())  // decide first: fetch, flag, redirect
    }

    func contribute(to registrar: inout Registrar) {
        registrar.plug(\.noteStore) { InMemoryNoteStore() }
        registrar.plug(\.menuItems) { MenuItem(title: "Notes", intent: OpenNotes()) }
    }
}
```

**3. Screens get their dependencies from the `Toolbox`,** and navigate through its router.

```swift
init(tools: Toolbox) {
    store = tools.noteStore
    router = tools.router
}

func didSelect(_ note: Note) { router.open(OpenNote(id: note.id)) }   // or style: .sheet / .window / .root
```

**4. The app only composes.**

```swift
let registry = AppRegistry(modules: [NotesModule(), AboutModule()])  // assembles and validates sockets

RoutedStack(router: router) { registry.routes.view(for: item.intent, router: router) }
    .environment(\.routeRegistry, registry.routes)
RoutedWindowGroup(registry: registry.routes)                           // windows opened with .window
```

Assembly stops the app at launch, in Debug and Release, when wiring is wrong:

- an `.exactlyOne` socket, or one a module `require`s, with no plug, or with only gated (`when:`) plugs that can all be off;
- two plugs competing at the same priority on a single-plug socket (ties between gated plugs alone are allowed, and asserted on read if both turn on);
- a broken rule such as `.unique(by:)` (checked on the ungated plugs at launch; reads that include a gated plug check again in Debug).

Assembly only knows sockets something plugs into or requires, so a module states the dependencies it reads but doesn't provide:

```swift
func contribute(to registrar: inout Registrar) {
    registrar.require(\.noteStore)   // fails at launch if no module plugs it
}
```

`plugboard.report` lists what was wired and who requires it.

## Testing

```swift
let viewModel = NotesView.ViewModel(
    tools: .test(router: RecordingRouter(), .override(\.noteStore) { MockNoteStore() })
)
```

A test toolbox holds only the overrides you give it. Reading any other socket stops the test, single-plug or many, so a test can never fall through to a live implementation or quietly read an empty list; override a socket `with: []` to make it empty on purpose. `RecordingRouter` records every `open` call. `AppRegistry.assemble(modules:)` throws wiring errors instead of stopping, for whole-app wiring tests.

## Example

[`Examples/Notes`](Examples/Notes) is a runnable app with two features (Notes and About), a resolver, window opening, a sidebar built from contributions, and tests.

```sh
cd Examples/Notes && swift run
```

## Layout

| Folder | What's in it |
|---|---|
| `Intents/` | `RouteIntent`, `WindowRouteIntent`, `PersistentRouteIntent`, `AnyRouteIntent` |
| `Router/` | `Routing`, `Router`, `RecordingRouter` |
| `UI/` | `RouteRegistry`, `RoutedStack`, `RoutedWindowGroup`, `RouteLink` |
| `Sockets/` | `Socket`, `SocketCatalog`, `Registrar`, `Plugboard`, `Assembly`, overrides |
| `Registry/` | `AppRegistry`, `FeatureModule`, `Toolbox` |
| `Resolution/` | `RouteResolver`, `Resolution` |
