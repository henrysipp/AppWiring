load(":common.bzl", "INTENTS", "ModuleInfo", "ROUTER", "TOOLBOX", "collect", "lower_first", "swift_library", "swift_type")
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
        args = ["{0}: {0}".format(known[id]["prop"]) for id in plugin.needs]
        setup.append("        let {} = app.scoped({}.Sockets({}))".format(name, plugin.module, ", ".join(args)))
    return ["tools: " + name]

# Assembly.swift. Every socket is one Lazy that all of its readers share.
def _assembly(ctx):
    _, known, offered, intents = collect(ctx.attrs.deps)
    if not ctx.attrs.fakes:
        # Only an app can depend on an implementation, so every fake it links is a direct dep.
        for dep in ctx.attrs.deps:
            info = dep.get(ModuleInfo)
            if info and info.kind == "fake":
                fail("{} links the fake {}. Only an hb_app with fakes = True can".format(ctx.label.raw_target(), dep.label.raw_target()))
    sockets = [known[id] for id in sorted(known)]
    ordered, handlers = resolve(sockets, offered.values(), intents.values())
    imports = {m: True for m in ["Intents", "Router", "Toolkit", "os"]}
    imports.update({s["module"]: True for s in sockets})
    # Implementations stay out of Composition's interface, so code that imports it cannot reach them.
    hidden = {p.module: True for p in offered.values() if p.module not in imports}
    names = {"app": "the app toolbox", "dispatcher": "the dispatcher", "router": "the router"}
    fields = []
    setup = [
        "        let router = IntentRouter()",
        "        let app = Toolbox(logger: Logger(subsystem: \"{}\", category: \"app\"), dispatcher: router)".format(ctx.attrs.subsystem),
    ]
    for socket, group in ordered:
        prop = socket["prop"]
        if names.setdefault(prop, socket["id"]) != socket["id"]:
            fail("conflicting names in assembly: {} and {}".format(names[prop], socket["id"]))
        calls = ["{}.{}({})".format(p.module, prop, ", ".join(_tools(p, known, names, setup))) for p in _libraries(group)]
        setup.append("        let {} = Lazy<{}> {{ {} }}".format(prop, swift_type(socket), " + ".join(calls) if calls else "[]"))
        fields.append("    private let _{}: Lazy<{}>".format(prop, swift_type(socket)))
        fields.append("    public var {0}: {1} {{ _{0}.get() }}".format(prop, swift_type(socket)))
    for p in _libraries(handlers):
        setup.append("        {}.plugHandlers({})".format(p.module, ", ".join(["into: router"] + _tools(p, known, names, setup))))
    setup.extend(["        _{0} = {0}".format(socket["prop"]) for socket, _ in ordered])
    lines = ["import " + m for m in sorted(imports)] + ["internal import " + m for m in sorted(hidden)]
    lines.extend(["", "public final class Assembly: Sendable {", "    public let dispatcher: any IntentDispatcher"])
    lines.extend(fields + ["", "    public init() {"] + setup + ["        dispatcher = router", "    }", "}"])
    return [DefaultInfo(default_output = ctx.actions.write("Assembly.swift", "\n".join(lines) + "\n"))]

_assembly_rule = rule(impl = _assembly, attrs = {
    "deps": attrs.list(attrs.dep()),
    "fakes": attrs.bool(),
    "subsystem": attrs.string(),
})

# Checks what the app links and generates its `Assembly` as the `Composition` module. Every single
# socket has exactly one plugin, every intent has exactly one handler and no sockets need each
# other in a cycle. `fakes` lets the app link `hb_fake` modules, for previews and tests.
# `subsystem` is the logger's.
def hb_app(name, deps, fakes = False, subsystem = "AppWiring"):
    _assembly_rule(name = name + "_source", deps = deps, fakes = fakes, subsystem = subsystem)
    # Library evolution keeps the internal imports out of Composition's module, so the app cannot load them.
    swift_library(
        name = name,
        module_name = "Composition",
        srcs = [":" + name + "_source"],
        deps = deps,
        exported_deps = [INTENTS, ROUTER, TOOLBOX],
        swift_compiler_flags = ["-enable-library-evolution"],
    )
