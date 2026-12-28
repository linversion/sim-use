// SPDX-License-Identifier: Apache-2.0
import Foundation
import SimUseCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct ApksimReader {
    let instance: String

    static func isInstanceName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && name != "." && name != ".."
            && name.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    || [45, 46, 95].contains($0)
            }
    }

    func describeUI(
        includeOffscreen: Bool, includeRaw: Bool, compactListRows: Bool, clipForInput: Bool = false
    ) throws -> DescribeUIResult {
        let data = try Self.run(["ctl", instance, "dump-views"], instance: instance)
        return try ApksimViewDump.result(
            from: data, includeRaw: includeRaw,
            options: .init(filterOffscreen: !includeOffscreen, compactListRows: compactListRows), clipForInput: clipForInput
        )
    }

    func screenshot() throws -> (Data, ScreenshotImage) {
        let data = try Self.run(["screenshot", "--instance", instance, "-"], instance: instance)
        return (data, try Self.screenshotImage(data))
    }

    static func screenshotImage(_ data: Data) throws -> ScreenshotImage {
        // Reject a partial or empty capture before replacing the caller's file.
        guard data.count >= 45, data.dropFirst(8).prefix(8).elementsEqual([0, 0, 0, 13, 73, 72, 68, 82]),
              data.suffix(12).elementsEqual([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]),
              let image = ScreenshotImage(png: data, matchesUI: true), image.width > 0, image.height > 0 else {
            throw ApksimReadError.invalidOutput("screenshot did not return a complete PNG")
        }
        return image
    }

    func input(_ arguments: [String]) throws {
        _ = try Self.run(["input", "--instance", instance] + arguments, instance: instance, input: true)
    }

    func inputText(_ text: String) throws {
        let state = try Self.run(["input", "--instance", instance, "ime"], instance: instance)
        struct IMEState: Decodable { let editorInputType: String }
        guard let ime = try? JSONDecoder().decode(IMEState.self, from: state),
              ime.editorInputType.hasPrefix("0x"), let inputType = UInt32(ime.editorInputType.dropFirst(2), radix: 16) else {
            throw ApksimReadError.invalidOutput("no supported IME editor state was returned")
        }
        guard inputType != 0 else { throw ApksimReadError.noEditor(instance) }

        // ctl accepts a JSON string so leading whitespace, quotes and newlines survive its command parser.
        let encoded = try JSONEncoder().encode(text)
        let command = "input text " + String(decoding: encoded, as: UTF8.self)
        let response = try Self.run(["ctl", instance, command], instance: instance, input: true)
        try Self.confirmTextCommit(response, instance: instance)
    }

    static func confirmTextCommit(_ data: Data, instance: String) throws {
        let reply = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // If focus changed since preflight, the runtime can report success for fallback key events.
        guard reply.hasPrefix("commitText "), reply.hasSuffix(") ok"),
              !reply.hasSuffix(", no editor: text becomes key events) ok") else {
            throw ApksimReadError.inputUnconfirmed(instance, "did not confirm an IME commit to an editor")
        }
    }

    static func runningInstances() throws -> [String] {
        try runningInstances(from: run(["instances"], instance: nil))
    }

    static func runningInstances(from data: Data) throws -> [String] {
        guard let listing = String(data: data, encoding: .utf8) else {
            throw ApksimReadError.invalidOutput("instances did not return UTF-8")
        }
        var names = Set<String>()
        for line in listing.split(whereSeparator: \.isNewline) {
            let columns = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard columns.count == 3, columns[2].hasSuffix("  running") else { continue }
            let name = String(columns[0])
            let path = columns[2].dropLast("  running".count).trimmingCharacters(in: .whitespaces)
            // The listing has no JSON mode, and the directory field can contain spaces.
            guard isInstanceName(name), path.hasSuffix("/\(name)") else {
                throw ApksimReadError.invalidOutput("instances returned an unrecognized running row")
            }
            names.insert(name)
        }
        return names.sorted()
    }

    private static func run(_ arguments: [String], instance: String?, input: Bool = false) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["android", "--no-metrics", "apksim", "--"] + arguments
        var env = ProcessInfo.processInfo.environment
        env["ANDROID_CLI_APKSIM"] = "1"
        process.environment = env
        process.standardInput = FileHandle.nullDevice

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let out = StreamCollector(pipe: stdout)
        let err = StreamCollector(pipe: stderr)
        defer { out.finish(); err.finish() }

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            throw ApksimReadError.commandFailed("could not launch Android CLI: \(error.localizedDescription)")
        }
        if exited.wait(timeout: .now() + 30) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 0.5) == .timedOut, process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
            if input, let instance { throw ApksimReadError.inputUnconfirmed(instance, "timed out after 30 seconds") }
            throw ApksimReadError.commandFailed("the request timed out after 30 seconds")
        }
        process.waitUntilExit()
        if let instance, process.terminationReason == .exit && process.terminationStatus == 3 {
            throw ApksimReadError.instanceUnavailable(instance)
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let status = "\(process.terminationReason == .exit ? "exit" : "signal") \(process.terminationStatus)"
            // Input diagnostics from Android CLI can contain the typed text.
            if input, let instance { throw ApksimReadError.inputUnconfirmed(instance, status) }
            let diagnostic = String(decoding: err.finish().prefix(512), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw ApksimReadError.commandFailed(diagnostic.isEmpty ? status : "\(status): \(diagnostic)")
        }
        return out.finish()
    }
}

enum ApksimReadError: LocalizedError, HintProviding, CodeProviding {
    case instanceUnavailable(String)
    case commandFailed(String)
    case invalidOutput(String)
    case noEditor(String)
    case inputUnconfirmed(String, String)

    var code: String {
        switch self {
        case .instanceUnavailable: return "instance_unavailable"
        case .commandFailed: return "apksim_command_failed"
        case .invalidOutput: return "apksim_invalid_output"
        case .noEditor: return "no_focused_editor"
        case .inputUnconfirmed: return "outcome_unknown"
        }
    }

    var errorDescription: String? {
        switch self {
        case let .instanceUnavailable(instance): return "No running apksim instance named '\(instance)' in this environment."
        case let .commandFailed(reason): return "Android CLI apksim failed: \(reason)."
        case let .invalidOutput(reason): return "Could not read apksim output: \(reason)."
        case let .noEditor(instance): return "No IME editor is focused on '\(instance)'. No text was sent."
        case let .inputUnconfirmed(instance, status): return "Input outcome on '\(instance)' is unknown: Android CLI \(status)."
        }
    }

    var hint: String? {
        switch self {
        case .instanceUnavailable:
            return "Run `sim-use apksim instances` in the launcher's environment and pass a live instance name."
        case .commandFailed:
            return "Check that Android CLI is on PATH and that `ANDROID_CLI_APKSIM=1 android --no-metrics apksim -- version` works in this environment."
        case .invalidOutput:
            return "Check that the selected instance is showing its app and that the installed Android CLI apksim pack supports this output."
        case let .noEditor(instance):
            return "Use `sim-use apksim ui --instance \(instance)` to find an editor, then tap it before typing."
        case let .inputUnconfirmed(instance, _):
            return "Run `sim-use apksim ui --instance \(instance)` before sending the input again."
        }
    }
}
