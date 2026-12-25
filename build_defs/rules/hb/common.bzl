load("//build_defs/rules:swift.bzl", "ios_tests", _standalone_library = "swift_library")

# An app's PACKAGE describes its runtime and module layout. The standalone
# AppWiring export also works without a native Apple toolchain.
def options():
    return read_package_value("hb.options") or {}

def wiring(module):
    return options().get("wiring", "//Modules/Wiring") + "/" + module + ":" + module

def linkers():
    return options().get("linkers", ["//Apps/...", "//Examples/...", "//:"])

# What an app can learn from a dependency: the sockets and intents its interfaces define,
# the sockets its libraries read or fill, and the plugins they offer.
GraphInfo = provider(fields = ["defined", "sockets", "plugins", "intents"])

# Which macro made a target: library, interface, feature, service or fake.
ModuleInfo = provider(fields = ["kind", "reader"])

SESSION_SOCKET = "SESSION_SOCKET"

IMPLEMENTATIONS = ["feature", "service", "fake"]

# What each kind of module cannot depend on directly. Implementations reach each other
# through sockets and intents, and a library stays below everything else.
FORBIDDEN = {
    "library": ["interface"] + IMPLEMENTATIONS,
    "interface": IMPLEMENTATIONS,
    "feature": IMPLEMENTATIONS,
    "service": IMPLEMENTATIONS,
    "fake": IMPLEMENTATIONS,
}

# Where each kind of module keeps its Swift files, and what its module name ends in.
FOLDER = {"library": "Sources", "interface": "Interface", "feature": "Sources", "service": "Sources", "fake": "Fake"}
SUFFIX = {"library": "", "interface": "Interface", "feature": "Feature", "service": "Service", "fake": "Fake"}

# All a package under //Modules can contain.
LAYOUT = ["Interface", "Sources", "Fake", "Tests", "Resources"]
FILES = ["BUCK", "sockets.bzl"]

# The package's fake under a fixed name, for its tests.
TESTS_FAKE = "tests_fake"

def folder_name():
    folder = package_name().split("/")[-1]
    return "".join([word[:1].upper() + word[1:] for word in folder.split("_")])

# A module's sources are its kind's folder. Only a package outside //Modules can pass `srcs`.
def module_sources(kind, srcs):
    folder = FOLDER[kind]
    package = "//" + package_name()
    if not package.startswith(options().get("modules", "//Modules/")):
        return native.glob([folder + "/**/*.swift"]) if srcs == None else srcs
    if srcs != None:
        fail("{} cannot pass srcs. An hb_{} is the Swift files in {}/".format(package, kind, folder))
    stray = native.glob(["**/*"], exclude = [f + "/**" for f in LAYOUT] + FILES + ["**/.*"])
    if stray:
        fail("{} has {} outside {}".format(package, stray[0], ", ".join([f + "/" for f in LAYOUT] + FILES)))
    found = native.glob([folder + "/**/*.swift"])
    if not found:
        fail("{} has an hb_{} and no Swift files in {}/".format(package, kind, folder))
    return found

# Tests/ as <Folder>Tests, linked against everything the package defines.
def module_tests(name, test_deps, generated = []):
    srcs = native.glob(["Tests/**/*.swift"])
    if not srcs:
        return
    srcs += generated
    deps = [":" + name] + test_deps
    if name != "interface" and native.glob(["Interface/**/*.swift"]):
        deps.append(":interface")
    if native.glob(["Fake/**/*.swift"]):
        deps.append(":" + TESTS_FAKE)
    if not options():
        ios_tests(package = "." if get_cell_name() == "root" else "libraries/wiring", scheme = "AppWiring-Package", name = folder_name() + "Tests", srcs = srcs, deps = deps)
        return
    swift_library(
        name = folder_name() + "Tests",
        srcs = srcs,
        deps = deps,
        link_whole = True,
        visibility = linkers(),
    )

def own_package():
    return ["//{}:".format(package_name())]

def check_deps(ctx, kind):
    for dep in ctx.attrs.deps:
        info = dep.get(ModuleInfo)
        if info and info.kind in FORBIDDEN[kind]:
            fail("{} ({}) cannot depend on {} ({})".format(ctx.label.raw_target(), kind, dep.label.raw_target(), info.kind))
        hidden = dep.label.name.endswith("_swift") or dep.label.name.endswith("_generated")
        if not info and hidden and dep.label.package == ctx.label.package:
            fail("{} cannot depend on {}, which is part of another module".format(ctx.label.raw_target(), dep.label.raw_target()))

def lower_first(name):
    return name[:1].lower() + name[1:]

def swift_library(name, swift_compiler_flags = [], swift6 = True, **kwargs):
    if not options():
        _standalone_library(name = name, swift6 = swift6, swift_compiler_flags = swift_compiler_flags, **kwargs)
        return
    kwargs.setdefault("module_name", name)
    if options().get("macros"):
        kwargs.setdefault("swift_macro_deps", options()["macros"])
    native.apple_library(
        name = name,
        preferred_linkage = "static",
        swift_version = "6" if swift6 else "5",
        swift_compiler_flags = options().get("flags", []) + swift_compiler_flags,
        **kwargs
    )

def collect(deps):
    defined = {}
    sockets = {}
    plugins = {}
    intents = {}
    for dep in deps:
        info = dep.get(GraphInfo)
        if info:
            defined.update(info.defined)
            sockets.update(info.sockets)
            plugins.update(info.plugins)
            intents.update(info.intents)
    return defined, sockets, plugins, intents

# A socket or intent id is "<package>:<Name>", a constant in the package's sockets.bzl.
# The package's interface target says what Swift type it is.
def interface_of(id):
    return id.split(":")[0] + ":interface"

def find(known, id):
    if id not in known:
        fail("{} is not defined by {}".format(id, interface_of(id)))
    return known[id]

def swift_type(socket):
    typ = socket["protocol"]
    return "[" + typ + "]" if socket["many"] else typ
