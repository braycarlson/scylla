const std = @import("std");
const partitions_module = @import("src/testing/partitions.zig");
const assert = std.debug.assert;
const Partition = partitions_module.Partition;
const partitions = partitions_module.partitions;

const Artifact = struct {
    name: []const u8,
    root: []const u8,
};

const Context = struct {
    builder: *std.Build,
    filters: []const []const u8,
    json: *std.Build.Module,
    module: *std.Build.Module,
    optimize: std.lang.Optimize,
    steps: Steps,
    target: std.Build.ResolvedTarget,
};

const Steps = struct {
    check: *std.Build.Step,
    continuous_integration: *std.Build.Step,
    example: *std.Build.Step,
    fuzz: *std.Build.Step,
    fuzz_build: *std.Build.Step,
    fuzz_smoke: *std.Build.Step,
    parity: *std.Build.Step,
    test_all: *std.Build.Step,
    test_format: *std.Build.Step,
    test_unit: *std.Build.Step,
};

const artifact_example: Artifact = .{ .name = "parse", .root = "examples/parse.zig" };
const artifact_fuzz: Artifact = .{ .name = "fuzz", .root = "src/fuzz_tests.zig" };
const artifact_parity: Artifact = .{ .name = "parity", .root = "src/parity.zig" };
const artifact_probe: Artifact = .{ .name = "guard_probe", .root = "src/guard_probe.zig" };
const dependency_options: struct {} = .{};
const format_paths = [_][]const u8{ "build.zig", "examples", "src" };
const module_root = "src/scylla.zig";
const unit_tests_root = "src/unit_tests.zig";

const supported_targets = [_]std.Target.Query{
    .{ .cpu_arch = .x86_64, .os_tag = .linux },
    .{ .cpu_arch = .x86_64, .os_tag = .windows },
};

comptime {
    assert(format_paths.len == 3);
    assert(partitions.len > 0);
    assert(supported_targets.len == 2);
}

pub fn build(builder: *std.Build) void {
    assert(builder.graph.host.result.ptrBitWidth() == 64);

    const filters = builder.option(
        []const []const u8,
        "test-filter",
        "Skip tests that do not match any filter",
    ) orelse &.{};

    const json = builder.dependency("json", dependency_options).module("json");

    const module = builder.addModule("scylla", .{
        .root_source_file = builder.path(module_root),
        .imports = &.{.{ .name = "json", .module = json }},
    });

    const context = Context{
        .builder = builder,
        .filters = filters,
        .json = json,
        .module = module,
        .optimize = builder.standardOptimizeOption(.{ .preferred_optimize_mode = null }),
        .steps = steps_declare(builder),
        .target = builder.standardTargetOptions(.{ .whitelist = null, .default_target = .{} }),
    };

    add_check(&context);
    add_example(&context);
    add_format(&context);
    add_fuzz(&context);
    add_parity(&context);
    add_unit_tests(&context);

    context.steps.continuous_integration.dependOn(context.steps.check);
    context.steps.continuous_integration.dependOn(context.steps.example);
    context.steps.continuous_integration.dependOn(context.steps.fuzz_smoke);
    context.steps.continuous_integration.dependOn(context.steps.parity);
    context.steps.continuous_integration.dependOn(context.steps.test_all);
}

fn steps_declare(builder: *std.Build) Steps {
    assert(builder.graph.host.result.ptrBitWidth() == 64);

    const result = Steps{
        .check = builder.step("check", "Compile every artifact for Linux and Windows"),
        .continuous_integration = builder.step("ci", "Run every check, test, and fuzz smoke"),
        .example = builder.step("example", "Build and run the example against the module"),
        .fuzz = builder.step("fuzz", "Run a fuzzer: zig build fuzz -- <fuzzer> [seed]"),
        .fuzz_build = builder.step("fuzz:build", "Compile the fuzzers without running them"),
        .fuzz_smoke = builder.step("fuzz:smoke", "Run every fuzzer briefly with a fixed seed"),
        .parity = builder.step("parity", "Build the parity dumper"),
        .test_all = builder.step("test", "Run every test suite and the format check"),
        .test_format = builder.step("test:fmt", "Check that every source file is formatted"),
        .test_unit = builder.step("test:unit", "Run the unit tests and the tidy check"),
    };

    assert(result.check != result.test_all);
    assert(result.fuzz != result.fuzz_smoke);

    return result;
}

fn executable(
    context: *const Context,
    target: std.Build.ResolvedTarget,
    artifact: *const Artifact,
) *std.Build.Step.Compile {
    assert(target.result.ptrBitWidth() == 64);
    assert(artifact.name.len > 0);
    assert(std.mem.startsWith(u8, artifact.root, "src/"));

    return context.builder.addExecutable(.{
        .name = artifact.name,
        .root_module = context.builder.createModule(.{
            .root_source_file = context.builder.path(artifact.root),
            .target = target,
            .optimize = .safe,
            .omit_frame_pointer = false,
        }),
    });
}

fn example(context: *const Context, target: std.Build.ResolvedTarget) *std.Build.Step.Compile {
    assert(target.result.ptrBitWidth() == 64);
    assert(std.mem.startsWith(u8, artifact_example.root, "examples/"));

    return context.builder.addExecutable(.{
        .name = artifact_example.name,
        .root_module = context.builder.createModule(.{
            .root_source_file = context.builder.path(artifact_example.root),
            .target = target,
            .optimize = context.optimize,
            .imports = &.{.{ .name = "scylla", .module = context.module }},
        }),
    });
}

fn unit_tests(
    context: *const Context,
    target: std.Build.ResolvedTarget,
    partition: *const Partition,
) *std.Build.Step.Compile {
    assert(target.result.ptrBitWidth() == 64);
    assert(partition.name.len > 0);
    assert(unit_tests_root.len > 0);

    return context.builder.addTest(.{
        .name = partition.name,
        .root_module = context.builder.createModule(.{
            .root_source_file = context.builder.path(unit_tests_root),
            .target = target,
            .optimize = context.optimize,
            .imports = &.{.{ .name = "json", .module = context.json }},
        }),
        .filters = partition.filters,
    });
}

fn add_check(context: *const Context) void {
    assert(supported_targets.len > 0);
    assert(context.steps.check != context.steps.test_all);

    const artifacts = [_]*const Artifact{ &artifact_fuzz, &artifact_parity, &artifact_probe };
    const complete: Partition = .{ .filters = context.filters, .name = "unit_tests" };

    for (supported_targets) |query| {
        const resolved = context.builder.resolveTargetQuery(query);

        for (artifacts) |artifact| {
            context.steps.check.dependOn(&executable(context, resolved, artifact).step);
        }

        context.steps.check.dependOn(&example(context, resolved).step);
        context.steps.check.dependOn(&unit_tests(context, resolved, &complete).step);
    }
}

fn add_example(context: *const Context) void {
    assert(context.steps.example != context.steps.check);
    assert(artifact_example.root.len > 0);

    const run = context.builder.addRunArtifact(example(context, context.target));

    context.steps.example.dependOn(&run.step);
}

fn add_format(context: *const Context) void {
    assert(format_paths.len > 0);
    assert(context.steps.test_format != context.steps.test_all);

    const format = context.builder.addFmt(.{
        .paths = context.builder.pathList(&format_paths),
        .check = true,
    });

    context.steps.test_format.dependOn(&format.step);
    context.steps.test_all.dependOn(&format.step);
}

fn add_fuzz(context: *const Context) void {
    assert(context.steps.fuzz != context.steps.fuzz_smoke);
    assert(artifact_fuzz.root.len > 0);

    const fuzz = executable(context, context.target, &artifact_fuzz);
    const fuzz_run = context.builder.addRunArtifact(fuzz);
    const fuzz_smoke = context.builder.addRunArtifact(fuzz);

    const fuzz_install = context.builder.addInstallArtifact(fuzz, .{
        .dest_dir = .default,
        .pdb_dir = .default,
        .compiler_rt_dyn_lib_dir = .default,
        .h_dir = .default,
        .implib_dir = .default,
        .dylib_symlinks = null,
        .dest_sub_path = null,
    });

    fuzz_run.addPassthruArgs();
    fuzz_smoke.addArg("smoke");

    context.steps.fuzz.dependOn(&fuzz_run.step);
    context.steps.fuzz_build.dependOn(&fuzz_install.step);
    context.steps.fuzz_smoke.dependOn(&fuzz_smoke.step);
}

fn add_parity(context: *const Context) void {
    assert(context.steps.parity != context.steps.check);
    assert(artifact_parity.root.len > 0);

    const parity = executable(context, context.target, &artifact_parity);

    const parity_install = context.builder.addInstallArtifact(parity, .{
        .dest_dir = .default,
        .pdb_dir = .default,
        .compiler_rt_dyn_lib_dir = .default,
        .h_dir = .default,
        .implib_dir = .default,
        .dylib_symlinks = null,
        .dest_sub_path = null,
    });

    context.steps.parity.dependOn(&parity_install.step);
}

fn add_partition(
    context: *const Context,
    partition: *const Partition,
    probe: *std.Build.Step,
) void {
    assert(partition.name.len > 0);
    assert(probe != context.steps.test_unit);

    const suite = unit_tests(context, context.target, partition);
    const run = context.builder.addRunArtifact(suite);

    run.setCwd(context.builder.path("."));
    run.step.dependOn(probe);
    run.has_side_effects = true;

    context.steps.test_unit.dependOn(&run.step);
    context.steps.test_all.dependOn(&run.step);
}

fn add_unit_tests(context: *const Context) void {
    assert(context.steps.test_unit != context.steps.test_all);
    assert(partitions.len > 0);

    const probe = executable(context, context.target, &artifact_probe);

    const probe_install = context.builder.addInstallArtifact(probe, .{
        .dest_dir = .default,
        .pdb_dir = .default,
        .compiler_rt_dyn_lib_dir = .default,
        .h_dir = .default,
        .implib_dir = .default,
        .dylib_symlinks = null,
        .dest_sub_path = null,
    });

    if (context.filters.len > 0) {
        const selection: Partition = .{ .filters = context.filters, .name = "unit_tests" };

        add_partition(context, &selection, &probe_install.step);
    } else {
        for (partitions) |partition| {
            const selection: Partition = .{
                .filters = partition.filters,
                .name = context.builder.fmt("tests_{s}", .{partition.name}),
            };

            add_partition(context, &selection, &probe_install.step);
        }
    }
}
