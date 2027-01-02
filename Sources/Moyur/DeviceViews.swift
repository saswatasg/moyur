import AppKit
import SwiftUI
import WebKit

// What Device Preview draws: each device's body, bezel, camera and status
// bar in code, the page set into it, the bar of tools above it, and the
// list the devices are picked from. See DevicePreview.swift.

/// A device with its tools: in the pane, or the whole of its own window.
struct DeviceStageView: View {
    @ObservedObject var stage: DeviceStage

    var body: some View {
        let shaped = VStack(spacing: 10) {
            DeviceToolbar(stage: stage)
            DeviceShell(spec: stage.spec, landscape: stage.landscape, scale: stage.scale, dark: stage.dark) {
                DevicePage(stage: stage)
            }
            // The corners to scale it by, just outside the device's own.
            .overlay(alignment: .bottomTrailing) {
                DeviceGrip(stage: stage, corner: .right).offset(x: 14, y: 14)
            }
            .overlay(alignment: .bottomLeading) {
                DeviceGrip(stage: stage, corner: .left).offset(x: -14, y: 14)
            }
            // Its size as it changes, then gone.
            .overlay {
                if stage.badge {
                    Text("\(Int((stage.scale * 100).rounded()))%")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(.regularMaterial))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(Motion.reduced ? nil : .easeOut(duration: 0.15), value: stage.badge)
            // Clear of the corners' grips.
            DeviceSizes(stage: stage).padding(.top, 8)
        }
        .padding(DeviceStage.margin)
        if stage.poppedOut {
            shaped
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // The window moves from anywhere that isn't the page or a button.
                .background(WindowDragArea())
        } else {
            shaped
        }
    }
}

// MARK: - the pane

/// Device Preview's pane, beside the page: its bar, and the devices side
/// by side under it, the inspector docked along its bottom.
struct DevicesPane: View {
    @ObservedObject var preview: DevicePreview
    @ObservedObject var browser: Browser
    @ObservedObject var customs = CustomDevices.shared

    var body: some View {
        VStack(spacing: 0) {
            bar
            let out = preview.stages.filter(\.poppedOut)
            if !out.isEmpty {
                VStack(spacing: 4) {
                    ForEach(out, id: \.self) { stage in
                        HStack(spacing: 6) {
                            Image(systemName: "macwindow").foregroundStyle(.secondary)
                            Text("\(stage.spec.name) is in a window of its own").lineLimit(1)
                            Spacer(minLength: 4)
                            Button("Put Back") { stage.putBack() }.controlSize(.small)
                        }
                        .font(.system(size: 11))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
            Divider()
            DevicesDockView(preview: preview)
        }
        .onChange(of: browser.activeID) { _, _ in preview.frontChanged(in: browser) }
    }

    private var bar: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Devices").font(.system(size: 12, weight: .semibold))
                Text(preview.sourceTitle.isEmpty ? "No page yet" : preview.sourceTitle)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.leading, 4)
            Spacer(minLength: 6)
            Button { preview.picking.toggle() } label: {
                Label("Add", systemImage: "plus").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Add or remove devices (up to \(DevicePreview.limit))")
            .popover(isPresented: $preview.picking, arrowEdge: .bottom) {
                DeviceListView(preview: preview, customs: customs).frame(width: 320, height: 520)
            }
            Menu {
                Picker("Mode", selection: $preview.mode) {
                    ForEach(DevicePreview.Mode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Text(preview.mode.detail)
            } label: {
                Text(preview.mode.title).font(.system(size: 11, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("How the devices follow the tab: \(preview.mode.detail)")
            paneTool("arrow.clockwise", "Reload All Devices") { preview.reloadAll() }
                .disabled(preview.stages.isEmpty)
            paneTool("xmark", "Close Device Preview (\u{2325}\u{2318}P)") { preview.hide() }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
    }

    private func paneTool(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The pane in its place in the window, with the edge that widens it, as
/// the side panel's (SidePanelBeside).
struct DevicesBeside: View {
    @ObservedObject var browser: Browser
    @ObservedObject var preview = DevicePreview.shared
    let onLeft: Bool
    let card: Bool
    let width: CGFloat
    var onDrag: (CGFloat?) -> Void = { _ in }

    @State private var start: CGFloat?
    @State private var over = false

    var body: some View {
        HStack(spacing: 0) {
            if !onLeft { edge }
            DevicesPane(preview: preview, browser: browser)
                .background(Palette.ground)
                .modifier(CardEdge(on: card))
                .frame(width: width)
            if onLeft { edge }
        }
    }

    @ViewBuilder private var edge: some View {
        if card {
            handle.frame(width: Metrics.cardGap)
        } else {
            Rectangle().fill(Palette.hairline).frame(width: 1)
                .overlay { handle.frame(width: 7) }
        }
    }

    private var handle: some View {
        EdgeGrip(lit: over || start != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != over else { return }
                over = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let from = start ?? width
                        if start == nil { start = from }
                        let moved = drag.translation.width
                        let wanted = from + (onLeft ? moved : -moved)
                        let kept = DevicePreview.widths
                        onDrag(min(max(wanted, kept.lowerBound), kept.upperBound))
                    }
                    .onEnded { drag in
                        if let from = start {
                            let moved = drag.translation.width
                            let kept = DevicePreview.widths
                            preview.width = min(max(from + (onLeft ? moved : -moved), kept.lowerBound), kept.upperBound)
                        }
                        start = nil
                        onDrag(nil)
                    }
            )
            .onDisappear {
                guard start != nil else { return }
                start = nil
                onDrag(nil)
            }
    }
}

/// The devices, side by side, in a dock the inspector can join.
struct DevicesDockView: NSViewRepresentable {
    @ObservedObject var preview: DevicePreview

    func makeNSView(context: Context) -> DeviceDock {
        DeviceDock(content: NSHostingView(rootView: DevicesRow(preview: preview)))
    }

    func updateNSView(_ dock: DeviceDock, context: Context) {
        for stage in preview.stages { stage.attach(to: dock) }
    }
}

/// Each device fits its share of the room at first; dragged bigger, the
/// row scrolls.
struct DevicesRow: View {
    @ObservedObject var preview: DevicePreview

    var body: some View {
        GeometryReader { geo in
            let stages = preview.inPane
            Group {
                if stages.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "iphone.gen3").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
                        Text("No devices showing").font(.system(size: 13, weight: .medium))
                        Button("Add a Device") { preview.picking = true }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(stages, id: \.self) { DeviceStageView(stage: $0) }
                        }
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .top)
                    }
                }
            }
            .onAppear { share(geo.size, stages) }
            .onChange(of: geo.size) { _, size in share(size, preview.inPane) }
            .onChange(of: stages.count) { _, _ in share(geo.size, preview.inPane) }
        }
    }

    /// Each device's room: an even share of the width, the whole height.
    private func share(_ size: CGSize, _ stages: [DeviceStage]) {
        guard !stages.isEmpty, size.width > 0 else { return }
        let each = CGSize(width: size.width / CGFloat(stages.count), height: size.height)
        for stage in stages { stage.room = each }
    }
}

/// A view the device inspector docks along the bottom of: `content` fills
/// it until WebKit puts the inspector under it, taking the room from it
/// (see DeviceInspector.attachment).
final class DeviceDock: NSView {
    let content: NSView

    init(content: NSView) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        content.autoresizingMask = [.width, .height]
        content.frame = bounds
        addSubview(content)
    }

    required init?(coder: NSCoder) { nil }

    /// The docked inspector's height; 0 with none.
    var inspectorHeight: CGFloat {
        subviews.filter { $0 !== content && !$0.isHidden }.map(\.frame.height).max() ?? 0
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        needsLayout = true
    }

    // Nothing is captured here: this runs as the dock itself is freed,
    // when no reference to it can be taken.
    override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        needsLayout = true
    }

    /// The inspector last given its first height.
    private weak var sized: NSView?

    override func layout() {
        super.layout()
        // The inspector gone: the devices take the whole of it back.
        guard subviews.count > 1 else {
            if content.frame != bounds { content.frame = bounds }
            return
        }
        // Just docked: WebKit gives it the height it keeps for every
        // inspector, most of a short pane. It starts at two-fifths of the
        // pane instead (no less than WebKit's least), the devices keeping
        // the rest; its edge can still be dragged. WebKit goes by the
        // inspector's height from then on.
        guard let inspector = subviews.first(where: { $0 !== content && !$0.isHidden }), inspector !== sized,
              bounds.height > 0 else { return }
        sized = inspector
        let height = min(inspector.frame.height, max(Self.leastInspector, (bounds.height * 0.4).rounded()))
        inspector.frame = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        content.frame = NSRect(x: 0, y: height, width: bounds.width, height: bounds.height - height)
    }

    /// WebKit's least height for a docked inspector.
    static let leastInspector: CGFloat = 250
}

/// The device, drawn: body, bezel, buttons, camera, status bar, and the
/// screen's content set in it. Sizes are CSS pixels times `scale`.
struct DeviceShell<Screen: View>: View {
    let spec: DeviceSpec
    let landscape: Bool
    let scale: Double
    let dark: Bool
    @ViewBuilder var screen: () -> Screen

    private var s: CGFloat { CGFloat(scale) }
    private var phoneSideways: Bool { landscape && spec.isPhone }
    private var showsStatus: Bool { spec.statusBar > 0 && !phoneSideways }
    private var bodyCorner: CGFloat {
        if spec.camera == .homeButton { return 56 * s }
        if spec.isDisplay { return 10 * s }
        return CGFloat(spec.corner + spec.bezel) * s
    }
    private var base: NSColor { NSColor(deviceHex: spec.colour) ?? .black }

    var body: some View {
        let bodySize = spec.body(landscape: landscape)
        let screenSize = spec.screen(landscape: landscape)
        ZStack {
            buttons(bodySize)
            RoundedRectangle(cornerRadius: bodyCorner, style: .continuous)
                .fill(LinearGradient(colors: [Color(nsColor: base.blended(withFraction: 0.18, of: .white) ?? base),
                                              Color(nsColor: base),
                                              Color(nsColor: base.blended(withFraction: 0.25, of: .black) ?? base)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: bodyCorner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: max(1, 1.5 * s)))
                .overlay(RoundedRectangle(cornerRadius: bodyCorner, style: .continuous)
                    .stroke(Color.black.opacity(0.55), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.35), radius: 16, y: 10)
                .frame(width: bodySize.width * s, height: bodySize.height * s)
                .allowsHitTesting(false)
            if spec.camera == .homeButton { classicFace(bodySize) }
            screenArea(screenSize)
        }
        .frame(width: bodySize.width * s, height: bodySize.height * s)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(spec.name), \(landscape ? "landscape" : "portrait")")
    }

    /// The screen: status bar, page, and what sits over them.
    private func screenArea(_ size: CGSize) -> some View {
        let corner = CGFloat(spec.corner) * s
        return VStack(spacing: 0) {
            if showsStatus { statusBar.frame(height: CGFloat(spec.statusBar) * s) }
            screen()
        }
        .frame(width: size.width * s, height: size.height * s)
        .background(dark ? Color.black : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(alignment: phoneSideways ? .leading : .top) { camera.allowsHitTesting(false) }
        .overlay(alignment: .bottom) { homeIndicator.allowsHitTesting(false) }
    }

    /// 9:41, signal, Wi-Fi and battery, either side of the camera.
    private var statusBar: some View {
        HStack(spacing: 5 * s) {
            Text("9:41").font(.system(size: 15 * s, weight: .semibold))
            Spacer(minLength: 0)
            Image(systemName: "cellularbars")
            Image(systemName: "wifi")
            Image(systemName: "battery.100")
        }
        .font(.system(size: 13 * s, weight: .semibold))
        .foregroundStyle(dark ? Color.white : Color.black)
        .padding(.horizontal, max(16, CGFloat(spec.corner) * 0.55 + 14) * s)
        .padding(.top, spec.camera == .island || spec.camera == .notch ? 6 * s : 0)
        .background(dark ? Color.black : Color.white)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var camera: some View {
        switch spec.camera {
        case .island:
            Capsule().fill(Color.black)
                .frame(width: (phoneSideways ? 37 : 126) * s, height: (phoneSideways ? 126 : 37) * s)
                .padding(phoneSideways ? .leading : .top, 11 * s)
        case .notch:
            if phoneSideways {
                UnevenRoundedRectangle(bottomTrailingRadius: 20 * s, topTrailingRadius: 20 * s, style: .continuous)
                    .fill(Color.black).frame(width: 32 * s, height: 162 * s)
            } else {
                UnevenRoundedRectangle(bottomLeadingRadius: 20 * s, bottomTrailingRadius: 20 * s, style: .continuous)
                    .fill(Color.black).frame(width: 162 * s, height: 32 * s)
            }
        case .punchHole:
            Circle().fill(Color.black)
                .overlay(Circle().fill(Color(white: 0.18)).padding(3.5 * s))
                .frame(width: 12 * s, height: 12 * s)
                .padding(phoneSideways ? .leading : .top, 10 * s)
        case .homeButton, .none:
            EmptyView()
        }
    }

    @ViewBuilder private var homeIndicator: some View {
        if spec.family == .iPhone, spec.camera == .island || spec.camera == .notch {
            Capsule().fill((dark ? Color.white : Color.black).opacity(0.8))
                .frame(width: (phoneSideways ? 220 : 134) * s, height: 5 * s)
                .padding(.bottom, 8 * s)
        }
    }

    /// The older iPhone's face: a speaker and camera above, the home button below.
    private func classicFace(_ body: CGSize) -> some View {
        let edge = CGFloat(spec.bezel + spec.chin / 2) * s
        let ring = Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: max(1, 2 * s))
            .frame(width: 44 * s, height: 44 * s)
        let speaker = Capsule().fill(Color.black.opacity(0.6)).frame(width: 50 * s, height: 6 * s)
        return ZStack {
            if landscape {
                ring.position(x: body.width * s - edge, y: body.height * s / 2)
                speaker.rotationEffect(.degrees(90)).position(x: edge, y: body.height * s / 2)
            } else {
                ring.position(x: body.width * s / 2, y: body.height * s - edge)
                speaker.position(x: body.width * s / 2, y: edge)
            }
        }
        .frame(width: body.width * s, height: body.height * s)
        .allowsHitTesting(false)
    }

    /// The side buttons of a phone, just outside its body.
    @ViewBuilder private func buttons(_ body: CGSize) -> some View {
        if spec.isPhone, !landscape {
            let colour = Color(nsColor: base.blended(withFraction: 0.1, of: .white) ?? base)
            let width = 4 * s, w = body.width * s, h = body.height * s
            ZStack(alignment: .topLeading) {
                ForEach(spec.family == .iPhone ? [0, 1, 2] : [], id: \.self) { i in
                    let (y, length): (CGFloat, CGFloat) = i == 0 ? (130, 30) : (i == 1 ? 190 : 260, 60)
                    RoundedRectangle(cornerRadius: width / 2, style: .continuous).fill(colour)
                        .frame(width: width, height: length * s)
                        .offset(x: -width + 1, y: y * s)
                }
                RoundedRectangle(cornerRadius: width / 2, style: .continuous).fill(colour)
                    .frame(width: width, height: (spec.family == .iPhone ? 100 : 70) * s)
                    .offset(x: w - 1, y: (spec.family == .iPhone ? 220 : 180) * s)
                if spec.family != .iPhone {
                    RoundedRectangle(cornerRadius: width / 2, style: .continuous).fill(colour)
                        .frame(width: width, height: 110 * s)
                        .offset(x: w - 1, y: 300 * s)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }
}

/// The page, set into the screen: the device's web view at the device's
/// size, zoomed down to the scale the device is drawn at.
struct DevicePage: NSViewRepresentable {
    @ObservedObject var stage: DeviceStage

    func makeNSView(context: Context) -> DeviceHolder {
        let holder = DeviceHolder()
        holder.wantsLayer = true
        holder.layer?.masksToBounds = true
        let web = stage.web
        web.removeFromSuperview()
        holder.web = web
        holder.addSubview(web)
        return holder
    }

    func updateNSView(_ holder: DeviceHolder, context: Context) {
        let spec = stage.spec
        let sideways = stage.landscape && spec.isPhone
        holder.layer?.cornerRadius = CGFloat(spec.corner * stage.scale)
        holder.layer?.cornerCurve = .continuous
        // With a status bar above, only the bottom corners are the screen's.
        holder.layer?.maskedCorners = spec.statusBar > 0 && !sideways
            ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let page = spec.page(landscape: stage.landscape)
        if holder.page != page {
            holder.page = page
            holder.needsLayout = true
        }
    }
}

/// Holds a device's page at exactly the device's size in CSS pixels: the
/// zoom is taken from the width the screen really got, rounded to whole
/// points, rather than from the scale it was asked for.
final class DeviceHolder: NSView {
    weak var web: WKWebView?
    var page: CGSize = .zero
    /// Where the page should be; WebKit docking an inspector moves it.
    private(set) var expected: NSRect = .zero

    override func layout() {
        super.layout()
        guard let web, page.width > 0, bounds.width >= 1 else { return }
        // WebKit lays its view out on whole points: a screen scaled to 196.5
        // points wide (393 at half size) gave a page of 392. The page takes
        // the whole points, centred; the half point beside it is the shell's.
        let width = bounds.width.rounded(.down)
        let fit = DeviceHolder.fit(width: width, page: page, backing: window?.backingScaleFactor ?? 2)
        if abs(web.pageZoom - fit.zoom) > 0.000_001 { web.pageZoom = fit.zoom }
        expected = NSRect(x: ((bounds.width - width) / 2 * 2).rounded() / 2, y: bounds.height - fit.height,
                          width: width, height: fit.height)
        if web.frame != expected { web.frame = expected }
    }

    /// A zoom and a height for the page so that WebKit, which takes the
    /// page's size as the view's size over the zoom rounded down, and draws
    /// the view on whole device pixels, lands on the device's size exactly:
    /// the width is the screen's, the height a whole number of device
    /// pixels, and the zoom one both agree on.
    static func fit(width: CGFloat, page: CGSize, backing: CGFloat) -> (zoom: CGFloat, height: CGFloat) {
        let pixel = 1 / max(backing, 1)
        let low = width / (page.width + 1), high = width / page.width
        let start = (page.height * high / pixel).rounded(.up)
        for step in -3...6 {
            let height = (start + CGFloat(step)) * pixel
            let from = max(low, height / (page.height + 1)), to = min(high, height / page.height)
            if from < to { return ((from + to) / 2, height) }
        }
        // No zoom lands both (a 1× screen, sometimes): the width exact,
        // the height the nearest whole pixels can give.
        var best: (zoom: CGFloat, height: CGFloat, miss: CGFloat) = (high, page.height * high, .infinity)
        for zoom in [high, (low + high) / 2] {
            let base = (page.height * zoom / pixel).rounded(.down)
            for step in -1...2 {
                let height = (base + CGFloat(step)) * pixel
                let miss = abs(floor(width / zoom) - page.width) * 10 + abs(floor(height / zoom) - page.height)
                if miss < best.miss { best = (zoom, height, miss) }
            }
        }
        return (best.zoom, best.height)
    }

    /// The page back where it belongs.
    func restore() {
        needsLayout = true
        layoutSubtreeIfNeeded()
        if let web, web.frame != expected { web.frame = expected }
    }

    var pageWhole: Bool { web.map { $0.frame == expected } ?? false }
}

/// The bar above a device: its name and size, and its tools. Its size is
/// set by dragging its corners (see DeviceGrip), not here.
struct DeviceToolbar: View {
    static let minWidth: CGFloat = 300
    @ObservedObject var stage: DeviceStage

    var body: some View {
        let size = stage.spec.screen(landscape: stage.landscape)
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(stage.spec.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text("\(Int(size.width)) \u{00D7} \(Int(size.height)) \u{00B7} \(Int((stage.scale * 100).rounded()))%")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.leading, 6)
            .allowsHitTesting(false)
            Spacer(minLength: 4)
            tool("chevron.left", "Back") { stage.web.goBack() }.disabled(!stage.canGoBack)
            tool("arrow.clockwise", "Reload (\u{2318}R)") { stage.web.reload() }
            tool("rotate.right", stage.landscape ? "Portrait" : "Landscape") { stage.rotate() }
                .disabled(stage.spec.isDisplay)
            tool("chevron.left.forwardslash.chevron.right", "Web Inspector (\u{2325}\u{2318}I)") { stage.inspect(.show) }
            Menu {
                Button("Inspect an Element (\u{2325}\u{2318}C)") { stage.inspect(.pick) }
                Button("JavaScript Console (\u{2325}\u{2318}J)") { stage.inspect(.console) }
                Divider()
                Button(stage.dark ? "Light Appearance" : "Dark Appearance") { stage.dark.toggle() }
                Button("Screenshot With the Device") { stage.screenshot(framed: true) }
                Button("Screenshot of the Screen Only") { stage.screenshot(framed: false) }
                Divider()
                if stage.poppedOut {
                    Button("Put Back in the Pane") { stage.putBack() }
                } else {
                    Button("Pop Out to a Window") { stage.popOut() }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 26, height: 24)
            .help("More for \(stage.spec.name)")
            .accessibilityLabel("More for \(stage.spec.name)")
            tool("xmark", "Close Device") { stage.close() }
        }
        .padding(.horizontal, 6)
        .frame(height: DeviceStage.bar)
        .frame(minWidth: Self.minWidth)
        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.96)).allowsHitTesting(false))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    private func tool(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Under the device, between its corners: the sizes it is most often
/// wanted at, one press away. Smallest is the least it is drawn at with its
/// page still true to it (half size for phones and tablets), Fit the most
/// of the pane, or of the screen when it has a window of its own, and 100%
/// its actual size. A size dragged to shows none of them chosen.
struct DeviceSizes: View {
    @ObservedObject var stage: DeviceStage

    static let height: CGFloat = 26

    var body: some View {
        let fitHelp = stage.poppedOut ? "As large as the screen allows" : "As large as the pane allows"
        HStack(spacing: 2) {
            choice("Smallest", .smallest, "\(Int((stage.least * 100).rounded()))%, the least that shows the page as the device does") {
                stage.scale(to: stage.least)
            }
            choice("Fit", .fit, fitHelp + " (double-click a corner)") { stage.fit() }
            choice("100%", .actual, "Actual size (\u{2318}0)") { stage.scale(to: 1) }
        }
        .padding(2)
        .frame(height: Self.height)
        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.96)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.14), radius: 4, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Size of \(stage.spec.name)")
    }

    private func choice(_ title: String, _ sizing: DeviceStage.Sizing, _ help: String, _ run: @escaping () -> Void) -> some View {
        let chosen = stage.sizing == sizing
        return Button(action: run) {
            Text(title)
                .font(.system(size: 11, weight: chosen ? .semibold : .medium))
                .foregroundStyle(chosen ? Color.primary : Color.secondary)
                .padding(.horizontal, 10)
                .frame(height: Self.height - 4)
                .background(Capsule().fill(Color.primary.opacity(chosen ? 0.12 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A bottom corner of the device: drag it and the device grows or shrinks
/// as a photo would, its shape kept. Double-click: back to the size that
/// fits. Its size shows while it changes.
struct DeviceGrip: View {
    enum Corner { case left, right }
    @ObservedObject var stage: DeviceStage
    let corner: Corner
    @State private var hovering = false

    var body: some View {
        ZStack {
            GripArea(stage: stage, corner: corner)
            // On the toolbar's own ground, so it shows on any background.
            Circle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12)))
                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                .allowsHitTesting(false)
            Canvas { context, size in
                // Three short diagonals in the corner's direction.
                for step in 0..<3 {
                    let reach = CGFloat(step) * 3.5 + 4
                    var line = Path()
                    line.move(to: CGPoint(x: size.width / 2 + 5, y: size.height / 2 + 5 - reach))
                    line.addLine(to: CGPoint(x: size.width / 2 + 5 - reach, y: size.height / 2 + 5))
                    context.stroke(line, with: .color(.primary.opacity(hovering ? 0.9 : 0.6)),
                                   style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                }
            }
            .scaleEffect(x: corner == .left ? -1 : 1, y: 1)
            .allowsHitTesting(false)
        }
        .frame(width: 22, height: 22)
        .onHover { hovering = $0 }
        .help("Drag to scale the device; double-click to fit")
        .accessibilityElement()
        .accessibilityLabel("Scale the device")
        .accessibilityAdjustableAction { direction in
            stage.step(bigger: direction == .increment)
        }
    }

    /// Takes the drag itself, so the window doesn't move instead.
    struct GripArea: NSViewRepresentable {
        let stage: DeviceStage
        let corner: Corner

        final class Area: NSView {
            weak var stage: DeviceStage?
            var corner: Corner = .right
            private var start: (mouse: NSPoint, scale: Double)?

            override var mouseDownCanMoveWindow: Bool { false }
            override func resetCursorRects() {
                if #available(macOS 15, *) {
                    addCursorRect(bounds, cursor: .frameResize(position: corner == .left ? .bottomLeft : .bottomRight,
                                                                directions: .all))
                } else {
                    addCursorRect(bounds, cursor: .crosshair)
                }
            }
            override func mouseDown(with event: NSEvent) {
                guard let stage else { return }
                if event.clickCount == 2 {
                    start = nil
                    stage.fit()
                    return
                }
                start = (NSEvent.mouseLocation, stage.scale)
            }
            override func mouseDragged(with event: NSEvent) {
                guard let stage, let start else { return }
                let now = NSEvent.mouseLocation
                let body = stage.spec.body(landscape: stage.landscape)
                // Outward and down make it bigger; the two directions agree
                // on one size, as the shape is kept.
                let outward = (corner == .right ? now.x - start.mouse.x : start.mouse.x - now.x) / max(body.width, 1)
                let down = (start.mouse.y - now.y) / max(body.height, 1)
                stage.scale(to: start.scale + Double(outward + down) / 2)
            }
            override func mouseUp(with event: NSEvent) { start = nil }
        }

        func makeNSView(context: Context) -> Area {
            let area = Area()
            area.stage = stage
            area.corner = corner
            return area
        }
        func updateNSView(_ nsView: Area, context: Context) {
            nsView.stage = stage
            nsView.corner = corner
        }
    }
}

/// Where a borderless window is dragged from.
struct WindowDragArea: NSViewRepresentable {
    final class Area: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override var mouseDownCanMoveWindow: Bool { true }
    }

    func makeNSView(context: Context) -> NSView { Area() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - the list

struct DeviceListView: View {
    @ObservedObject var preview: DevicePreview
    @ObservedObject var customs: CustomDevices
    @State private var editing: DeviceSpec?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Pick up to \(DevicePreview.limit)").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(preview.stages.count) of \(DevicePreview.limit) showing").font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            List {
                ForEach(DeviceSpec.Family.allCases.filter { $0 != .custom }, id: \.self) { family in
                    Section(family.title) {
                        ForEach(DeviceSpec.presets.filter { $0.family == family }) { row($0) }
                    }
                }
                Section(DeviceSpec.Family.custom.title) {
                    ForEach(customs.all) { spec in
                        HStack(spacing: 4) {
                            row(spec)
                            Button { editing = spec } label: { Image(systemName: "pencil") }
                                .buttonStyle(.borderless).help("Edit \(spec.name)")
                                .accessibilityLabel("Edit \(spec.name)")
                            Button { customs.remove(spec.id) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help("Remove \(spec.name)")
                                .accessibilityLabel("Remove \(spec.name)")
                        }
                    }
                    Button { editing = .blank() } label: { Label("New Device\u{2026}", systemImage: "plus") }
                        .buttonStyle(.borderless)
                }
            }
            .listStyle(.sidebar)
        }
        .frame(minWidth: 300, minHeight: 360)
        .sheet(item: $editing) { spec in
            DeviceEditor(spec: spec) { saved in
                customs.save(saved)
                editing = nil
            } cancel: { editing = nil }
        }
    }

    private func row(_ spec: DeviceSpec) -> some View {
        let open = preview.isOpen(spec)
        return Button { preview.toggle(spec) } label: {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol(spec)).frame(width: 18).foregroundStyle(.secondary)
                Text(spec.name).lineLimit(1)
                Spacer(minLength: 4)
                Text(spec.sizeText).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Image(systemName: open ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(open ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(preview.full && !open)
        .help(open ? "Remove \(spec.name)" : "Show \(spec.name) in the pane")
        .accessibilityValue(open ? "Open" : "Closed")
    }

    static func symbol(_ spec: DeviceSpec) -> String {
        if spec.isDisplay { return "display" }
        if spec.family == .iPad || (spec.family == .custom && spec.agent == .iPad) { return "ipad" }
        return "iphone"
    }
}

/// A device of your own: its size and shape, and who it says it is.
struct DeviceEditor: View {
    @State var spec: DeviceSpec
    let save: (DeviceSpec) -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Form {
                TextField("Name", text: $spec.name)
                TextField("Width", value: $spec.width, format: .number)
                TextField("Height", value: $spec.height, format: .number)
                TextField("Pixel ratio", value: $spec.scale, format: .number)
                TextField("Corner", value: $spec.corner, format: .number)
                TextField("Bezel", value: $spec.bezel, format: .number)
                Picker("Camera", selection: $spec.camera) {
                    ForEach(DeviceSpec.Camera.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Acts as", selection: $spec.agent) {
                    ForEach(DeviceSpec.Agent.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                ColorPicker("Colour", selection: Binding(
                    get: { Color(nsColor: NSColor(deviceHex: spec.colour) ?? .black) },
                    set: { spec.colour = NSColor($0).deviceHex }), supportsOpacity: false)
            }
            .frame(width: 260)
            let shown = spec.cleaned()
            let body = shown.body(landscape: false)
            DeviceShell(spec: shown, landscape: false, scale: min(220 / body.height, 160 / body.width), dark: true) {
                Color(white: 0.16)
            }
            .frame(width: 180, height: 240)
        }
        .padding(20)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Sizes are CSS pixels, as a page sees them.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save") { save(spec.cleaned()) }.keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
    }
}
