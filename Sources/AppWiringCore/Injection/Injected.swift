// FactoryKit-style property wrappers: view models keep their constructors, and read from the
// ambient toolbox (a test's `withTools`, else the app's installed plugboard). Each feature module
// declares them once, rooted at itself, so they read only what the feature lists:
//
//     typealias Injected<V> = AppWiringCore.Injected<NotesModule, V>
//     typealias LazyInjected<V> = AppWiringCore.LazyInjected<NotesModule, V>
//     typealias InjectedIfPresent<V> = AppWiringCore.InjectedIfPresent<NotesModule, V>
//     typealias InjectedAll<V> = AppWiringCore.InjectedAll<NotesModule, V>
//
//     @Observable final class NoteDetailViewModel {
//         @ObservationIgnored @Injected(\.store) private var store
//     }

/// Reads a `Need` or an `Owned` value when the enclosing value is made (as FactoryKit's
/// `@Injected` does), so something built inside `withTools` keeps its test values.
@MainActor
@propertyWrapper
public struct Injected<F: Feature, V> {
    public var wrappedValue: V

    public init(_ read: KeyPath<F, Need<V>>) {
        wrappedValue = Ambient.toolbox(F.self)[dynamicMember: read]
    }

    public init(_ read: KeyPath<F, Owned<F, V>>) {
        wrappedValue = Ambient.toolbox(F.self)[dynamicMember: read]
    }
}

/// Reads a `Need` or an `Owned` value on first access, then keeps it. A test toolbox in scope
/// when the enclosing value is made is the one it reads from, even if first accessed later.
@MainActor
@propertyWrapper
public struct LazyInjected<F: Feature, V> {
    private let read: @MainActor (Toolbox<F>) -> V
    private let scoped: Toolbox<F>?
    private var value: V?

    public init(_ read: KeyPath<F, Need<V>>) {
        self.read = { $0[dynamicMember: read] }
        scoped = Ambient.scopedToolbox(F.self)
    }

    public init(_ read: KeyPath<F, Owned<F, V>>) {
        self.read = { $0[dynamicMember: read] }
        scoped = Ambient.scopedToolbox(F.self)
    }

    public var wrappedValue: V {
        mutating get {
            if let value { return value }
            let value = read(scoped ?? Ambient.toolbox(F.self))
            self.value = value
            return value
        }
        set { value = newValue }
    }
}

/// Reads a `Maybe` when the enclosing value is made: `nil` while nothing provides it.
@MainActor
@propertyWrapper
public struct InjectedIfPresent<F: Feature, V> {
    public var wrappedValue: V?

    public init(_ read: KeyPath<F, Maybe<V>>) {
        wrappedValue = Ambient.toolbox(F.self)[dynamicMember: read]
    }
}

/// Reads a `Gather` when the enclosing value is made: live, read `.current`.
@MainActor
@propertyWrapper
public struct InjectedAll<F: Feature, V> {
    public let wrappedValue: Contributions<V>

    public init(_ read: KeyPath<F, Gather<V>>) {
        wrappedValue = Ambient.toolbox(F.self)[dynamicMember: read]
    }
}
