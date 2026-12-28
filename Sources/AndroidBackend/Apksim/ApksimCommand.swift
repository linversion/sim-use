// SPDX-License-Identifier: Apache-2.0
import ArgumentParser
import Foundation
import SimUseCore

package struct ApksimCommand: ParsableCommand {
    package static let configuration = CommandConfiguration(
        commandName: "apksim",
        abstract: "Read a running Android CLI apksim instance without ADB.",
        subcommands: [DescribeUI.self, Screenshot.self]
    )

    package init() {}

    struct Target: ParsableArguments {
        @Option(help: "Exact apksim instance name from the launcher (not an ADB serial).")
        var instance: String

        func validate() throws {
            guard !instance.isEmpty, !instance.hasPrefix("-"),
                  instance != ".", instance != "..",
                  instance.utf8.allSatisfy({
                      (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                          || [45, 46, 95].contains($0)
                  }) else {
                throw ValidationError("Pass the exact apksim instance name using letters, digits, dots, underscores or hyphens, not an ADB serial.")
            }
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
