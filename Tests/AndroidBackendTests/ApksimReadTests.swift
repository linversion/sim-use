// SPDX-License-Identifier: Apache-2.0
import Foundation
import SimUseCore
import Testing
@testable import AndroidBackend

@Suite("apksim read backend")
struct ApksimReadTests {
    @Test("The apksim namespace accepts an instance name, not an ADB relay address")
    func namedInstance() throws {
        let command = try #require(ApksimCommand.parseAsRoot(["ui", "--instance", "reading-room.phone"])
            as? ApksimCommand.DescribeUI)
        #expect(command.target.instance == "reading-room.phone")
        #expect(throws: (any Error).self) {
            try ApksimCommand.parseAsRoot(["ui", "--instance", "capdroid.localhost:5586"])
        }
    }

    @Test("Native views retain labels, resource IDs, state and display-pixel coordinates")
    func viewTree() throws {
        let result = try ApksimViewDump.result(from: Data(birchDump.utf8), includeRaw: true)
        #expect(result.platform == .android)
        #expect(result.appPackage == "org.simuse.readfixture")
        #expect(result.screen == Outline.Frame(x: 0, y: 0, width: 1080, height: 2400))
        #expect(result.snapshotId == nil)
        #expect(result.entries.first { $0.resourceId == "shelf_title" }?.label == "Reading room — Birch")
        let button = try #require(result.entries.first { $0.resourceId == "open_shelf" })
        #expect(button.label == "Open Travel shelf")
        #expect(button.role == "Button")
        #expect(button.frame == Outline.Frame(x: 20, y: 122, width: 1040, height: 126))
        #expect(result.entries.first { $0.resourceId == "reserved_shelf" }?.states.contains("disabled") == true)
        #expect(!result.entries.contains { $0.resourceId == "hidden_note" })

        let raw = try #require(result.raw)
        let envelope = try JSONDecoder().decode(BridgeEnvelope<ElementNode>.self, from: raw.encode())
        let tree = try #require(envelope.result)
        #expect(envelope.isSuccess)
        #expect(envelope.display == DisplayMetrics(width: 1080, height: 2400))
        #expect(find("open_shelf", in: tree)?.clickable == true)
        #expect(find("shelf_title", in: tree)?.clickable == false)
        #expect(find("hidden_note", in: tree)?.visibleToUser == false)
    }

    @Test("Screenshot metadata comes from the PNG and a truncated capture is not accepted")
    func screenshot() throws {
        let png = try #require(Data(base64Encoded: birchPNG))
        let image = try ApksimReader.screenshotImage(png)
        #expect(image == ScreenshotImage(width: 12, height: 24, matchesUI: true))
        #expect(throws: ApksimReadError.self) {
            try ApksimReader.screenshotImage(png.dropLast())
        }
    }

    private func find(_ id: String, in node: ElementNode) -> ElementNode? {
        if node.resourceIdShortName == id { return node }
        for child in node.children {
            if let match = find(id, in: child) { return match }
        }
        return nil
    }
}

// Captured from Android CLI 1.1.17205650 running the Reading room View fixture;
// omitted unrelated window metadata and ViewStub. Bounds are unaltered.
private let birchDump = #"""
{
  "display": {"width": 1080, "height": 2400, "densityDpi": 420, "rotation": 0},
  "windows": [{
    "title": "org.simuse.readfixture/org.simuse.readfixture.MainActivity",
    "focused": true,
    "root": {
      "class": "com.android.internal.policy.DecorView", "bounds": [0, 0, 1080, 2400], "shown": true,
      "children": [{
        "class": "android.widget.LinearLayout", "bounds": [0, 0, 1080, 2400], "shown": true,
        "children": [{
          "class": "android.widget.FrameLayout", "resourceId": "android:id/content",
          "bounds": [0, 0, 1080, 2400], "shown": true,
          "children": [{
            "class": "android.widget.LinearLayout", "bounds": [0, 0, 1080, 2400], "shown": true,
            "children": [
              {"class": "android.widget.TextView", "resourceId": "org.simuse.readfixture:id/shelf_title",
               "bounds": [20, 30, 1060, 122], "shown": true, "visibility": "VISIBLE", "clickable": false,
               "text": "Reading room — Birch"},
              {"class": "android.widget.Button", "resourceId": "org.simuse.readfixture:id/open_shelf",
               "bounds": [20, 122, 1060, 248], "shown": true, "visibility": "VISIBLE", "clickable": true,
               "enabled": true, "text": "Open \"Travel\" shelf", "desc": "Open Travel shelf"},
              {"class": "android.widget.Button", "resourceId": "org.simuse.readfixture:id/reserved_shelf",
               "bounds": [20, 248, 1060, 374], "shown": true, "visibility": "VISIBLE", "clickable": true,
               "enabled": false, "text": "Reserved shelf"},
              {"class": "android.widget.TextView", "resourceId": "org.simuse.readfixture:id/hidden_note",
               "bounds": [20, 374, 1060, 425], "shown": false, "visibility": "INVISIBLE", "clickable": false,
               "text": "Staff note"}
            ]
          }]
        }]
      }]
    }
  }]
}
"""#

// Downsampled from the same fixture capture.
private let birchPNG = "iVBORw0KGgoAAAANSUhEUgAAAAwAAAAYCAYAAADOMhxqAAAABGdBTUEAALGPC/xhBQAAACBjSFJNAAB6JgAAgIQAAPoAAACA6AAAdTAAAOpgAAA6mAAAF3CculE8AAAARGVYSWZNTQAqAAAACAABh2kABAAAAAEAAAAaAAAAAAADoAEAAwAAAAEAAQAAoAIABAAAAAEAAAAMoAMABAAAAAEAAAAYAAAAAIZsyx8AAACcSURBVDgR7ZBLDsMgDETHBIEUtun9L9isUhpADamH9Ldp1O5jyUaCNx5jSSmtGmCIyOustcIY07JdaiFnSyk4jyOIdl0Hgs45XOcZfd8jhECyabz3sJ9dbsuCyzShKmDULcYInaA1o+Q0DJCc80qXFgotKmJyPDqy4dOBzqLww3DT7FWObQlsX91D32/q918cgl/2dWzp2NKXDdwB2vg+2amF7ikAAAAASUVORK5CYII="
