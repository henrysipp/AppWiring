# AppWiring

A small library for SwiftUI apps built from independent features. It covers two things:

- **Wiring.** Features provide and read typed *sockets*: dependencies (one provider wins, like a repository) and contributions (every feature adds some, like sidebar rows). Each feature declares what it reads, and can read nothing else: the compiler checks it. Everything is assembled and checked once, at launch.
- **Routing.** Features open each other's screens with *intents*: plain values like `OpenNote(id:)`. They never import each other. Each intent shows as a push, a sheet, a full-screen cover, a new window, or a top-level screen.

Requires Swift 6.2 and macOS 26 or iOS 26. No dependencies.

```swift
.package(url: "https://github.com/henrysipp/AppWiring", from: "1.0.0")
```

| Product | What's in it |
|---|---|
| `AppWiringCore` | sockets, features, the plugboard, injection, intents. No SwiftUI, so a shared contracts module can depend on it alone. |
| `AppWiring` | screens, routers, `RoutedStack`, `RoutedWindowGroup`. Re-exports the core. |
| `AppWiringTesting` | the `.tools(…)` Swift Testing trait. |

## 1. Declare sockets and intents

In a module every feature imports. A socket's type says what kind it is; its key path is its name.

```swift
public struct OpenNote: RouteIntent { public let id: UUID }

public extension SocketCatalog {
    var database: Dependency<any Database> { Dependency() }                // exactly one provider wins
    var analytics: OptionalDependency<any Analytics> { OptionalDependency() } // at most one, maybe none
    var menuItems: Contribution<MenuItem> {                                // every feature's, in order
        Contribution(rules: [.unique(by: \.id, "menu item id")])
    }
}
```

## 2. Write each feature

```swift
public struct NotesModule: Feature {
    public init() {}

    // What it reads. Its screens, providers, decorators and view models can read these and nothing else.
    let database = Need(\.database)            // required: the app stops at launch if nothing provides it
    let analytics = Maybe(\.analytics)         // reads as Optional
    let noteActions = Gather(\.noteActions)    // reads as live Contributions: `.current`
    // Its own value, built once from what it reads.
    let store = Owned { (tools: Toolbox<Self>) in NoteStore(database: tools.database) }

    public func wire(_ app: Wiring<Self>) {
        app.screen(OpenNotes.self) { _, tools, router in NotesView(tools: tools, router: router) }
        app.screen(OpenNote.self) { intent, tools, router async in      // decide first: fetch, flag, redirect
            guard let note = await tools.store.note(id: intent.id) else { return .unavailable("Deleted.") }
            return .show(NoteView(note: note))
        }
        app.provide(\.noteSearch) { tools in NoteSearch(store: tools.store) }
        app.contribute(\.menuItems) { _ in MenuItem(title: "Notes", intent: OpenNotes()) }
        app.contribute(\.menuItems, when: flags.archive) { _ in MenuItem(title: "Archive", intent: OpenArchive()) }
    }
}
```

- `provide` takes dependencies and `contribute` contributions: the wrong one doesn't compile.
- `scope: .unique` builds a dependency again on every read (the default, `.shared`, builds it once).
- `priority:` orders providers: the first enabled one wins, so `.early` replaces the default.
- `when:` gates anything, re-checked on every read. Read observable state in it and views update.

**Decorators** wrap what another feature provides:

```swift
app.decorate(\.database, when: flags.logSQL) { database, tools in LoggingDatabase(database, log: tools.logger) }
app.decorate(\.menuItems) { item, _ in item.badged() }
```

They stack by priority (lowest innermost), wrap the winning provider once (each contribution, for a contribution socket), and test overrides skip them.

## 3. Read in view models

Either through `init`:

```swift
init(tools: Toolbox<NotesModule>, router: any Routing) {
    store = tools.store              // tools.somethingElse doesn't compile
    analytics = tools.analytics
    self.router = router
}
```

Or with property wrappers, FactoryKit-style, so constructors don't change. Declare them once per feature module, rooted at the feature:

```swift
typealias Injected<V> = AppWiringCore.Injected<NotesModule, V>   // also LazyInjected, InjectedIfPresent, InjectedAll

@Observable final class NoteDetailViewModel {
    @ObservationIgnored @Injected(\.store) private var store      // only NotesModule's reads compile
    init(id: UUID) { … }
}
```

They read from the app's plugboard (`board.install()` at launch), or a toolbox a test scoped.

## 4. Compose the app

```swift
let board = Plugboard(features: [NotesModule(), AboutModule()])   // assembles; stops on any wiring mistake
board.install()                                                   // for the property wrappers

RoutedStack(router: router) { board.view(for: intent, router: router) }
    .environment(\.plugboard, board)
RoutedWindowGroup(board: board)                                   // windows opened with .window
```

Assembly stops the app at launch, in Debug and Release, listing every issue: a needed dependency nothing provides (or only gated providers do), two providers tied at a priority, a broken rule, a decorator with nothing to decorate, two screens for one intent. `board.report` lists what was wired.

## Testing

```swift
let tools = Toolbox<NotesModule>.test(
    .override(\.database) { FakeDatabase() },       // named by the feature's properties
    .override(\.analytics, with: nil),
    .override(\.noteActions, with: []),
)
let viewModel = NotesView.ViewModel(tools: tools, router: RecordingRouter())

// property wrappers: build inside a scope, or use the trait
let detail = withTools(tools) { NoteDetailViewModel(id: id) }
@Test(.tools(Toolbox<NotesModule>.test(.override(\.database) { FakeDatabase() }))) func loads() { … }

@Test func wiring() throws { try Plugboard.verify(AppModules.all) }   // the launch checks
```

A test toolbox reads only its overrides: anything else stops the test, so it can't reach a live implementation. `Owned` values that aren't overridden build from the overrides. `install()` does nothing in a test process, so a wrapper read outside a test's scope stops too.

## Example

[`Examples/Notes`](Examples/Notes): two features, a deciding screen, a window, a sidebar of contributions, and tests.

```sh
cd Examples/Notes && swift run
```
