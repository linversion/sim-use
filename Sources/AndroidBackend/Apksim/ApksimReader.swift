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

    func describeUI(includeOffscreen: Bool, includeRaw: Bool, compactListRows: Bool) throws -> DescribeUIResult {
        let data = try run(["ctl", instance, "dump-views"])
        return try ApksimViewDump.result(from: data, includeRaw: includeRaw, options: .init(
            filterOffscreen: !includeOffscreen, compactListRows: compactListRows
        ))
    }

    func screenshot() throws -> (Data, ScreenshotImage) {
        let data = try run(["screenshot", "--instance", instance, "-"])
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

    private func run(_ arguments: [String]) throws -> Data {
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
            throw ApksimReadError.commandFailed("the read of '\(instance)' timed out after 30 seconds")
        }
        process.waitUntilExit()
        if process.terminationReason == .exit && process.terminationStatus == 3 {
            throw ApksimReadError.instanceUnavailable(instance)
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let diagnostic = String(decoding: err.finish().prefix(512), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let status = "\(process.terminationReason == .exit ? "exit" : "signal") \(process.terminationStatus)"
            throw ApksimReadError.commandFailed(diagnostic.isEmpty ? status : "\(status): \(diagnostic)")
        }
        return out.finish()
    }
}

enum ApksimReadError: LocalizedError, HintProviding {
    case instanceUnavailable(String)
    case commandFailed(String)
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case let .instanceUnavailable(instance): return "No running apksim instance named '\(instance)' in this environment."
        case let .commandFailed(reason): return "Android CLI apksim failed: \(reason)."
        case let .invalidOutput(reason): return "Could not read apksim output: \(reason)."
        }
    }

    var hint: String? {
        switch self {
        case .instanceUnavailable:
            return "Use the launcher's exact instance name and the same Android CLI home and run environment."
        case .commandFailed:
            return "Check that Android CLI is on PATH and that `ANDROID_CLI_APKSIM=1 android --no-metrics apksim -- version` works in this environment."
        case .invalidOutput:
            return "Check that the selected instance is showing its app and that the installed Android CLI apksim pack supports this output."
        }
    }
}
