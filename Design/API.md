# AppWiring 1.0 — API design (draft)

Status: implemented in 1.0 with the recommended answers to the open questions below. One
change from this draft: `Owned` values a test toolbox doesn't override build from its overrides
(they're the feature's own code), instead of stopping. No compatibility with 0.x.

## Goals

1. **A feature reads only what it declares, checked by the compiler.** Declaring a read is also
   what requires it at launch: one line, no separate `require`.
2. **Drop-in for FactoryKit.** A view model's `@Injected(\.noteStore) private var store` line and
   its constructor stay as they are. Explicit `init(tools:)` injection is there too, for code
   that wants no ambient state.
3. **The socket kind is in its type.** Reading or providing the wrong kind doesn't compile.
4. **Wrap anything.** Any feature can decorate any dependency or contribution.
5. **One protocol, one method per feature.** Screens are wiring like anything else.
6. **Wiring mistakes stop the app at launch**, and the same checks run as a test.

## A whole feature

```swift
public struct NotesModule: Feature {
    public init() {}

    // What it reads. Only these are readable, from its screens, plugs, decorators and view models.
    let database = Need(\.database)            // a Dependency: required at launch
    let analytics = Maybe(\.analytics)         // an OptionalDependency: may be nil
    let noteActions = Gather(\.noteActions)    // a Contribution: every feature's, live

    // Its own value, built once per plugboard from what it reads.
    let store = Owned { (tools: Toolbox<Self>) in LiveNoteStore(database: tools.database) as any NoteStore }

    public func wire(_ app: Wiring<Self>) {
        app.screen(OpenNotes.self) { _, tools, router in
            NotesView(tools: tools, router: router)
        }
        app.screen(OpenNote.self) { intent, tools, router async in
            guard let note = await tools.store.note(id: intent.id) else {
                return .unavailable("This note was deleted.")
            }
            return .show(NoteView(note: note))
        }
        app.provide(\.noteSearch) { tools in NoteSearch(store: tools.store) }
        app.contribute(\.menuItems) { _ in MenuItem(id: "notes", title: "Notes") }
        app.contribute(\.menuItems, when: Flags.shared.archive) { _ in MenuItem(id: "archive", title: "Archive") }
    }
}

// Once per feature module, so view models write `@Injected(\.store)`.
typealias Injected<V> = AppWiringCore.Injected<NotesModule, V>
```

## Sockets

Declared in a shared module (Contracts) as computed properties on `SocketCatalog`:

```swift
public extension SocketCatalog {
    var database: Dependency<any Database> { Dependency() }
    var analytics: OptionalDependency<any Analytics> { OptionalDependency() }
    var menuItems: Contribution<MenuItem> { Contribution(rules: [.unique(by: \.id, "menu item id")]) }
}
```

| Kind | Providers | Read with | Reads as |
|---|---|---|---|
| `Dependency<V>` | exactly one wins | `Need(\.x)` | `V` |
| `OptionalDependency<V>` | zero or one wins | `Maybe(\.x)` | `V?` |
| `Contribution<V>` | all, in priority order | `Gather(\.x)` | `Contributions<V>` (live; read `.current`) |

- The key path is the socket's identity and its name in errors (`\SocketCatalog.database`).
  No string ids, no `owner`.
- Rules (`.unique(by:)`, `.custom`) are for contributions only.

## Features and reads

```swift
@MainActor public protocol Feature {
    static var id: FeatureID { get }          // defaults to the type name
    func wire(_ app: Wiring<Self>)
}
```

- A feature's **stored properties of type `Need`, `Maybe`, `Gather` and `Owned`** are its reads.
  Assembly finds them by reflection. They're internal: no public `Requirements` type, no
  `init()` to write, no typealias.
- List everything the feature reads, including sockets it provides itself.
- `Owned<F, V>` is the feature's own value (a store), built once per **plugboard** on first read.
  Not per feature instance: the same instance can be assembled twice, as tests do.
- A feature that reads nothing has no such properties.

## Wiring

All on `Wiring<F>`. Every closure gets a `Toolbox<F>`.

```swift
app.provide(\.dependency, scope: .shared, priority: .default, when: flag) { tools in … }
app.contribute(\.contribution, priority:, when:) { tools in … }
app.decorate(\.dependencyOrContribution, priority:, when:) { value, tools in … }
app.screen(OpenX.self) { intent, tools, router in SomeView(…) }
app.screen(OpenX.self) { intent, tools, router async in .show(…) / .redirect(to:) / .unavailable("…") }
```

- **The verb matches the kind:** `provide` takes a `Dependency` or `OptionalDependency`;
  `contribute` takes a `Contribution`. The wrong one doesn't compile.
- **`scope:`** (dependencies only):
  - `.shared` (the default) is built once per plugboard.
  - `.unique` is built on every read.
- **`priority:`** Lower goes first. For a dependency the first enabled provider wins, so
  `.early` replaces the default (demo, debug, preview implementations).
- **`when:`** is an autoclosure, re-checked on every read. Read observable state in it, and
  readers update when it changes.
- **`screen`** registers a screen for an intent: a view directly, or an `async` decision first
  (it shows a progress view meanwhile). A `WindowRouteIntent` can also open in its own window,
  with no separate overload.
- **Screens get the router as a separate argument.** The router belongs to one stack; the
  toolbox is app-wide.

### Decorators

```swift
public struct DiagnosticsModule: Feature {
    public init() {}
    let logger = Need(\.logger)

    public func wire(_ app: Wiring<Self>) {
        app.decorate(\.database, when: Flags.shared.logSQL) { database, tools in
            LoggingDatabase(wrapping: database, log: tools.logger)
        }
        app.decorate(\.menuItems) { item, _ in item.badged() }
    }
}
```

- **What it wraps:**
  - On a dependency it wraps whichever provider wins, built once together with it (`.unique`:
    on every read).
  - On a contribution it wraps each value.
- **Order:** several decorators stack in priority order, then by feature id. The lowest is the
  innermost wrapper.
- **Gates:** a gated decorator applies while its gate is open. Readers holding the old value
  keep it; reading again gets the new one.
- **Launch check:** decorating a socket nothing provides stops the app at launch.
- **Tests:** an overridden read gets no decorators. To test a decorator, build `over:` a real
  plugboard.

## Reading

Two ways, the same reads, the same compile-time check.

### 1. Injected into `init` (explicit, no ambient state)

```swift
init(tools: Toolbox<NotesModule>, router: any Routing) {
    store = tools.store              // Owned
    database = tools.database        // Need
    analytics = tools.analytics      // Maybe → V?
    actions = tools.noteActions      // Gather → Contributions<V>
    self.router = router
}
```

### 2. Property wrappers (FactoryKit-style, constructors unchanged)

```swift
@MainActor @Observable
final class NoteDetailViewModel {
    @ObservationIgnored @Injected(\.store) private var store                 // resolved in init
    @ObservationIgnored @LazyInjected(\.database) private var database       // on first access
    @ObservationIgnored @InjectedIfPresent(\.analytics) private var analytics
    @ObservationIgnored @InjectedAll(\.noteActions) private var actions

    init(id: UUID) { … }   // unchanged
}
```

- **Declaring the wrappers:** each feature module declares them once, rooted at itself:
  `typealias Injected<V> = AppWiringCore.Injected<NotesModule, V>`. `\.store` then means
  `NotesModule.store`, so undeclared reads don't compile. Types infer as they do with FactoryKit.
- **Where they read from:**
  1. The task-local toolbox a test or preview set up (`withTools`, or the test trait).
  2. Otherwise the app's plugboard (`board.install()`, once at launch).
  3. Otherwise they stop, saying which.
- **`@Observable` classes** need `@ObservationIgnored` on these, as they do with FactoryKit's.
- **This is ambient state, chosen on purpose for drop-in migration.** The app has exactly one
  plugboard, and routers are never ambient. `init(tools:)` remains the explicit option.

## The app

```swift
let board = Plugboard(features: AppModules.all)   // assembles; stops on any wiring mistake
board.install()                                   // for the property wrappers
let menu = board.read(\.menuItems).current        // only the app reads sockets directly
RoutedStack(router: router) { board.view(for: intent, router: router) }
    .environment(\.plugboard, board)
```

## Testing

```swift
// init injection
let tools = Toolbox<NotesModule>.test(
    .override(\.store) { MockNoteStore() },       // overrides are named by the feature's properties,
    .override(\.analytics, with: nil),            // Owned values included
    .override(\.noteActions, with: []),
)
let viewModel = NotesView.ViewModel(tools: tools, router: RecordingRouter())

// property wrappers: scope the toolbox around building the view model
await withTools(tools) {
    let viewModel = NoteDetailViewModel(id: id)
    await viewModel.load()
}

// or with a Swift Testing trait (AppWiringTesting)
@Test(.tools(Toolbox<NotesModule>.test(.override(\.store) { MockNoteStore() })))
func loads() async { … }

// whole-app wiring
@Test func wiring() throws { try Plugboard.verify(AppModules.all) }
```

- **Strict:** reading anything not overridden stops the test, whether it's a dependency or a
  contribution. Use `with: []` or `with: nil` for an empty one on purpose.
- **Parallel tests don't share** task-local toolboxes.
- **Test processes:** `install()` does nothing there (see open question 3), so a stray
  wrapper read outside a scope stops instead of reaching live implementations.

## What's checked when

From the sketch's compiler output:

| Mistake | When | Message |
|---|---|---|
| `@Injected(\.logger)` when the feature doesn't list it | compile | value of type 'NotesModule' has no member 'logger' |
| `tools.logger` when the feature doesn't list it | compile | value of type 'Toolbox<NotesModule>' has no dynamic member 'logger' using key path from root type 'NotesModule' |
| `Need(\.menuItems)` on a contribution | compile | cannot convert … 'Contribution<MenuItem>' to expected … 'Dependency<Value>' |
| `provide(\.menuItems)` | compile | no exact matches in call to instance method 'provide' |
| Needed but nothing provides it; only gated providers | launch / `verify` | `\SocketCatalog.database`: nothing provides it [NotesModule] |
| Two providers tied at a priority (one ungated); broken rule | launch / `verify` | |
| Decorating a socket nothing provides; two screens for one intent; duplicate feature id | launch / `verify` | |
| Dependency cycle; two gated providers both on | first read | |

## Migrating from FactoryKit

| FactoryKit | AppWiring |
|---|---|
| `extension Container { var x: Factory<T> { self { Live() }.singleton } }` | Contracts: `var x: Dependency<T> { Dependency() }`. Providing feature: `app.provide(\.x) { _ in Live() }` |
| `.singleton`, `.cached` | `scope: .shared` (the default) |
| default (unique) scope | `scope: .unique` |
| `.shared` (weak) scope | none. Proposed: drop (open question 5) |
| `@Injected(\.x) var x` | unchanged, once the feature lists `let x = Need(\.x)` and declares the typealias |
| `@LazyInjected`, `@WeakLazyInjected` | `@LazyInjected`; weak dropped |
| `@InjectedObject` (SwiftUI) | none: views get their view model; open question 6 |
| `Container.shared.x()` in code | `tools.x`, or `board.read(\.x)` in the app |
| `.onTest`, `.onPreview`, `.onDebug` contexts | `provide(…, priority: .early, when: isPreview) { … }` |
| `Container.shared.x.register { Mock() }` in tests | `Toolbox.test(.override(\.x) { Mock() })` + `withTools` |
| `ParameterFactory<P, T>` | `Dependency<(P) -> T>` |
| `Container.shared.manager.reset()` between tests | nothing: each test builds its own toolbox |

The order to migrate in:
1. Declare sockets.
2. Move each `Container` registration into a feature's `wire`.
3. Add the `Need`s and the typealiases.
4. Delete the `Container` extensions.

View models are untouched apart from imports.

## Migrating Annex from 0.x

| 0.x | 1.0 |
|---|---|
| `FeatureModule` + `register(in:)` + `contribute(to:)` | `Feature` + `wire(_:)` |
| `XRequirements` struct + typealias | the same `Need`/`Gather` lines, as properties on `XModule` |
| `registrar.plug` | `app.provide` / `app.contribute` |
| `SharedStore { db in ChatStore(database: db) }` | `let store = Owned { tools in ChatStore(database: tools.database) }` |
| `init(tools:)` with `tools.router` | `init(tools:router:)`, or the property wrappers |
| `Toolbox<XRequirements>.test(router:, .override(\.database) …)` | `Toolbox<XModule>.test(.override(\.database) …)` + `RecordingRouter()` |
| `RouteResolver` | `app.screen(_:) { … async in }` |
| `AppRegistry`, `RouteRegistry` | `Plugboard` |

## Package

| Product | Has | Imports SwiftUI |
|---|---|---|
| `AppWiringCore` | sockets, `Feature`, `Wiring` (minus screens), reads, `Toolbox`, the wrappers, `Plugboard`, intents | no: Contracts can depend on it alone |
| `AppWiring` | `screen`, `Resolution`, routers, `RoutedStack`, `RoutedWindowGroup` | yes |
| `AppWiringTesting` | the `.tools(…)` test trait | Testing |

## Gone

- **Old types:** `FeatureModule`, `Contributor`, `Registrar`, `PlugContext`, `Routes`, the
  `Requirements` protocol, `RouteResolver`, `AppRegistry`, `RouteRegistry` (internal now),
  `Cardinality`, `SocketID`, socket owners.
- **Requirements:** `require`, and the launch-time "misfit read" check (it's a compile error now).
- **Escape hatches:** `tools[\.x]`, `tools.optional`, `tools.plugs`, `router` on `Toolbox`.

## Open questions (with what I'd pick)

1. **Owned scope.** Per plugboard (proposed), or per feature instance? Per plugboard, so two
   assemblies (tests) never share a store.
2. **Decorators and tests.** Should overrides skip decorators (proposed)? Yes: a test of a view
   model wants the mock, not a logged mock.
3. **Ambient plugboard in test processes.** Should `install()` do nothing under tests, so stray
   reads stop? Yes. FactoryKit leaks the live container into tests; this shouldn't.
4. **`@Injected` timing.** Resolve in `init` (FactoryKit's behavior, proposed), with
   `@LazyInjected` for first access? Yes. Init-time resolution also means a view model built
   inside `withTools` keeps its mocks after the scope ends.
5. **FactoryKit's weak `.shared` scope.** Drop it? Yes, unless the app relies on it. Then
   `scope: .weak` is easy to add.
6. **`@InjectedObject` for SwiftUI views.** Skip it? Yes: views get a view model, and that
   reads with `@Injected`. A `DynamicProperty` version reading the environment's plugboard is
   possible later.
7. **Router redesign** (the 0.x review: stale `openWindow`/`showRoot` closures, `dismiss`
   naming, `RecordingRouter`'s detail). Leave it out of 1.0's wiring work? Yes, do it as a
   follow-up. The sketch shows `pop()`/`dismissSheet()` only as placeholders.
8. **`Contributions<V>` name.** Previously `Plugs<V>`. Keep `Contributions`, to match the
   socket kind.
