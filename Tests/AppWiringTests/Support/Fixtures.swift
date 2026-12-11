import AppWiring
import Observation

struct Row: Equatable {
    let id: String
}

@MainActor
protocol Greeter: AnyObject {
    var greeting: String { get }
}

@MainActor
final class LiveGreeter: Greeter {
    let greeting: String
    init(_ greeting: String = "hello") { self.greeting = greeting }
}

/// Wraps another greeter, adding to its greeting: for decorators.
@MainActor
final class Shouting: Greeter {
    let inner: any Greeter
    let suffix: String
    init(_ inner: any Greeter, _ suffix: String = "!") {
        self.inner = inner
        self.suffix = suffix
    }

    var greeting: String { inner.greeting + suffix }
}

/// Counts how many were made.
@MainActor
final class Counter {
    static var made = 0
    let number: Int
    init() {
        Self.made += 1
        number = Self.made
    }
}

extension SocketCatalog {
    var greeter: Dependency<any Greeter> { Dependency() }
    var name: Dependency<String> { Dependency() }
    var counter: Dependency<Counter> { Dependency() }
    var optionalGreeter: OptionalDependency<any Greeter> { OptionalDependency() }
    var rows: Contribution<Row> { Contribution(rules: [.unique(by: \.id, "row id")]) }
    var tagged: Contribution<Row> {
        Contribution(rules: [.custom("non-empty id") { rows in rows.filter(\.id.isEmpty).map { _ in "a row has an empty id" } }])
    }
    var cycleA: Dependency<String> { Dependency() }
    var cycleB: Dependency<String> { Dependency() }
}

@MainActor
@Observable
final class Flags {
    var isOn = false
}

/// A feature whose wiring is a closure, so each test can wire its own.
protocol TestFeature: Feature {
    var wiring: @MainActor (Wiring<Self>) -> Void { get set }
}

extension TestFeature {
    init(_ wiring: @escaping @MainActor (Wiring<Self>) -> Void) {
        self.init()
        self.wiring = wiring
    }

    func wire(_ app: Wiring<Self>) { wiring(app) }
}

enum Alpha {}
enum Beta {}

/// Reads nothing. Its id is its tag's name.
struct Plain<Tag>: TestFeature {
    static var id: FeatureID { FeatureID(String(describing: Tag.self)) }
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

struct NeedsGreeter: TestFeature {
    let greeter = Need(\.greeter)
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

struct NeedsName: TestFeature {
    let name = Need(\.name)
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

/// One read of each kind, and an owned value.
struct Reads: TestFeature {
    let greeter = Need(\.greeter)
    let optionalGreeter = Maybe(\.optionalGreeter)
    let rows = Gather(\.rows)
    let counter = Need(\.counter)
    let owned = Owned { (tools: Toolbox<Self>) in LiveGreeter("owned \(tools.greeter.greeting)") }
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

struct MaybeAndGather: TestFeature {
    let optionalGreeter = Maybe(\.optionalGreeter)
    let rows = Gather(\.rows)
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

struct Cycle: TestFeature {
    let cycleA = Need(\.cycleA)
    let cycleB = Need(\.cycleB)
    var wiring: @MainActor (Wiring<Self>) -> Void = { _ in }
}

@MainActor
func kinds(_ features: [any Feature], allowingMissing: Set<AnyKeyPath> = []) -> [WiringIssue.Kind] {
    do {
        _ = try Plugboard.assemble(features, allowingMissing: allowingMissing)
        return []
    } catch {
        return error.issues.map(\.kind)
    }
}
