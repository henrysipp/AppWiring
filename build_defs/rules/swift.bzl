SwiftModule = provider(fields = ["imports"])

def _swift_impl(ctx):
    name = ctx.attrs.module_name
    module = ctx.actions.declare_output(name + ".swiftmodule")
    archive = ctx.actions.declare_output("lib" + name + ".a")
    cmd = cmd_args(
        "/usr/bin/xcrun", "--sdk", "iphonesimulator", "swiftc",
        "-target", "arm64-apple-ios26.0-simulator", "-swift-version", "6" if ctx.attrs.swift6 else "5",
        "-parse-as-library", "-module-name", name,
        "-emit-module", "-emit-module-path", module.as_output(),
        "-emit-library", "-static", "-o", archive.as_output(),
        ctx.attrs.swift_compiler_flags,
    )
    imports = {}
    for dep in ctx.attrs.exported_deps:
        imports.update(dep[SwiftModule].imports)
    direct = dict(imports)
    for dep in ctx.attrs.deps:
        direct.update(dep[SwiftModule].imports)
    for artifact in direct:
        cmd.add("-I", cmd_args(artifact, parent = 1))
    cmd.add(ctx.attrs.srcs)
    ctx.actions.run(cmd, category = "swift_compile", local_only = True)
    imports[module] = True
    return [DefaultInfo(default_output = archive, other_outputs = [module]), SwiftModule(imports = imports)]

swift_library = rule(
    impl = _swift_impl,
    attrs = {
        "deps": attrs.list(attrs.dep(providers = [SwiftModule]), default = []),
        "exported_deps": attrs.list(attrs.dep(providers = [SwiftModule]), default = []),
        "module_name": attrs.string(),
        "srcs": attrs.list(attrs.source()),
        "swift6": attrs.bool(default = True),
        "swift_compiler_flags": attrs.list(attrs.string(), default = []),
    },
)

def _ios_tests_impl(ctx):
    package = ctx.attrs.package
    return [
        DefaultInfo(),
        ExternalRunnerTestInfo(
            type = "xctest",
            command = [
                "/usr/bin/env", "-C", package, "/usr/bin/xcodebuild", "-quiet", "test", "-scheme", ctx.attrs.scheme,
                "-destination", "platform=iOS Simulator,name=" + read_root_config("ios", "device", "iPhone 17"),
                "-derivedDataPath", ".build/DerivedData",
            ],
            run_from_project_root = True,
            use_project_relative_paths = True,
        ),
    ]

ios_tests = rule(
    impl = _ios_tests_impl,
    attrs = {
        "scheme": attrs.string(),
        "package": attrs.string(),
        "srcs": attrs.list(attrs.source()),
        "deps": attrs.list(attrs.dep()),
    },
)
