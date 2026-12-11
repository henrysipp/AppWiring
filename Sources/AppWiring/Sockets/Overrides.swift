/// Plugs a test or preview supplies in place of the app's. Chain them:
/// `.override(\.itemRepository) { MockItemRepository() }.override(\.apiClient) { StubClient() }`.
@MainActor
public struct PlugOverrides {
    var slots: [SocketID: [PlugSlot]] = [:]
    private var sequence = 0

    public init() {}

    /// Replaces a single-plug socket's plug.
    public static func override<P>(
        _ socket: KeyPath<SocketCatalog, Socket<P>>,
        _ make: @escaping @MainActor () -> P,
    ) -> Self {
        Self().override(socket, make)
    }

    /// Replaces all of a socket's plugs, in this order. `with: []` makes it empty.
    public static func override<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>, with plugs: [P]) -> Self {
        Self().override(socket, with: plugs)
    }

    public func override<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>, _ make: @escaping @MainActor () -> P) -> Self {
        adding(socket, [make])
    }

    public func override<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>, with plugs: [P]) -> Self {
        adding(socket, plugs.map { plug in { plug } })
    }

    private func adding<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>, _ makes: [@MainActor () -> P]) -> Self {
        var copy = self
        let id = SocketCatalog()[keyPath: socket].id
        copy.slots[id] = makes.map { make in
            copy.sequence += 1
            return PlugSlot(
                socket: id,
                contributor: "Override",
                priority: .default,
                sequence: copy.sequence,
                isEnabled: nil,
            ) { _ in make() }
        }
        return copy
    }
}

public extension Plugboard {
    /// A plugboard holding only `overrides`, on top of `base` if given. Without a `base`, reading
    /// any socket that isn't overridden stops, single-plug or many, so a test can never fall
    /// through to a live implementation or an accidental empty list. Screens' tests usually want
    /// `Toolbox.test` instead.
    convenience init(over base: Plugboard? = nil, _ overrides: PlugOverrides) {
        self.init(slots: overrides.slots, base: base, isStrict: true)
    }
}
