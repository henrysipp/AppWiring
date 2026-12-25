load(":common.bzl", "ModuleInfo", "check_deps", "folder_name", "module_sources", "module_tests", "own_package", "swift_library")

def _plain(ctx):
    check_deps(ctx, "library")
    return ctx.attrs.implementation.providers + [ModuleInfo(kind = "library", reader = None)]

_plain_rule = rule(impl = _plain, attrs = {
    "implementation": attrs.dep(),
    "deps": attrs.list(attrs.dep()),
})

# Plain code that anything can import. It reads no sockets, offers no plugins and can only
# depend on other libraries. Its sources are Sources/ and its module is named after the folder.
def hb_library(name, srcs = None, shared_srcs = [], module_name = None, deps = [], exported_deps = [], test_deps = [], visibility = ["PUBLIC"], **kwargs):
    module = module_name or (folder_name() if srcs == None else name)
    swift_library(
        name = name + "_swift",
        module_name = module,
        srcs = module_sources("library", srcs) + shared_srcs,
        deps = deps,
        exported_deps = exported_deps,
        visibility = own_package(),
        **kwargs
    )
    if srcs == None:
        module_tests(name, test_deps)
    _plain_rule(name = name, implementation = ":" + name + "_swift", deps = deps + exported_deps, visibility = visibility)
