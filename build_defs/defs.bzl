SwiftModule = provider(fields = ["module"])

def _swift_impl(ctx):
    name = ctx.attrs.module_name
    module = ctx.actions.declare_output(name + ".swiftmodule")
    archive = ctx.actions.declare_output("lib" + name + ".a")
    cmd = cmd_args(
        "/usr/bin/xcrun", "--sdk", "iphonesimulator", "swiftc",
        "-target", "arm64-apple-ios26.0-simulator", "-swift-version", "6",
        "-parse-as-library", "-module-name", name,
        "-emit-module", "-emit-module-path", module.as_output(),
        "-emit-library", "-static", "-o", archive.as_output(),
    )
    for dep in ctx.attrs.exported_deps:
        cmd.add("-I", cmd_args(dep[SwiftModule].module, parent = 1))
    cmd.add(ctx.attrs.srcs)
    ctx.actions.run(cmd, category = "swift_compile", local_only = True)
    return [DefaultInfo(default_output = archive, other_outputs = [module]), SwiftModule(module = module)]

_swift_library = rule(
    impl = _swift_impl,
    attrs = {
        "exported_deps": attrs.list(attrs.dep(providers = [SwiftModule])),
        "module_name": attrs.string(),
        "srcs": attrs.list(attrs.source()),
    },
)

def swift_library(name, module_name = None, exported_deps = []):
    _swift_library(
        name = name,
        module_name = module_name or name,
        srcs = glob(["Sources/**/*.swift"]),
        exported_deps = exported_deps,
        visibility = ["PUBLIC"],
    )

def _ios_tests_impl(ctx):
    return [
        DefaultInfo(),
        ExternalRunnerTestInfo(
            type = "xctest",
            command = [
                "/usr/bin/xcodebuild", "-quiet", "test", "-scheme", ctx.attrs.scheme,
                "-destination", "platform=iOS Simulator,name=" + read_root_config("ios", "device", "iPhone 17"),
                "-derivedDataPath", "DerivedData",
            ],
            run_from_project_root = True,
            use_project_relative_paths = True,
        ),
    ]

ios_tests = rule(
    impl = _ios_tests_impl,
    attrs = {
        "scheme": attrs.string(),
        "srcs": attrs.list(attrs.source()),
        "deps": attrs.list(attrs.dep()),
    },
)
