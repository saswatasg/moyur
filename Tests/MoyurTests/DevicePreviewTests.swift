import AppKit
import SwiftUI
import XCTest
@testable import Moyur

/// Device Preview's devices: sizes, fitting, what custom devices are held
/// to, what the page is told, and the shells drawn round them.
final class DevicePreviewTests: XCTestCase {
    func testPresetsAreDistinctAndSane() {
        let ids = DeviceSpec.presets.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "one id each")
        for spec in DeviceSpec.presets {
            XCTAssertGreaterThan(spec.width, 300, spec.name)
            XCTAssertGreaterThan(spec.height, spec.width * 0.5, spec.name)
            XCTAssertGreaterThanOrEqual(spec.scale, 1, spec.name)
            XCTAssertNotNil(NSColor(deviceHex: spec.colour), spec.name)
        }
        XCTAssertEqual(DeviceSpec.presets.first { $0.id == "iphone-14" }?.sizeText, "390 \u{00D7} 844")
        XCTAssertEqual(DeviceSpec.presets.first { $0.id == "display-4k" }?.width, 3840)
        XCTAssertEqual(DevicePreview.limit, 4)
    }

    func testPageLeavesOutTheStatusBar() {
        let phone = DeviceSpec.presets.first { $0.id == "iphone-17" }!
        XCTAssertEqual(phone.page(landscape: false), CGSize(width: 402, height: 874 - 54))
        // Sideways, a phone hides its status bar: the page is the screen.
        XCTAssertEqual(phone.page(landscape: true), CGSize(width: 874, height: 402))
        let display = DeviceSpec.presets.first { $0.id == "display-1080p" }!
        XCTAssertEqual(display.page(landscape: false), CGSize(width: 1920, height: 1080))
        XCTAssertEqual(display.body(landscape: false), CGSize(width: 1948, height: 1108))
        let classic = DeviceSpec.presets.first { $0.id == "iphone-se" }!
        XCTAssertEqual(classic.body(landscape: false).height, 667 + 28 + 140)
    }

    func testFittingNeverGrowsAndHonoursActualSize() {
        let body = CGSize(width: 3868, height: 2188)
        let fitted = DeviceFit.scale(body: body, extra: CGSize(width: 50, height: 100), in: CGSize(width: 1512, height: 945))
        XCTAssertLessThan(fitted, 0.4)
        XCTAssertLessThanOrEqual(body.width * fitted + 50, 1512.5)
        XCTAssertEqual(DeviceFit.scale(body: CGSize(width: 200, height: 300), extra: .zero, in: CGSize(width: 2000, height: 2000)), 1)
        XCTAssertEqual(DeviceFit.scale(body: body, extra: .zero, in: CGSize(width: 100, height: 100), zoom: 1), 1)
    }

    func testTheLeastSizeKeepsPagesTrue() {
        let all = DeviceSpec.presets
        for spec in all where !spec.isDisplay {
            XCTAssertEqual(spec.leastScale(landscape: false), 0.5, spec.id)
            XCTAssertEqual(spec.leastScale(landscape: true), 0.5, spec.id)
        }
        for spec in all where spec.isDisplay {
            let least = spec.leastScale(landscape: false)
            XCTAssertGreaterThanOrEqual(spec.width * least, min(spec.width, 960) * 0.5 - 0.5, spec.id)
            XCTAssertLessThanOrEqual(least, 0.5, spec.id)
        }
    }

    func testCustomDevicesAreKeptInBounds() {
        var spec = DeviceSpec.blank()
        spec.name = "   "
        spec.width = 50
        spec.height = 99_999
        spec.scale = 9
        spec.corner = 5_000
        spec.colour = "teal"
        let clean = spec.cleaned()
        XCTAssertEqual(clean.name, "My device")
        XCTAssertEqual(clean.width, 200)
        XCTAssertEqual(clean.height, 4320)
        XCTAssertEqual(clean.scale, 5)
        XCTAssertEqual(clean.corner, 100)
        XCTAssertEqual(clean.colour, "#1d1d1f")
        XCTAssertEqual(clean.family, .custom)
        XCTAssertEqual(NSColor(deviceHex: "#336699")?.deviceHex, "#336699")
    }

    func testWhatThePageIsTold() {
        let pixel = DeviceSpec.presets.first { $0.id == "pixel-10-pro" }!
        let shim = DeviceStage.shim(for: pixel)
        XCTAssertTrue(shim.contains("dpr = 3.125"))
        XCTAssertTrue(shim.contains("touch = true"))
        XCTAssertTrue(pixel.agent.string?.contains("Android") == true)
        XCTAssertNil(DeviceSpec.presets.first { $0.id == "display-4k" }!.agent.string)
        XCTAssertTrue(DeviceStage.shim(for: DeviceSpec.presets.first { $0.id == "display-4k" }!).contains("touch = false"))
        // Mirroring never copies a password.
        XCTAssertTrue(DevicePreview.pollScript.contains("t.type === 'password'"))
    }

    /// The shells, drawn to pictures (MOYUR_DEVICE_PICTURES=folder) to look at.
    @MainActor
    func testShellsDraw() throws {
        let folder = ProcessInfo.processInfo.environment["MOYUR_DEVICE_PICTURES"].map(URL.init(fileURLWithPath:))
        for id in ["iphone-se", "iphone-14", "iphone-17-pro-max", "pixel-10-pro", "galaxy-s25-ultra", "ipad-mini", "display-1080p"] {
            let spec = try XCTUnwrap(DeviceSpec.presets.first { $0.id == id })
            for landscape in [false, true] where !(landscape && spec.isDisplay) {
                let scale = 300 / spec.body(landscape: landscape).height
                let renderer = ImageRenderer(content: DeviceShell(spec: spec, landscape: landscape, scale: scale, dark: id.hasPrefix("pixel")) {
                    LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom)
                }.padding(20).background(Color(white: 0.92)))
                renderer.scale = 2
                let image = try XCTUnwrap(renderer.nsImage, id)
                XCTAssertGreaterThan(image.size.width, 40, id)
                if let folder, let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try png.write(to: folder.appendingPathComponent("\(id)\(landscape ? "-landscape" : "").png"))
                }
            }
        }
    }
}

/// The zoom and height a device's page is given come out, as WebKit counts
/// (the view's size over the zoom, rounded down), at the device's size.
final class DeviceHolderFitTests: XCTestCase {
    func testPageLandsOnTheDeviceSize() {
        let cases: [(CGFloat, CGSize)] = [(390, CGSize(width: 390, height: 797)), (391, CGSize(width: 410, height: 882)),
                                          (393, CGSize(width: 412, height: 859)), (1536, CGSize(width: 3840, height: 2160)),
                                          (1567, CGSize(width: 3840, height: 2160)), (563, CGSize(width: 744, height: 1109))]
        for backing: CGFloat in [1, 2] {
            for (width, page) in cases {
                let fit = DeviceHolder.fit(width: width, page: page, backing: backing)
                XCTAssertEqual(floor(width / fit.zoom), page.width, "\(page) at \(width)")
                if backing == 2 {
                    XCTAssertEqual(floor(fit.height / fit.zoom), page.height, "\(page) at \(width)")
                    XCTAssertEqual((fit.height * backing).rounded(), fit.height * backing, accuracy: 0.0001, "whole pixels")
                } else {
                    // On a 1× screen a whole-pixel height can't always land:
                    // within a CSS pixel.
                    XCTAssertEqual(floor(fit.height / fit.zoom), page.height, accuracy: 1, "\(page) at \(width)")
                }
            }
        }
    }
}
