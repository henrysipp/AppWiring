/// A feature's single plug-in point. The app lists modules; each one registers its routes
/// in `register(in:)` and plugs into sockets (menu items, dependencies, …) in `contribute(to:)`.
///
/// ```swift
/// public struct NotesModule: FeatureModule {
///     public init() {}
///     public func register(in app: AppRegistry) {
///         app.register(OpenNotes.self) { _, tools in NotesView(tools: tools) }
///     }
///     public func contribute(to registrar: inout Registrar) {
///         registrar.plug(\.noteStore) { InMemoryNoteStore() }
///         registrar.plug(\.menuItems) { MenuItem(title: "Notes", intent: OpenNotes()) }
///     }
/// }
/// ```
@MainActor
public protocol FeatureModule: Contributor {
    func register(in app: AppRegistry)
}

public extension FeatureModule {
    func register(in _: AppRegistry) {}
    func contribute(to _: inout Registrar) {}
}
