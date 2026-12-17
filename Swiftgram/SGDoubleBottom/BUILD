load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library", "swift_test")

swift_library(
    name = "SGDoubleBottom",
    module_name = "SGDoubleBottom",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
    ],
    visibility = [
        "//visibility:public",
    ],
)

swift_test(
    name = "SGDoubleBottomTests",
    srcs = glob([
        "Tests/**/*.swift",
    ]),
    deps = [
        ":SGDoubleBottom",
    ],
)
