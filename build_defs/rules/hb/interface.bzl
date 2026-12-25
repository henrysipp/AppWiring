load(":common.bzl", "GraphInfo", "ModuleInfo", "check_deps", "collect", "folder_name", "lower_first", "module_sources", "module_tests", "own_package", "swift_library")

# Exactly one plugin fills the socket.
def single(protocol, value = False):
    return struct(protocol = protocol if value else "any " + protocol, many = False)

# Every plugin is collected into an array.
def many(protocol, property_name = None, value = False, late = False):
    return struct(protocol = protocol if value else "any " + protocol, many = True, property_name = property_name, unique = value, late = late)

def _interface(ctx):
    check_deps(ctx, "interface")
    # Intents from the interfaces this one depends on still need handlers.
    defined, sockets, plugins, intents = collect(ctx.attrs.deps)
    defined.update({json.decode(s)["id"]: json.decode(s) for s in ctx.attrs.sockets})
    for encoded in ctx.attrs.intents:
        intent = json.decode(encoded)
        intent["variants"] = ctx.attrs.variants
        intents[intent["id"]] = intent
    return ctx.attrs.implementation.providers + [
        GraphInfo(defined = defined, sockets = sockets, plugins = plugins, intents = intents),
        ModuleInfo(kind = "interface", reader = None),
    ]

_interface_rule = rule(impl = _interface, attrs = {
    "implementation": attrs.dep(),
    "sockets": attrs.list(attrs.string()),
    "intents": attrs.list(attrs.string()),
    "variants": attrs.option(attrs.list(attrs.string()), default = None),
    "deps": attrs.list(attrs.dep()),
})

# Generate Sendable intent types in the interface that declares them.
def _intent_source(ctx):
    lines = ["import " + module for module in ctx.attrs.imports]
    if lines:
        lines.append("")
    for name, fields in ctx.attrs.intents.items():
        params = [key + ": " + typ for key, typ in fields.items()]
        lines.append("public struct " + name + ": Sendable {")
        lines.extend(["    public let " + param for param in params])
        lines.append("    public init(" + ", ".join(params) + ") {")
        lines.extend(["        self." + key + " = " + key for key in fields])
        lines.extend(["    }", "}", ""])
    return [DefaultInfo(default_output = ctx.actions.write("Intents.swift", "\n".join(lines)))]

_intent_rule = rule(impl = _intent_source, attrs = {
    "imports": attrs.list(attrs.string()),
    "intents": attrs.dict(attrs.string(), attrs.dict(attrs.string(), attrs.string())),
})

# Sockets and intents always live on :interface. A package may also expose a
# separate type-only API so protocol consumers needn't load the entire client.
def hb_interface(
        srcs = None,
        sockets = {},
        intents = {},
        screens = False,
        intent_imports = [],
        intent_variants = None,
        module_name = None,
        deps = [],
        name = "interface",
        visibility = ["PUBLIC"],
        **kwargs):
    if intent_variants != None and (not intents or not intent_variants or not all(intent_variants)):
        fail("intent_variants needs declared intents and at least one variant")
    package = "//" + package_name()
    if name != "interface" and (sockets or intents):
        fail("Declare sockets and intents on :interface")
    module = module_name or folder_name() + "Interface"
    for id in sockets.keys() + intents.keys():
        if not id.startswith(package + ":"):
            fail("{} is not defined in {}".format(id, package))
    conventional = srcs == None
    srcs = module_sources("interface", srcs)
    types = {}
    generated = {}
    for id, value in intents.items():
        if type(value) == "string":
            types[id] = value
        else:
            types[id] = id.split(":")[1] + "Intent"
            generated[types[id]] = value
    if generated:
        _intent_rule(name = "intents", intents = generated, imports = intent_imports)
        srcs = srcs + [":intents"]
    swift_library(
        name = name + "_swift",
        module_name = module,
        srcs = srcs,
        exported_deps = deps,
        visibility = own_package(),
        **kwargs
    )
    _interface_rule(
        name = name,
        implementation = ":" + name + "_swift",
        deps = deps,
        visibility = visibility,
        sockets = [json.encode({
            "id": id,
            "name": id.split(":")[1],
            "late": s.many and s.late,
            "unique": s.many and s.unique,
            "prop": (s.many and s.property_name) or lower_first(id.split(":")[1]) + ("s" if s.many else ""),
            "protocol": s.protocol,
            "module": module,
            "many": s.many,
        }) for id, s in sockets.items()],
        intents = [json.encode({"id": id, "name": id.split(":")[1], "type": t, "screen": screens, "module": module}) for id, t in types.items()],
        variants = intent_variants,
    )
    if conventional and not native.glob(["Sources/**/*.swift"]):
        module_tests(name, [])
