load(":common.bzl", "ModuleInfo", "SESSION_SOCKET", "options", "wiring", "collect", "lower_first", "swift_library", "swift_type")
load(":resolve.bzl", "resolve")

# One plugin per library, in order. A library's generated function returns all of its plugins for a socket.
def _libraries(plugins):
    first = {}
    for p in plugins:
        first.setdefault(p.module, p)
    return first.values()

# The `tools:` argument for a library's generated functions. Its toolbox is declared once, before the first use.
def _tools(plugin, known, names, setup):
    if not plugin.tools:
        return []
    name = lower_first(plugin.module) + "Tools"
    if name not in names:
        names[name] = plugin.module
        args = ["{0}: {0}".format(known[id]["prop"]) + (".reference()" if known[id]["late"] else "") for id in plugin.needs]
        setup.append("        let {} = app.scoped({}.Sockets({}))".format(name, plugin.module, ", ".join(args)))
    return ["tools: " + name]

# Late lists can point back into the graph, so propagate session requirements to a fixed point.
def _signed_in(ordered, readers, plugins):
    required = {SESSION_SOCKET: True}
    for _ in range(len(ordered)):
        count = len(required)
        for socket, group in ordered:
            if any([need in required for p in group for need in p.needs]):
                required[socket["id"]] = True
        if count == len(required):
            break
    for reader in readers:
        if reader.before_login:
            for need in reader.needs:
                if need in required:
                    fail("{} runs before login but {} requires a session".format(reader.module, need))
    for p in plugins:
        if p.module and p.legacy and any([need in required for need in p.needs]):
            fail("{} cannot cache a session dependency in legacy Tools".format(p.module))
    return required

_SESSION_API = """
    @discardableResult
    public func signIn(_ session: UserSession) -> SignedIn {
        plugs.current.start(session)
        return SignedIn(plugs: plugs)
    }

    public func signOut() { plugs.current.end() }

    public func run<Result>(
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> Result
    ) async rethrows -> Result {
        try await Plugboard.with(plugs, isolation: isolation, operation)
    }
"""

def _assembly(ctx):
    defined, known, offered, intents = collect(ctx.attrs.deps)
    if not ctx.attrs.fakes:
        # Only an app can depend on an implementation, so every fake it links is a direct dep.
        for dep in ctx.attrs.deps:
            info = dep.get(ModuleInfo)
            if info and info.kind == "fake":
                fail("{} links the fake {}. Only an hb_app with fakes = True can".format(ctx.label.raw_target(), dep.label.raw_target()))
    params = []
    plugins = list(offered.values())
    for id in ctx.attrs.inputs:
        if id not in known or known[id]["many"]:
            fail("expected a consumed single app input " + id)
        socket = known[id]
        params.append("input" + socket["name"] + ": " + swift_type(socket))
        plugins.append(struct(id = "app " + id, socket = socket, intent = None, needs = [], module = None))
    for id, socket in defined.items():
        if ctx.attrs.expose_lists and socket["many"]:
            known[id] = socket
    sockets = [known[id] for id in sorted(known)]
    for p in offered.values():
        if p.intent and p.intent["variants"] != None and ctx.attrs.variant not in p.intent["variants"]:
            fail("{} handles {} outside its intent variants".format(p.library, p.intent["id"]))
    active = [i for i in intents.values() if i["variants"] == None or ctx.attrs.variant in i["variants"]]
    ordered, handlers = resolve(sockets, plugins, active)
    readers = [dep[ModuleInfo].reader for dep in ctx.attrs.deps if dep.get(ModuleInfo) and dep[ModuleInfo].reader]
    required = _signed_in(ordered, readers, plugins)
    imports = {m: True for m in ["Intents", "Router", "Toolkit", "os"]}
    imports.update({s["module"]: True for s in sockets})
    screens = [intents[id] for id in sorted(intents) if intents[id]["screen"]]
    if screens:
        imports["Wiring"] = True
        imports.update({i["module"]: True for i in screens})
    # Implementations stay out of Composition's interface, so code that imports it cannot reach them.
    hidden = {p.module: True for p in offered.values() if p.module not in imports}
    hidden.update({r.module: True for r in readers if r.module not in imports})
    names = {n: "the assembly" for n in ["app", "dispatcher", "router", "plugs", "session", "current", "logger"]}
    fields = []
    signed = []
    providers = ["    let current = CurrentSession()", "    func session() -> UserSession { current.get() }"]
    if ctx.attrs.assembly_scope:
        providers.append("    let instances = AssemblyScope()")
    bindings = []
    inputs = []
    dispatcher = "router" if ctx.attrs.direct_dispatcher else "router.dispatcher"
    setup = ["        let router = IntentRouter()"]
    if any([p.tools or (p.intent and not p.legacy) for p in offered.values()]):
        setup.append('        let logger = Logger(subsystem: "{}", category: "app")'.format(ctx.attrs.subsystem))
    if any([p.tools for p in offered.values()]):
        setup.append("        let app = LegacyToolbox(logger: logger, dispatcher: {})".format(dispatcher))
    if ctx.attrs.navigation and handlers:
        imports["Navigation"] = True
        params.append("navigator: any Navigator")
    # A legacy reader needs a box even when the provider has switched to plug().
    boxed = {need: True for p in offered.values() if p.legacy for need in p.needs}
    for socket, _ in ordered:
        if socket["late"] and not ctx.attrs.assembly_scope:
            setup.append("        let {} = Lazy<{}>()".format(socket["prop"], swift_type(socket)))
    for socket, group in sorted(ordered, key = lambda pair: pair[0]["late"]):
        prop = socket["prop"]
        typ = swift_type(socket)
        if names.setdefault(prop, socket["id"]) != socket["id"]:
            fail("conflicting names in assembly: {} and {}".format(names[prop], socket["id"]))
        dynamic = any([p.module and not p.legacy for p in group])
        calls = []
        for i, p in enumerate(_libraries(group)):
            if not p.module:
                calls.append("input" + socket["name"])
                continue
            call = "{}.{}({})".format(p.module, prop, ", ".join(_tools(p, known, names, setup)))
            # A list can mix cached legacy contributors with per-fetch plugins.
            if dynamic and p.legacy:
                part = "{}Part{}".format(prop, i)
                setup.append("        let {} = Lazy<{}> {{ {} }}".format(part, typ, call))
                call = part + ".get()"
            calls.append(call)
        value = " + ".join(calls) if calls else "[]"
        if socket["unique"] and calls:
            value = "uniquePlugins(" + value + ")"
        if ctx.attrs.assembly_scope:
            if socket["id"] in ctx.attrs.inputs:
                inputs.append((value, typ))
                bindings.append("{0}: {0}".format(value))
                providers.append("    let {}: {}".format(value, typ))
            elif calls:
                value = "Plugboard.with(self) { " + value + " }"
        elif socket["late"] or socket["id"] in boxed or any([not p.module or p.legacy for p in group]):
            if socket["late"]:
                method = "bindFetch" if dynamic else "bind"
                setup.append("        {}.{} {{ {} }}".format(prop, method, value))
            elif dynamic:
                setup.append("        let {} = Lazy<{}>.fetching {{ {} }}".format(prop, typ, value))
            else:
                setup.append("        let {} = Lazy<{}> {{ {} }}".format(prop, typ, value))
            providers.append("    let _{}: Lazy<{}>".format(prop, typ))
            bindings.append("_{}: {}".format(prop, prop))
            value = "_{}.get()".format(prop)
        providers.append("    var {}: {} {{ {} }}".format(prop, typ, value))
        exposed = signed if socket["id"] in required else fields
        exposed.append("    public var {0}: {1} {{ plugs.{0} }}".format(prop, typ))
    setup.append("        let plugs = Plugs(" + ", ".join(bindings) + ")")
    setup.append("        self.plugs = plugs")
    for p in _libraries(handlers):
        if p.legacy:
            setup.append("        {}.plugHandlers({})".format(p.module, ", ".join(["into: router"] + _tools(p, known, names, setup))))
        else:
            kind = "LoggedOutToolbox" if p.before_login else "Toolbox"
            args = ["logger: logger", "dispatcher: dispatcher"]
            if ctx.attrs.navigation:
                args.append("navigator: navigator")
            if not p.before_login:
                args.append("session: plugs.session()")
            capture = ", provider: plugs" if ctx.attrs.assembly_scope else ""
            setup.append("        {}.plugHandlers(into: router{}) {{ [dispatcher = {}] in".format(p.module, capture, dispatcher))
            setup.extend(["            {}({})".format(kind, ", ".join(args)), "        }"])
    if readers:
        setup.append("        Plugboard.install(plugs)")
    lines = ["import " + m for m in sorted(imports)] + ["internal import " + m for m in sorted(hidden)]
    if screens:
        lines.extend(["", "public enum AllIntents {", "    public static let types: [any RouteIntent.Type] = ["])
        lines.extend(["        " + i["type"] + ".self," for i in screens])
        lines.extend(["    ]", "    public static let routeTypes = RouteTypes(types)", "}"])
    declaration = "@MainActor public final class Assembly {" if ctx.attrs.main_actor else "public final class Assembly: Sendable {"
    lines.extend(["", declaration, "    public let dispatcher: any IntentDispatcher"])
    lines.append("    private let plugs: Plugs")
    actor = "@MainActor " if ctx.attrs.main_actor else ""
    lines.extend(fields + ["", "    public init(" + ", ".join(params) + ") {"] + setup + ["        dispatcher = router", "    }"])
    if readers:
        lines.append(_SESSION_API)
    lines.append("}")
    if readers:
        lines.extend(["", actor + "public struct SignedIn: Sendable {", "    fileprivate let plugs: Plugs"] + signed + ["}"])
    if ctx.attrs.assembly_scope:
        # A weak reference to the assembly lets late lists refer back to their consumers.
        params = ["{}: {}".format(name, typ) for name, typ in inputs]
        providers.append("    init(" + ", ".join(params) + ") {")
        providers.extend(["        self.{0} = {0}".format(name) for name, _ in inputs])
        providers.append("    }")
    declaration = "final class Plugs: AssemblyScoped" if ctx.attrs.assembly_scope else "struct Plugs: Sendable"
    lines.extend(["", actor + "private " + declaration + " {"] + providers + ["}"])
    lines.extend(["extension Plugs: {}.SocketProvider {{}}".format(r.module) for r in readers if r.needs])
    return [DefaultInfo(default_output = ctx.actions.write("Assembly.swift", "\n".join(lines) + "\n"))]

_assembly_rule = rule(impl = _assembly, attrs = {
    "assembly_scope": attrs.bool(),
    "variant": attrs.string(),
    "navigation": attrs.bool(),
    "main_actor": attrs.bool(),
    "direct_dispatcher": attrs.bool(),
    "expose_lists": attrs.bool(),
    "inputs": attrs.list(attrs.string()),
    "deps": attrs.list(attrs.dep()),
    "fakes": attrs.bool(),
    "subsystem": attrs.string(),
})

# Checks what the app links and generates its `Assembly` as the `Composition` module. Every single
# socket has exactly one plugin, every intent has exactly one handler and no sockets need each
# other in a cycle. `fakes` lets the app link `hb_fake` modules, for previews and tests.
# `subsystem` is the logger's.
def hb_app(name, deps, fakes = False, subsystem = None, interfaces = [], inputs = [], exported_deps = [], module_name = "Composition", visibility = []):
    config = options()
    _assembly_rule(
        name = name + "_source",
        assembly_scope = config.get("assembly_scope", False),
        variant = name,
        navigation = not config,
        deps = deps + interfaces,
        inputs = inputs,
        fakes = fakes,
        subsystem = subsystem or config.get("subsystem", "AppWiring"),
        main_actor = config.get("main_actor", not config),
        direct_dispatcher = config.get("direct_dispatcher", False),
        expose_lists = config.get("expose_lists", False),
    )
    swift_library(
        name = name,
        module_name = module_name,
        srcs = [":" + name + "_source"],
        deps = deps,
        exported_deps = [wiring(m) for m in (["Intents", "Router", "Toolbox"] + ([] if config else ["Navigation"]))] + interfaces + exported_deps,
        swift_compiler_flags = ["-enable-library-evolution"],
        visibility = visibility,
    )
