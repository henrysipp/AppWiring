load(":common.bzl", "GraphInfo", "IMPLEMENTATIONS", "linkers", "options", "ModuleInfo", "SUFFIX", "TESTS_FAKE", "wiring", "check_deps", "collect", "find", "folder_name", "interface_of", "module_sources", "module_tests", "own_package", "swift_library", "swift_type")
load(":resolve.bzl", "constant")

# `socket` and `intent` are ids.
def plugin(socket, name):
    return struct(socket = socket, intent = None, name = name)

# A type conforming to IntentHandler for `intent`. The library's generated plugHandlers plugs it into the app's router.
def intent_handler(intent, name):
    return struct(socket = None, intent = intent, name = name)

# <Module>_Generated.swift, compiled into the library's own module.
def _generated(ctx):
    defined, _, _, intents = collect(ctx.attrs.interfaces)
    reads = [find(defined, id) for id in ctx.attrs.sockets]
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
    if tools:
        exported["Toolkit"] = True
    if any([h.intent["screen"] for h in handlers]):
        exported["DesignSystem"] = True
    if handlers:
        exported["Intents"] = True
    exported.update({h.intent["module"]: True for h in handlers})
    plain = {o.socket["module"]: True for o in offers.values()}
    lines = ["@_exported import " + m for m in sorted(exported)]
    lines.extend(["import " + m for m in sorted(plain) if m not in exported and m != ctx.attrs.module])

    if tools:
        declaration = "@MainActor public final class Sockets {" if actor else "public struct Sockets: Sendable {"
        lines.extend(["", declaration])
        if ctx.attrs.state:
            lines.append("    lazy var state = {}(sockets: self)".format(ctx.attrs.state))
        for s in reads:
            lines.append("    private let _{}: Lazy<{}>".format(s["prop"], swift_type(s)))
            lines.append("    public var {0}: {1} {{ _{0}.get() }}".format(s["prop"], swift_type(s)))
        lines.append("    public init(" + ", ".join(["{}: Lazy<{}>".format(s["prop"], swift_type(s)) for s in reads]) + ") {")
        lines.extend(["        _{0} = {0}".format(s["prop"]) for s in reads])
        lines.extend(["    }", "}", "", "public typealias Tools = Toolbox<Sockets>"])

    if handlers:
        params = ["into router: some IntentPlugging"] + ([param] if tools else [])
        lines.extend(["", actor + "public func plugHandlers(" + ", ".join(params) + ") {"])
        lines.extend(["    router.plug({}.self) {{ {}({}) }}".format("ScreenRequest<{}>".format(h.intent["type"]) if h.intent["screen"] else h.intent["type"], h.symbol, arg) for h in handlers])
        lines.append("}")

    for prop in sorted(offers):
        socket = offers[prop].socket
        values = ["{}({})".format(symbol, arg) for symbol in offers[prop].symbols]
        if socket["many"]:
            value = "[" + ", ".join(values) + "]"
        elif len(values) > 1:
            fail("two plugins for {} in {}".format(constant(socket), ctx.label.raw_target()))
        else:
            value = values[0]
        lines.extend(["", actor + "public func {}({}) -> {} {{".format(prop, param, swift_type(socket)), "    " + value, "}"])

    return [DefaultInfo(default_output = ctx.actions.write(ctx.attrs.module + "_Generated.swift", "\n".join(lines) + "\n"))]

_generated_rule = rule(impl = _generated, attrs = {
    "state": attrs.string(),
    "main_actor": attrs.bool(),
    "module": attrs.string(),
    "tools": attrs.bool(),
    "sockets": attrs.list(attrs.string()),
    "plugins": attrs.list(attrs.tuple(attrs.string(), attrs.string(), attrs.string())),
    "interfaces": attrs.list(attrs.dep()),
})

def _library(ctx):
    impl = ctx.attrs.implementation
    kind = ctx.attrs.kind
    check_deps(ctx, kind)
    defined, sockets, plugins, intents = collect(ctx.attrs.deps)
    reads = [find(defined, id) for id in ctx.attrs.sockets]
    needs = [s["id"] for s in reads]
    for s in reads:
        sockets[s["id"]] = s
    for wired, intent, symbol in ctx.attrs.plugins:
        socket = find(defined, wired) if wired else None
        if intent and kind != "feature":
            fail("{} is a {} and cannot handle {}. Only a feature handles intents".format(ctx.label.raw_target(), kind, intent))
        if socket:
            sockets[socket["id"]] = socket
            if socket["id"] in needs:
                fail("{} cannot take a toolbox containing its own socket {}".format(symbol, constant(socket)))
        # One type can fill several sockets, so the socket or intent is part of the key.
        id = "{} for {} in {}".format(symbol, wired or intent, ctx.label.raw_target())
        if id in plugins:
            fail("duplicate plugin " + id)
        plugins[id] = struct(
            id = id,
            socket = socket,
            intent = find(intents, intent) if intent else None,
            needs = needs,
            module = ctx.attrs.module,
            tools = ctx.attrs.tools,
            kind = kind,
            library = ctx.label.raw_target(),
        )
    return impl.providers + [
        GraphInfo(defined = defined, sockets = sockets, plugins = plugins, intents = intents),
        ModuleInfo(kind = kind),
    ]

_library_rule = rule(impl = _library, attrs = {
    "implementation": attrs.dep(),
    "kind": attrs.enum(IMPLEMENTATIONS),
    "variants": attrs.option(attrs.list(attrs.string()), default = None),
    "module": attrs.string(),
    "tools": attrs.bool(),
    "plugins": attrs.list(attrs.tuple(attrs.string(), attrs.string(), attrs.string())),
    "sockets": attrs.list(attrs.string()),
    "deps": attrs.list(attrs.dep()),
})

# The body of hb_feature, hb_service and hb_fake.
#
# `sockets` lists the ids of what the module reads. Buck generates a `Sockets` class with one lazy
# property per socket and `Tools = Toolbox<Sockets>`, and each plugin takes `tools:`.
# Pass `sockets = []` for tools with only the logger and dispatcher. Without `sockets`
# there is no `Tools` and plugins take `init()`.
#
# Each plugin is a Swift factory or type in this module. The generated file has one function per
# socket the module fills, named after the socket, and `plugHandlers` for its intent handlers.
#
# The sources are Sources/, or Fake/ for a fake, and the module is <Folder>Feature, <Folder>Service
# or <Folder>Fake. Tests/ becomes <Folder>Tests beside the module that owns Sources/.
def _module(kind, name, plugins = [], sockets = None, state = "", srcs = None, deps = [], exported_deps = [], test_deps = [], variants = None, **kwargs):
    if variants != None and (not variants or not all(variants)):
        fail("Specify at least one variant or omit variants to register everywhere")
    conventional = srcs == None
    tools = sockets != None
    reads = sockets or []
    interfaces = {interface_of(id): True for id in reads}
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
    if tools:
        wired[wiring("Toolbox")] = True
    kwargs.setdefault("module_name", folder_name() + SUFFIX[kind] if conventional else name)
    srcs = list(module_sources(kind, srcs))
    entries = [(p.socket or "", p.intent or "", p.name) for p in plugins]
    if tools or plugins:
        _generated_rule(
            name = name + "_generated",
            state = state,
            main_actor = options().get("main_actor", False),
            module = kwargs["module_name"],
            tools = tools,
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
        plugins = entries,
        sockets = reads,
        deps = deps + wired.keys(),
    )
    if conventional and kind == "fake":
        native.alias(name = TESTS_FAKE, actual = ":" + name, visibility = own_package())
    elif conventional:
        module_tests(name, test_deps)

# A user-facing area of the app. It can read sockets, fill them and handle intents.
def hb_feature(name, **kwargs):
    _module("feature", name, **kwargs)

# Stateful code with no UI, like storage or networking. It reads and fills sockets.
def hb_service(name, **kwargs):
    _module("service", name, **kwargs)

# A stand-in for a service in tests and preview apps. Only an `hb_app` with `fakes = True` can link it.
def hb_fake(name, **kwargs):
    _module("fake", name, **kwargs)
