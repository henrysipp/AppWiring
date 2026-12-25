load(":common.bzl", "GraphInfo", "IMPLEMENTATIONS", "linkers", "options", "ModuleInfo", "SESSION_SOCKET", "SUFFIX", "TESTS_FAKE", "wiring", "check_deps", "collect", "find", "folder_name", "interface_of", "module_sources", "module_tests", "own_package", "swift_library", "swift_type")
load(":resolve.bzl", "constant")

# New plugins supply static plug(). Constructor injection is reserved for legacy targets.
def plugin(socket, name):
    return struct(socket = socket, intent = None, name = name)

# A type conforming to IntentHandler for `intent`. The library's generated plugHandlers plugs it into the app's router.
def intent_handler(intent, name):
    return struct(socket = None, intent = intent, name = name)

# <Module>_Generated.swift, compiled into the library's own module.
def _generated(ctx):
    defined, _, _, intents = collect(ctx.attrs.interfaces)
    reads = [find(defined, id) for id in ctx.attrs.sockets if id != SESSION_SOCKET]
    actor = "@MainActor " if ctx.attrs.main_actor else ""
    tools = ctx.attrs.tools
    param = "tools: Tools" if tools else ""
    arg = "tools: tools" if tools else ""
    handlers = []
    offers = {}
    for wired, intent, symbol in ctx.attrs.plugins:
        if intent:
            handlers.append(struct(intent = find(intents, intent), symbol = symbol))
            continue
        socket = find(defined, wired)
        offers.setdefault(socket["prop"], struct(socket = socket, symbols = [])).symbols.append(symbol)

    # Feature code sees what it reads without importing it again.
    exported = {s["module"]: True for s in reads}
    if tools or ctx.attrs.assembly_scope or (not ctx.attrs.legacy and (handlers or ctx.attrs.sockets)):
        exported["Toolkit"] = True
    if any([h.intent["screen"] for h in handlers]):
        exported["DesignSystem"] = True
    if handlers:
        exported["Intents"] = True
    exported.update({h.intent["module"]: True for h in handlers})
    plain = {o.socket["module"]: True for o in offers.values()}
    shared_sockets = [s["prop"] for s in reads if s["prop"] in offers]
    if shared_sockets:
        plain["Foundation"] = True
    lines = ["@_exported import " + m for m in sorted(exported)]
    lines.extend(["import " + m for m in sorted(plain) if m not in exported and m != ctx.attrs.module])

    if not ctx.attrs.legacy and ctx.attrs.sockets:
        base = "AssemblyScoped" if ctx.attrs.assembly_scope else "Sendable"
        lines.extend(["", actor + "public protocol SocketProvider: " + base + " {"])
        lines.extend(["    var {}: {} {{ get }}".format(s["prop"], swift_type(s)) for s in reads])
        if SESSION_SOCKET in ctx.attrs.sockets:
            lines.append("    func session() -> UserSession")
        lines.append("}")

    if not ctx.attrs.legacy and (ctx.attrs.sockets or ctx.attrs.assembly_scope):
        provider = "SocketProvider" if ctx.attrs.sockets else "AssemblyScoped"
        lines.extend(["", actor + "enum Sockets {"])
        lines.append("    static var provider: any {0} {{ Plugboard.resolve((any {0}).self) }}".format(provider))
        lines.extend(["    static var {0}: {1} {{ provider.{0} }}".format(s["prop"], swift_type(s)) for s in reads])
        if SESSION_SOCKET in ctx.attrs.sockets:
            lines.append("    static func session() -> UserSession { provider.session() }")
        if ctx.attrs.assembly_scope:
            lines.extend([
                "    static func shared<Value>(_ key: Any.Type, _ create: () -> Value) -> Value {",
                "        provider.instances.shared(key, create)",
                "    }",
            ])
        lines.append("}")

    if tools:
        declaration = "@MainActor public final class Sockets {" if actor else "public struct Sockets: Sendable {"
        lines.extend(["", declaration])
        for s in reads:
            lines.append("    private let _{}: Lazy<{}>".format(s["prop"], swift_type(s)))
            lines.append("    public var {0}: {1} {{ _{0}.get() }}".format(s["prop"], swift_type(s)))
        lines.append("    public init(" + ", ".join(["{}: Lazy<{}>".format(s["prop"], swift_type(s)) for s in reads]) + ") {")
        lines.extend(["        _{0} = {0}".format(s["prop"]) for s in reads])
        lines.extend(["    }", "}", "", "public typealias Tools = LegacyToolbox<Sockets>"])

    if handlers:
        params = ["into router: some IntentPlugging"]
        if ctx.attrs.legacy:
            if tools:
                params.append(param)
        else:
            if ctx.attrs.assembly_scope:
                params.append("provider: some Sendable")
            kind = "LoggedOutToolbox" if ctx.attrs.before_login else "Toolbox"
            params.append("toolbox: @escaping " + actor + "@Sendable () -> " + kind)
            arg = "toolbox: toolbox()"
        lines.extend(["", actor + "public func plugHandlers(" + ", ".join(params) + ") {"])
        wrap = ctx.attrs.cached_handlers and not ctx.attrs.legacy
        for h in handlers:
            typ = "ScreenRequest<{}>".format(h.intent["type"]) if h.intent["screen"] else h.intent["type"]
            make = "{}({})".format(h.symbol, arg)
            if wrap:
                capture = "(provider: provider)" if ctx.attrs.assembly_scope else ""
                make = "PerIntent" + capture + " { " + make + " }"
            lines.append("    router.plug({}.self) {{ {} }}".format(typ, make))
        lines.append("}")
        # App routers cache legacy handlers. Fetch the current toolbox on every send.
        if wrap:
            lines.extend(["", "private struct PerIntent<H: IntentHandler>: IntentHandler {"])
            handle = "make().handle(intent)"
            if ctx.attrs.assembly_scope:
                lines.append("    let provider: any Sendable")
                handle = "Plugboard.with(provider) { " + handle + " }"
            lines.extend([
                "    let make: " + actor + "@Sendable () -> H",
                "    " + actor + "func handle(_ intent: H.Intent) { " + handle + " }",
                "}",
            ])

    for prop in sorted(offers):
        socket = offers[prop].socket
        values = ["{}({})".format(symbol, arg) if ctx.attrs.legacy else symbol + ".plug()" for symbol in offers[prop].symbols]
        if socket["many"]:
            value = "[" + ", ".join(values) + "]"
        elif len(values) > 1:
            fail("two plugins for {} in {}".format(constant(socket), ctx.label.raw_target()))
        else:
            value = values[0]
        lines.extend(["", actor + "public func {}({}) -> {} {{".format(prop, param, swift_type(socket))])
        if prop in shared_sockets:
            # plug() is synchronous. Keep the guard on this stack's thread so
            # independent readers and tasks launched by a provider remain valid.
            key = "AppWiring." + ctx.attrs.module + "." + prop
            if ctx.attrs.assembly_scope:
                key += ".\\(ObjectIdentifier(Sockets.provider))"
            lines.extend([
                "    let stack = Foundation.Thread.current.threadDictionary",
                '    let key = "' + key + '"',
                '    precondition(stack[key] == nil, "Recursive construction of ' + constant(socket) + ' in ' + ctx.attrs.module + '")',
                "    stack[key] = true",
                "    defer { stack.removeObject(forKey: key) }",
            ])
            value = "return " + value
        lines.extend(["    " + value, "}"])

    return [DefaultInfo(default_output = ctx.actions.write(ctx.attrs.module + "_Generated.swift", "\n".join(lines) + "\n"))]

_generated_rule = rule(impl = _generated, attrs = {
    "assembly_scope": attrs.bool(),
    "main_actor": attrs.bool(),
    "module": attrs.string(),
    "tools": attrs.bool(),
    "legacy": attrs.bool(),
    "cached_handlers": attrs.bool(),
    "before_login": attrs.bool(),
    "sockets": attrs.list(attrs.string()),
    "plugins": attrs.list(attrs.tuple(attrs.string(), attrs.string(), attrs.string())),
    "interfaces": attrs.list(attrs.dep()),
})

def _library(ctx):
    impl = ctx.attrs.implementation
    kind = ctx.attrs.kind
    check_deps(ctx, kind)
    defined, sockets, plugins, intents = collect(ctx.attrs.deps)
    reads = [find(defined, id) for id in ctx.attrs.sockets if id != SESSION_SOCKET]
    needs = ctx.attrs.sockets
    for s in reads:
        sockets[s["id"]] = s
    for wired, intent, symbol in ctx.attrs.plugins:
        socket = find(defined, wired) if wired else None
        if intent and kind != "feature":
            fail("{} is a {} and cannot handle {}. Only a feature handles intents".format(ctx.label.raw_target(), kind, intent))
        if socket:
            sockets[socket["id"]] = socket
            if wired in needs and ctx.attrs.legacy:
                fail("{} cannot take a toolbox containing its own socket {}".format(symbol, constant(socket)))
        # One type can fill several sockets, so the socket or intent is part of the key.
        id = "{} for {} in {}".format(symbol, wired or intent, ctx.label.raw_target())
        if id in plugins:
            fail("duplicate plugin " + id)
        plugins[id] = struct(
            id = id,
            socket = socket,
            intent = find(intents, intent) if intent else None,
            # Module-level access does not imply the factory reads its own socket.
            # Guard actual reentry above and keep all other construction edges.
            needs = [need for need in needs if need != wired],
            module = ctx.attrs.module,
            tools = ctx.attrs.tools,
            legacy = ctx.attrs.legacy,
            before_login = ctx.attrs.before_login,
            kind = kind,
            library = ctx.label.raw_target(),
        )
    return impl.providers + [
        GraphInfo(defined = defined, sockets = sockets, plugins = plugins, intents = intents),
        ModuleInfo(kind = kind, reader = None if ctx.attrs.legacy else struct(
            module = ctx.attrs.module,
            needs = needs,
            before_login = ctx.attrs.before_login,
        )),
    ]

_library_rule = rule(impl = _library, attrs = {
    "implementation": attrs.dep(),
    "kind": attrs.enum(IMPLEMENTATIONS),
    "variants": attrs.option(attrs.list(attrs.string()), default = None),
    "module": attrs.string(),
    "tools": attrs.bool(),
    "legacy": attrs.bool(),
    "before_login": attrs.bool(),
    "plugins": attrs.list(attrs.tuple(attrs.string(), attrs.string(), attrs.string())),
    "sockets": attrs.list(attrs.string()),
    "deps": attrs.list(attrs.dep()),
})

# The body of hb_feature, hb_service and hb_fake.
#
# Each module gets static access to its declared sockets. Plugins own their lifetime
# through plug(). Existing constructor-injected modules opt into legacy explicitly.
def _module(kind, name, plugins = [], sockets = None, legacy = False, before_login = False, srcs = None, deps = [], exported_deps = [], test_deps = [], variants = None, **kwargs):
    if variants != None and (not variants or not all(variants)):
        fail("Specify at least one variant or omit variants to register everywhere")
    conventional = srcs == None
    if legacy and options().get("assembly_scope"):
        fail("Assembly-scoped providers must use static plug()")
    if legacy and before_login:
        fail("before_login is only available for per-fetch modules")
    if (legacy or before_login) and SESSION_SOCKET in (sockets or []):
        fail("Only signed-in modules can list SESSION_SOCKET")
    tools = legacy and sockets != None
    reads = sockets or []
    interfaces = {interface_of(id): True for id in reads if id != SESSION_SOCKET}
    wired = {dep: True for dep in exported_deps}
    if kind == "feature":
        wired.update({dep: True for dep in options().get("feature_deps", [])})
        if options().get("owns_intents"):
            if conventional and not any([p.intent for p in plugins]):
                fail("{} needs a screen intent and handler".format(package_name()))
            for p in plugins:
                if p.intent and interface_of(p.intent) != "//" + package_name() + ":interface":
                    fail("The declaring feature owns the handler for " + p.intent)
            for dep in deps + exported_deps:
                if dep.split(":")[0] in options().get("private_navigation", []):
                    fail("{} must use the Navigator socket".format(package_name()))
    for p in plugins:
        interfaces[interface_of(p.socket or p.intent)] = True
        if p.intent:
            wired[wiring("Intents")] = True
    wired.update(interfaces)
    if tools or (options().get("assembly_scope") and plugins) or (not legacy and (reads or any([p.intent for p in plugins]))):
        wired[wiring("Toolbox")] = True
    kwargs.setdefault("module_name", folder_name() + SUFFIX[kind] if conventional else name)
    srcs = list(module_sources(kind, srcs))
    entries = [(p.socket or "", p.intent or "", p.name) for p in plugins]
    if tools or reads or plugins:
        _generated_rule(
            name = name + "_generated",
            assembly_scope = options().get("assembly_scope", False),
            main_actor = options().get("main_actor", not options()),
            module = kwargs["module_name"],
            tools = tools,
            legacy = legacy,
            cached_handlers = bool(options()),
            before_login = before_login,
            sockets = reads,
            plugins = entries,
            interfaces = interfaces.keys(),
            visibility = own_package(),
        )
        srcs.append(":" + name + "_generated")
    swift_library(name = name + "_swift", srcs = srcs, deps = deps, exported_deps = wired.keys(), visibility = own_package(), **kwargs)
    _library_rule(
        name = name,
        implementation = ":" + name + "_swift",
        kind = kind,
        variants = variants,
        visibility = linkers(),
        module = kwargs["module_name"],
        tools = tools,
        legacy = legacy,
        before_login = before_login,
        plugins = entries,
        sockets = reads,
        deps = deps + wired.keys(),
    )
    if conventional and kind == "fake":
        native.alias(name = TESTS_FAKE, actual = ":" + name, visibility = own_package())
    elif conventional:
        generated = []
        if not legacy and reads and native.glob(["Tests/**/*.swift"]):
            _fake_rule(
                name = name + "_fakes",
                assembly_scope = options().get("assembly_scope", False),
                module = kwargs["module_name"],
                sockets = reads,
                interfaces = interfaces.keys(),
                main_actor = options().get("main_actor", not options()),
            )
            generated.append(":" + name + "_fakes")
        module_tests(name, test_deps, generated)

# A user-facing area of the app. It can read sockets, fill them and handle intents.
def hb_feature(name, **kwargs):
    _module("feature", name, **kwargs)

# Stateful code with no UI, like storage or networking. It reads and fills sockets.
def hb_service(name, **kwargs):
    _module("service", name, **kwargs)

# A stand-in for a service in tests and preview apps. Only an `hb_app` with `fakes = True` can link it.
def hb_fake(name, **kwargs):
    _module("fake", name, **kwargs)

def _fake_source(ctx):
    defined, _, _, _ = collect(ctx.attrs.interfaces)
    reads = [find(defined, id) for id in ctx.attrs.sockets if id != SESSION_SOCKET]
    imports = {s["module"]: True for s in reads}
    imports.update({m: True for m in [ctx.attrs.module, "Toolkit", "Testing"]})
    lines = ["import " + m for m in sorted(imports)]
    actor = "@MainActor " if ctx.attrs.main_actor else ""
    declaration = "final class" if ctx.attrs.assembly_scope else "struct"
    lines.append(actor + declaration + " FakeSockets: " + ctx.attrs.module + ".SocketProvider {")
    if ctx.attrs.assembly_scope:
        lines.append("    let instances = AssemblyScope()")
    fields = [(s["prop"], swift_type(s)) for s in reads]
    if SESSION_SOCKET in ctx.attrs.sockets:
        fields.append(("session", "UserSession"))
    lines.extend(["    private let _{}: ({})?".format(n, t) for n, t in fields])
    lines.append("    init(" + ", ".join(["{}: ({})? = nil".format(n, t) for n, t in fields]) + ") {")
    lines.extend(["        self._{0} = {0}".format(n) for n, _ in fields])
    lines.append("    }")
    for n, t in fields:
        signature = "func session() -> UserSession" if n == "session" else "var {}: {}".format(n, t)
        lines.extend(["    " + signature + " {", '        guard let _{0} else {{ preconditionFailure("Missing fake for {0}") }}'.format(n), "        return _" + n, "    }"])
    lines.append("}")
    lines.append(_TRAIT.replace("ACTOR", actor))
    return [DefaultInfo(default_output = ctx.actions.write("FakeSockets.swift", "\n".join(lines)))]

_fake_rule = rule(impl = _fake_source, attrs = {
    "assembly_scope": attrs.bool(),
    "module": attrs.string(),
    "main_actor": attrs.bool(),
    "interfaces": attrs.list(attrs.dep()),
    "sockets": attrs.list(attrs.string()),
})

_TRAIT = """
struct SocketsTrait: TestTrait, SuiteTrait, TestScoping {
    let make: ACTOR@Sendable () -> FakeSockets
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing body: @concurrent @Sendable () async throws -> Void) async throws {
        try await Plugboard.with(make()) { try await body() }
    }
}

extension Trait where Self == SocketsTrait {
    static func sockets(_ make: @escaping @autoclosure ACTOR@Sendable () -> FakeSockets) -> Self {
        Self(make: make)
    }
}
"""
