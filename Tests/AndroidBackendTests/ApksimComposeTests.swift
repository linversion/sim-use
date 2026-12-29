// SPDX-License-Identifier: Apache-2.0
import Foundation
import SimUseCore
import Testing
@testable import AndroidBackend

@Suite("apksim Compose and input")
struct ApksimComposeTests {
    @Test("Compose readback preserves a row's reported frame and tap targets only its visible portion")
    func virtualRows() throws {
        let result = try ApksimViewDump.result(from: Data(composeDump.utf8), includeRaw: true)
        let editor = try #require(result.entries.first { $0.resourceId == "editor" })
        #expect(editor.role == "TextField")
        #expect(editor.frame == Outline.Frame(x: 74, y: 221, width: 932, height: 126))
        let group = try #require(result.entries.first { $0.resourceId == "list" })
        #expect(group.frame == Outline.Frame(x: 42, y: 494, width: 996, height: 1155))
        let row = try #require(result.entries.first { $0.resourceId == "row6" })
        #expect(row.label == "Row 6")
        #expect(row.frame == Outline.Frame(x: 42, y: 1502, width: 996, height: 168))
        let targeting = try ApksimViewDump.result(from: Data(composeDump.utf8), includeRaw: false, clipForInput: true)
        #expect(targeting.entries.first { $0.resourceId == "row6" }?.frame
            == Outline.Frame(x: 42, y: 1502, width: 996, height: 147))

        let raw = try #require(result.raw)
        let envelope = try JSONDecoder().decode(BridgeEnvelope<ElementNode>.self, from: raw.encode())
        let tree = try #require(envelope.result)
        let host = try #require(tree.children.first)
        let semantics = try #require(host.children.first)
        let list = try #require(semantics.children.first { $0.resourceId == "list" })
        #expect(list.children.map(\.resourceId) == ["row6"])
        #expect(list.children.first?.clickable == true)
    }

    @Test("CapDroid discovery only returns names with a live socket, even in paths with spaces")
    func liveDiscovery() throws {
        let listing = """
        a11y-birch                   7.7M  /var/tmp/apksim smoke/runtime/run/a11y-birch
        a11y-cedar                   7.7M  /var/tmp/apksim smoke/runtime/run/a11y-cedar  running
        """
        #expect(try ApksimReader.runningInstances(from: Data(listing.utf8)) == ["a11y-cedar"])
        let mismatched = listing.replacingOccurrences(of: "/a11y-cedar", with: "/a11y-birch")
        #expect(throws: ApksimReadError.self) {
            try ApksimReader.runningInstances(from: Data(mismatched.utf8))
        }
    }

    @Test("Native fallback key events do not confirm a text commit and must not expose the text")
    func editorCommit() throws {
        let reply = #"commitText "  Birch 你好 🌿 \"x\"  " -> androidx.compose.ui.platform.AndroidComposeView (NullableInputConnectionWrapperApi34, inputType=0x8001) ok"#
        try ApksimReader.confirmTextCommit(Data(reply.utf8), instance: "a11y-birch")
        let fallback = #"commitText "Not focused" -> com.android.internal.policy.DecorView (BaseInputConnection, no editor: text becomes key events) ok"#
        let error = try #require(#expect(throws: ApksimReadError.self) {
            try ApksimReader.confirmTextCommit(Data(fallback.utf8), instance: "a11y-cedar")
        })
        #expect(error.code == "outcome_unknown")
        #expect(error.hint?.contains("sim-use apksim ui --instance a11y-cedar") == true)
        #expect(!error.localizedDescription.contains("Not focused"))
    }
}

// Android CLI 1.1.17205650 dump-views from the Compose comparison APK.
// Unrelated physical containers, rows and fields are omitted, not relabeled.
private let composeDump = #"""
{
  "display": {"width": 1080, "height": 2400, "densityDpi": 420, "rotation": 0},
  "windows": [{
    "title": "dev.example.simcheck/dev.example.simcheck.MainActivity",
    "root": {"class": "com.android.internal.policy.DecorView", "bounds": [0, 0, 1080, 2400], "shown": true,
      "children": [{"class": "androidx.compose.ui.platform.AndroidComposeView", "bounds": [0, 63, 1080, 2274], "shown": true,
        "children": [{"virtual": true, "virtualId": 2, "class": "android.view.View", "bounds": [0, 63, 1080, 2274], "shown": true,
          "children": [
            {"virtual": true, "virtualId": 4, "class": "android.widget.EditText", "id": "editor", "bounds": [74, 221, 1006, 347],
             "shown": true, "text": "", "clickable": true, "enabled": true, "focused": false},
            {"virtual": true, "virtualId": 9, "class": "android.view.View", "id": "list", "bounds": [42, 494, 1038, 1649],
             "shown": true, "clickable": false, "enabled": true, "focused": false,
             "children": [{"virtual": true, "virtualId": 23, "class": "android.widget.TextView", "id": "row6",
                           "bounds": [42, 1502, 1038, 1670], "shown": true, "text": "Row 6", "clickable": true, "enabled": true,
                           "focused": false}]}
          ]}]}]}
  }]
}
"""#
