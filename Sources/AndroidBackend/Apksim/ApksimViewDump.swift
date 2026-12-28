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
        let id: String?
        let resourceId: String?
        let testTag: String?
        let text: String?
        let desc: String?
        let hint: String?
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
        let children: [View]?

        func node(package: String, ancestorIsVisible: Bool = true) throws -> ElementNode {
            let rect: ElementNode.Rect
            if let bounds {
                guard bounds.count == 4 else {
                    throw ApksimReadError.invalidOutput("a view is missing its four bounds edges")
                }
                rect = .init(left: Int(bounds[0]), top: Int(bounds[1]), right: Int(bounds[2]), bottom: Int(bounds[3]))
            } else {
                rect = .init(left: 0, top: 0, right: 0, bottom: 0)
            }
            let visible = ancestorIsVisible && shown != false && (visibility == nil || visibility == "VISIBLE")
            // Runtime-generated IDs such as #0x1 are not Android resource names.
            let address = [resourceId, id, testTag].compactMap { $0 }.first { !$0.isEmpty && !$0.hasPrefix("#0x") }
            return ElementNode(
                resourceId: address ?? "", package: package, className: self.class,
                text: text ?? "", contentDescription: desc ?? "", hintText: hint, boundsInScreen: rect,
                clickable: clickable ?? false, longClickable: longClickable ?? false, scrollable: scrollable ?? false,
                focusable: focusable ?? false, focused: focused ?? false, enabled: enabled ?? true,
                checkable: checkable ?? false, checked: checked ?? false, selected: selected ?? false,
                password: password ?? false, visibleToUser: visible,
                children: try (children ?? []).map { try $0.node(package: package, ancestorIsVisible: visible) }
            )
        }
    }

    static func result(
        from data: Data, includeRaw: Bool, options: AndroidOutlineRenderer.RendererOptions = .default
    ) throws -> DescribeUIResult {
        let dump: Self
        do {
            dump = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw ApksimReadError.invalidOutput("dump-views did not return a supported view tree")
        }
        return try dump.result(includeRaw: includeRaw, options: options)
    }

    private func result(includeRaw: Bool, options: AndroidOutlineRenderer.RendererOptions) throws -> DescribeUIResult {
        let width = display.width
        let height = display.height
        guard width > 0, width <= Int32.max, height > 0, height <= Int32.max else {
            throw ApksimReadError.invalidOutput("dump-views returned invalid display dimensions")
        }
        let appWindows = windows.filter { $0.root != nil }
        let appPackage = (appWindows.last { $0.focused == true || $0.hasWindowFocus == true }
            ?? appWindows.last)?.appPackage ?? ""
        let roots = try appWindows.compactMap { window in
            try window.root?.node(package: window.appPackage.isEmpty ? appPackage : window.appPackage)
        }
        guard roots.contains(where: \.visibleToUser) else {
            throw ApksimReadError.invalidOutput("dump-views did not return a visible app window")
        }
        let root = ElementNode(
            resourceId: "", package: appPackage, className: "android.view.ViewGroup", text: "", contentDescription: "",
            boundsInScreen: .init(left: 0, top: 0, right: width, bottom: height), children: roots
        )
        var readOptions = options
        readOptions.readOnly = true
        let outline = AndroidOutlineRenderer.render(root: root, display: display, options: readOptions)
        let raw = includeRaw ? try JSONValue.decode(from: JSONEncoder().encode(root)) : nil
        return DescribeUIResult(
            platform: .android, raw: raw, outline: outline.text, entries: outline.entries,
            lists: outline.lists, screen: outline.screen, appLabel: outline.appLabel, appPackage: appPackage
        )
    }
}
