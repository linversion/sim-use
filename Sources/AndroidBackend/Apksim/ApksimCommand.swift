// SPDX-License-Identifier: Apache-2.0
import ArgumentParser
import Foundation
import SimUseCore

package struct ApksimCommand: ParsableCommand {
    package static let configuration = CommandConfiguration(
        commandName: "apksim",
        abstract: "Read and operate a running Android CLI apksim instance without ADB.",
        subcommands: [DescribeUI.self, Screenshot.self, Tap.self, TypeText.self, Swipe.self, Instances.self]
    )

    package init() {}

    struct Target: ParsableArguments {
        @Option(help: "Exact apksim instance name from the launcher (not an ADB serial).")
        var instance: String

        func validate() throws {
            guard ApksimReader.isInstanceName(instance) else {
                throw ValidationError("Pass the exact apksim instance name using letters, digits, dots, underscores or hyphens, not an ADB serial.")
            }
        }
    }

    struct Instances: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "instances",
            abstract: "List live instance names, including CapDroid apps in the current apksim runtime root."
        )

        @Flag(name: .customLong("json"), help: "Emit the live instance names in the JSON envelope.")
        var jsonOutput = false

        struct ExecutionResult: Codable {
            let instances: [String]
        }

        func execute() async throws -> ExecutionResult {
            .init(instances: try ApksimReader.runningInstances())
        }

        func format(_ result: ExecutionResult) -> CommandOutput {
            guard !result.instances.isEmpty else { return .init(stderr: "No running apksim instances in this runtime root.\n") }
            return .raw(result.instances.joined(separator: "\n") + "\n")
        }
    }

    struct DescribeUI: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "describe-ui",
            abstract: "Describe the apksim instance's app views.",
            aliases: ["ui"]
        )

        @OptionGroup var target: Target

        @Flag(name: .customLong("json"), help: "Emit the unified UI JSON envelope.")
        var jsonOutput = false

        @Flag(help: "With --json, omit the normalized Android view tree from data.raw.")
        var noRaw = false

        @Flag(help: "Include visible views whose bounds fall outside the screen.")
        var includeOffscreen = false

        func execute() async throws -> DescribeUIResult {
            try ApksimReader(instance: target.instance).describeUI(
                includeOffscreen: includeOffscreen, includeRaw: jsonOutput && !noRaw,
                compactListRows: !jsonOutput
            )
        }

        func format(_ result: DescribeUIResult) -> CommandOutput { .raw(result.outline) }
    }

    struct Screenshot: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "screenshot",
            abstract: "Capture a native PNG from the apksim instance."
        )

        @OptionGroup var target: Target
        @Option(help: "Output path (default: ./screenshot.png); '-' writes raw PNG to stdout.")
        var output = "screenshot.png"
        @OptionGroup var options: ScreenshotOptions
        @Flag(name: .customLong("json"), help: "Emit the unified screenshot JSON envelope.")
        var jsonOutput = false

        func validate() throws {
            if jsonOutput && output == "-" {
                throw ValidationError("--json cannot be combined with --output -. Pass a file path or drop --json.")
            }
        }

        func execute() async throws -> AndroidScreenshotCommand.ExecutionResult {
            let (png, image) = try ApksimReader(instance: target.instance).screenshot()
            if output == "-" {
                OutputStreamWriter.write(png)
                return .init(path: "-")
            }
            let url = OutputFilePath.resolve(output: output) { "screenshot.png" }
            do {
                try OutputFilePath.createParentDirectory(for: url)
                try png.write(to: url, options: .atomic)
            } catch {
                throw CLIError(errorDescription: "Could not write the apksim screenshot: \(error.localizedDescription). Pass a writable path with --output.")
            }
            return .init(path: url.path, image: image)
        }

        func format(_ result: AndroidScreenshotCommand.ExecutionResult) -> CommandOutput {
            result.path == "-" ? .empty : CommandOutput(stderr: "wrote screenshot to \(result.path)\n")
        }
    }
}
