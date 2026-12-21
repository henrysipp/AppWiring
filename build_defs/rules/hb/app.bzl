load(":common.bzl", "ModuleInfo", "interface_of", "options", "wiring", "collect", "lower_first", "swift_library", "swift_type")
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

# Assembly.swift. Every socket is one Lazy that all of its readers share.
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
    imports = {m: True for m in ["Intents", "Router", "Toolkit", "os"]}
    imports.update({s["module"]: True for s in sockets})
    screens = [intents[id] for id in sorted(intents) if intents[id]["screen"]]
    if screens:
        imports["Wiring"] = True
        imports.update({i["module"]: True for i in screens})
    # Implementations stay out of Composition's interface, so code that imports it cannot reach them.
    hidden = {p.module: True for p in offered.values() if p.module not in imports}
    names = {"app": "the app toolbox", "dispatcher": "the dispatcher", "router": "the router"}
    fields = []
    dispatcher = "router" if ctx.attrs.direct_dispatcher else "router.dispatcher"
    setup = [
        "        let router = IntentRouter()",
        "        let app = Toolbox(logger: Logger(subsystem: \"{}\", category: \"app\"), dispatcher: {})".format(ctx.attrs.subsystem, dispatcher),
    ]
    # Allocate explicitly late lists before their consumers, then bind their factories last.
    for socket, _ in ordered:
        if socket["late"]:
            setup.append("        let {} = Lazy<{}>()".format(socket["prop"], swift_type(socket)))
    for socket, group in sorted(ordered, key = lambda pair: pair[0]["late"]):
        prop = socket["prop"]
        if names.setdefault(prop, socket["id"]) != socket["id"]:
            fail("conflicting names in assembly: {} and {}".format(names[prop], socket["id"]))
        calls = ["input" + socket["name"] if not p.module else "{}.{}({})".format(p.module, prop, ", ".join(_tools(p, known, names, setup))) for p in _libraries(group)]
        value = " + ".join(calls) if calls else "[]"
        if socket["unique"] and calls:
            value = "uniquePlugins(" + value + ")"
        if socket["late"]:
            setup.append("        {}.bind {{ {} }}".format(prop, value))
        else:
            setup.append("        let {} = Lazy<{}> {{ {} }}".format(prop, swift_type(socket), value))
        fields.append("    private let _{}: Lazy<{}>".format(prop, swift_type(socket)))
        fields.append("    public var {0}: {1} {{ _{0}.get() }}".format(prop, swift_type(socket)))
    for p in _libraries(handlers):
        setup.append("        {}.plugHandlers({})".format(p.module, ", ".join(["into: router"] + _tools(p, known, names, setup))))
    setup.extend(["        _{0} = {0}".format(socket["prop"]) for socket, _ in ordered])
    lines = ["import " + m for m in sorted(imports)] + ["internal import " + m for m in sorted(hidden)]
    if screens:
        lines.extend(["", "public enum AllIntents {", "    public static let types: [any RouteIntent.Type] = ["])
        lines.extend(["        " + i["type"] + ".self," for i in screens])
        lines.extend(["    ]", "    public static let routeTypes = RouteTypes(types)", "}"])
    declaration = "@MainActor public final class Assembly {" if ctx.attrs.main_actor else "public final class Assembly: Sendable {"
    lines.extend(["", declaration, "    public let dispatcher: any IntentDispatcher"])
    lines.extend(fields + ["", "    public init(" + ", ".join(params) + ") {"] + setup + ["        dispatcher = router", "    }", "}"])
    return [DefaultInfo(default_output = ctx.actions.write("Assembly.swift", "\n".join(lines) + "\n"))]

_assembly_rule = rule(impl = _assembly, attrs = {
    "variant": attrs.string(),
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
def hb_app(name, deps = None, fakes = False, subsystem = None, interfaces = [], inputs = [], exported_deps = [], module_name = "Composition", visibility = []):
    config = options()
    if deps == None:
        # Select providers before constructing the graph so other variants never link.
        catalog = json.decode(read_root_config(config["catalog"], "modules", "{}"))
        if not catalog:
            fail("Run make setup to generate the module catalog")
        deps = []
        exposed = {}
        for label, entry in catalog.items():
            if entry["variants"] == None or name in entry["variants"]:
                deps.append(label)
                exposed.update({interface_of(id): True for id in entry["sockets"]})
        exported_deps = exported_deps + exposed.keys()
    _assembly_rule(
        name = name + "_source",
        variant = name,
        deps = deps + interfaces,
        inputs = inputs,
        fakes = fakes,
        subsystem = subsystem or config.get("subsystem", "AppWiring"),
        main_actor = config.get("main_actor", False),
        direct_dispatcher = config.get("direct_dispatcher", not config),
        expose_lists = config.get("expose_lists", False),
    )
    swift_library(
        name = name,
        module_name = module_name,
        srcs = [":" + name + "_source"],
        deps = deps,
        exported_deps = [wiring(m) for m in ["Intents", "Router", "Toolbox"]] + interfaces + exported_deps,
        swift_compiler_flags = ["-enable-library-evolution"],
        visibility = visibility,
    )
