load(":common.bzl", "GraphInfo", "ModuleInfo", "check_deps", "collect", "folder_name", "lower_first", "module_sources", "own_package", "swift_library")

# Exactly one plugin fills the socket.
def single(protocol):
    return struct(protocol = protocol, many = False)

# Every plugin is collected into an array.
def many(protocol):
    return struct(protocol = protocol, many = True)

def _interface(ctx):
    check_deps(ctx, "interface")
    # Intents from the interfaces this one depends on still need handlers.
    defined, sockets, plugins, intents = collect(ctx.attrs.deps)
    defined.update({json.decode(s)["id"]: json.decode(s) for s in ctx.attrs.sockets})
    intents.update({json.decode(i)["id"]: json.decode(i) for i in ctx.attrs.intents})
    return ctx.attrs.implementation.providers + [
        GraphInfo(defined = defined, sockets = sockets, plugins = plugins, intents = intents),
        ModuleInfo(kind = "interface"),
    ]

_interface_rule = rule(impl = _interface, attrs = {
    "implementation": attrs.dep(),
    "sockets": attrs.list(attrs.string()),
    "intents": attrs.list(attrs.string()),
    "deps": attrs.list(attrs.dep()),
})

# The package's Interface/ folder as one module, <Folder>Interface. `sockets` maps each socket
# id to `single` or `many` of its protocol, and `intents` maps each intent id to its struct.
# An app that links it needs a handler for each intent.
def hb_interface(sockets = {}, intents = {}, srcs = None, module_name = None, deps = [], swift6 = True):
    package = "//" + package_name()
    module = module_name or folder_name() + "Interface"
    for id in sockets.keys() + intents.keys():
        if not id.startswith(package + ":"):
            fail("{} is not defined in {}".format(id, package))
    swift_library(
        name = "interface_swift",
        module_name = module,
        srcs = module_sources("interface", srcs),
        exported_deps = deps,
        visibility = own_package(),
        swift6 = swift6,
    )
    _interface_rule(
        name = "interface",
        implementation = ":interface_swift",
        deps = deps,
        visibility = ["PUBLIC"],
        sockets = [json.encode({
            "id": id,
            "name": id.split(":")[1],
            "prop": lower_first(id.split(":")[1]) + ("s" if s.many else ""),
            "protocol": s.protocol,
            "module": module,
            "many": s.many,
        }) for id, s in sockets.items()],
        intents = [json.encode({"id": id, "name": id.split(":")[1], "type": t, "module": module}) for id, t in intents.items()],
    )
