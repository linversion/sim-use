// SPDX-License-Identifier: Apache-2.0
import Foundation
import SimUseCore

/// Android CLI apksim's `ctl INSTANCE dump-views` schema, not a bridge response.
struct ApksimViewDump: Decodable {
    private let display: DisplayMetrics
    private let windows: [Window]

    private struct Window: Decodable {
        let title: String?
        let name: String?
        let packageName: String?
        let focused: Bool?
        let hasWindowFocus: Bool?
        let root: View?

        var appPackage: String {
            if let packageName { return packageName }
            guard let component = title ?? name, let slash = component.firstIndex(of: "/") else { return "" }
            return String(component[..<slash])
        }
    }

    private struct View: Decodable {
        let `class`: String
        let virtual: Bool?
        let id: String?
        let resourceId: String?
        let testTag: String?
        let text: String?
        let desc: String?
        let hint: String?
        let stateDescription: String?
        let bounds: [Int32]?
        let visibility: String?
        let shown: Bool?
        let clickable: Bool?
        let longClickable: Bool?
        let scrollable: Bool?
        let focusable: Bool?
        let focused: Bool?
        let enabled: Bool?
        let checkable: Bool?
        let checked: Bool?
        let selected: Bool?
        let password: Bool?
        let collectionInfo: ElementNode.CollectionInfo?
        let collectionItemInfo: ElementNode.CollectionItemInfo?
        let scrollActions: [String]?
        let children: [View]?

        func node(
            package: String, clip: ElementNode.Rect, clipForInput: Bool, ancestorIsVisible: Bool = true
        ) throws -> ElementNode {
            var rect: ElementNode.Rect
            if let bounds {
                guard bounds.count == 4 else {
                    throw ApksimReadError.invalidOutput("a view is missing its four bounds edges")
                }
                rect = .init(left: Int(bounds[0]), top: Int(bounds[1]), right: Int(bounds[2]), bottom: Int(bounds[3]))
            } else {
                rect = .init(left: 0, top: 0, right: 0, bottom: 0)
            }
            let descendantClip = rect.width > 0 && rect.height > 0 ? rect.clamped(to: clip) : clip
            // A Compose row's reported bounds may extend outside the part a tap can reach.
            if clipForInput, virtual == true { rect = rect.clamped(to: clip) }
            let visible = ancestorIsVisible && shown != false && (visibility == nil || visibility == "VISIBLE")
                && (virtual != true || (rect.width > 0 && rect.height > 0))
            // Runtime-generated IDs such as #0x1 are not Android resource names.
            let address = [resourceId, id, testTag].compactMap { $0 }.first { !$0.isEmpty && !$0.hasPrefix("#0x") }
            return ElementNode(
                resourceId: address ?? "", package: package, className: self.class,
                text: text ?? "", contentDescription: desc ?? "", hintText: hint, stateDescription: stateDescription,
                boundsInScreen: rect,
                clickable: clickable ?? false, longClickable: longClickable ?? false, scrollable: scrollable ?? false,
                focusable: focusable ?? (focused == true), focused: focused ?? false, enabled: enabled ?? true,
                checkable: checkable ?? (checked != nil), checked: checked ?? false, selected: selected ?? false,
                password: password ?? false, visibleToUser: visible,
                collectionInfo: collectionInfo, collectionItemInfo: collectionItemInfo, scrollActions: scrollActions ?? [],
                children: try (children ?? []).map {
                    try $0.node(package: package, clip: descendantClip, clipForInput: clipForInput, ancestorIsVisible: visible)
                }
            )
        }
    }

    static func result(
        from data: Data, includeRaw: Bool, options: AndroidOutlineRenderer.RendererOptions = .default,
        clipForInput: Bool = false
    ) throws -> DescribeUIResult {
        let dump: Self
        do {
            dump = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw ApksimReadError.invalidOutput("dump-views did not return a supported view tree")
        }
        return try dump.result(includeRaw: includeRaw, options: options, clipForInput: clipForInput)
    }

    private func result(
        includeRaw: Bool, options: AndroidOutlineRenderer.RendererOptions, clipForInput: Bool
    ) throws -> DescribeUIResult {
        let width = display.width
        let height = display.height
        guard width > 0, width <= Int32.max, height > 0, height <= Int32.max else {
            throw ApksimReadError.invalidOutput("dump-views returned invalid display dimensions")
        }
        let appWindows = windows.filter { $0.root != nil }
        let appPackage = (appWindows.last { $0.focused == true || $0.hasWindowFocus == true }
            ?? appWindows.last)?.appPackage ?? ""
        let displayBounds = ElementNode.Rect(left: 0, top: 0, right: width, bottom: height)
        let roots = try appWindows.compactMap { window in
            try window.root?.node(
                package: window.appPackage.isEmpty ? appPackage : window.appPackage,
                clip: displayBounds, clipForInput: clipForInput
            )
        }
        guard roots.contains(where: \.visibleToUser) else {
            throw ApksimReadError.invalidOutput("dump-views did not return a visible app window")
        }
        let root = roots.count == 1 ? roots[0] : ElementNode(
            resourceId: "", package: appPackage, className: "android.view.ViewGroup", text: "", contentDescription: "",
            boundsInScreen: displayBounds, children: roots
        )
        var readOptions = options
        readOptions.showScrollHint = false
        // The native dump can expose a tagged container without its scrolling actions.
        readOptions.retainIdentifiedContainers = true
        let outline = AndroidOutlineRenderer.render(root: root, display: display, options: readOptions)
        let raw: JSONValue? = includeRaw ? .object([
            "status": .string("success"),
            "result": try JSONValue.decode(from: JSONEncoder().encode(root)),
            "display": .object(["width": .integer(Int64(width)), "height": .integer(Int64(height))]),
        ]) : nil
        return DescribeUIResult(
            platform: .android, raw: raw, outline: outline.text, entries: outline.entries,
            lists: outline.lists, screen: outline.screen, appLabel: outline.appLabel, appPackage: appPackage
        )
    }
}

private extension ElementNode.Rect {
    func clamped(to limit: Self) -> Self {
        func pin(_ value: Int, _ lower: Int, _ upper: Int) -> Int { min(max(value, lower), upper) }
        return .init(left: pin(left, limit.left, limit.right), top: pin(top, limit.top, limit.bottom),
                     right: pin(right, limit.left, limit.right), bottom: pin(bottom, limit.top, limit.bottom))
    }
}
