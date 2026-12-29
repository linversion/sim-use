// SPDX-License-Identifier: Apache-2.0
import ArgumentParser
import Foundation
import SimUseCore

extension ApksimCommand {
    struct Tap: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "tap", abstract: "Tap a point or a visible element in an apksim instance."
        )

        @OptionGroup var target: Target
        @OptionGroup var targeting: TapTargetingOptions
        @Flag(name: .customLong("json"), help: "Emit the shared tap result envelope.")
        var jsonOutput = false

        func validate() throws {
            if !targeting.hasExplicitCoordinates, targeting.elementID == nil, targeting.elementLabel == nil,
               targeting.elementValue == nil, targeting.labelContains == nil, targeting.labelRegex == nil {
                throw ValidationError("Use --point x,y, -x/-y, or a named element selector such as --id or --label.")
            }
            try targeting.validate(alias: nil)
        }

        func execute() async throws -> AndroidTapCommand.ExecutionResult {
            let reader = ApksimReader(instance: target.instance)
            let ui = try reader.describeUI(
                includeOffscreen: false, includeRaw: false, compactListRows: false, clipForInput: true
            )
            let x: Int
            let y: Int
            if let point = try TapCoordinateResolver.resolve(x: targeting.pointX, y: targeting.pointY, point: targeting.point) {
                x = Int(point.x.rounded())
                y = Int(point.y.rounded())
            } else {
                let selector = AndroidSelector(
                    id: targeting.elementID, label: targeting.elementLabel,
                    labelContains: targeting.labelContains, labelRegex: targeting.labelRegex,
                    value: targeting.elementValue, elementType: targeting.elementType,
                    frame: try SelectorFrameFilter(specs: targeting.frameSpecs)
                )
                do {
                    let entry = try AndroidSelectorResolver.resolve(selector: selector, entries: ui.entries, screen: ui.screen)
                    x = entry.frame.x + entry.frame.width / 2
                    y = entry.frame.y + entry.frame.height / 2
                } catch let error as AndroidSelectorError {
                    switch error {
                    case .noMatch:
                        throw CLIError(errorDescription: "No visible apksim element matches. Run `sim-use apksim ui --instance \(target.instance)` to check labels and IDs, or tap by `--point`.")
                    case .ambiguous(_, let count, _):
                        throw CLIError(errorDescription: "Selector matches \(count) visible apksim elements. Run `sim-use apksim ui --instance \(target.instance)` and narrow by ID, type, or frame, or tap by `--point`.")
                    default:
                        throw error
                    }
                }
            }
            try validateInputPoints([(Double(x), Double(y))], screen: ui.screen, instance: target.instance)
            try reader.input(["tap", String(x), String(y)])
            return .init(x: Double(x), y: Double(y), description: "apksim")
        }

        func format(_ result: AndroidTapCommand.ExecutionResult) -> CommandOutput {
            .init(stderr: "Tap at (\(Int(result.x)), \(Int(result.y))) sent. Read the screen to verify its effect.\n")
        }
    }

    struct TypeText: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "type", abstract: "Insert text in the focused field through apksim's IME."
        )

        @OptionGroup var target: Target
        @Argument(help: "Text to send. Do not use this command for secrets; the native tool receives an argument.")
        var text: String?
        @Flag(name: .customLong("stdin"), help: "Read exact UTF-8 text from standard input.") var useStdin = false
        @Flag(name: .customLong("json"), help: "Emit the shared type result envelope.")
        var jsonOutput = false

        func validate() throws {
            guard useStdin != (text != nil) else {
                throw ValidationError("Provide either text or --stdin, not both.")
            }
        }

        func execute() async throws -> AndroidTypeCommand.ExecutionResult {
            let input = try text ?? StandardInputText.read()
            guard !input.isEmpty, !input.utf8.contains(0) else {
                throw CLIError(errorDescription: "Provide nonempty text without a NUL character.")
            }
            try ApksimReader(instance: target.instance).inputText(input)
            return .init()
        }

        func format(_ result: AndroidTypeCommand.ExecutionResult) -> CommandOutput {
            .init(stderr: "Text sent. Read the focused field to verify its effect.\n")
        }
    }

    struct Swipe: SimUseExecutableCommand {
        static let configuration = CommandConfiguration(
            commandName: "swipe", abstract: "Swipe between two display coordinates in an apksim instance."
        )

        @OptionGroup var target: Target
        @OptionGroup var coordinates: SwipeCoordinateOptions
        @Option(help: "Swipe duration in seconds (default 0.3).") var duration = 0.3
        @Flag(name: .customLong("json"), help: "Emit the shared swipe result envelope.")
        var jsonOutput = false

        func validate() throws {
            let path = try coordinates.resolve()
            guard path.roundedStartX != path.roundedEndX || path.roundedStartY != path.roundedEndY else {
                throw ValidationError("Start and end points must differ after rounding to display pixels.")
            }
            guard (0...10).contains(duration) else {
                throw ValidationError("--duration must be between 0 and 10 seconds.")
            }
        }

        func execute() async throws -> AndroidSwipeCommand.ExecutionResult {
            let path = try coordinates.resolve()
            let start = (path.roundedStartX, path.roundedStartY)
            let end = (path.roundedEndX, path.roundedEndY)
            let reader = ApksimReader(instance: target.instance)
            let ui = try reader.describeUI(includeOffscreen: false, includeRaw: false, compactListRows: false)
            try validateInputPoints(
                [(Double(start.0), Double(start.1)), (Double(end.0), Double(end.1))],
                screen: ui.screen, instance: target.instance
            )
            try reader.input(["swipe", String(start.0), String(start.1), String(end.0), String(end.1),
                              String(max(1, Int((duration * 1000).rounded())))])
            return .init(coordinates: path)
        }

        func format(_ result: AndroidSwipeCommand.ExecutionResult) -> CommandOutput {
            .init(stderr: "Swipe \(result.coordinates.displaySummary) sent. Read the screen to verify its effect.\n")
        }
    }

    private static func validateInputPoints(
        _ points: [(x: Double, y: Double)], screen: Outline.Frame?, instance: String
    ) throws {
        guard let screen else {
            throw ApksimReadError.invalidOutput("no display frame is available for input")
        }
        try AndroidGestureBounds.assertPointsFit(
            points, width: Double(screen.width), height: Double(screen.height), context: "apksim input",
            hint: "Read `sim-use apksim ui --instance \(instance)` and use a point inside its display."
        )
    }
}
