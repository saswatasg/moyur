import AppKit
import SwiftUI

/// The welcome's everyday moves (Moyur 1.5): four small scenes, each a move
/// to try right there with the pointer. Nothing in your tabs changes. Until
/// it is tried, each shows itself now and then; with Reduce Motion on they
/// stay still. A tick says which have been tried. Every scene can also be
/// done from VoiceOver's actions.
struct WelcomeMoves: View {
    enum Move: Hashable { case split, beside, scale, inspect }
    @State private var tried: Set<Move> = []

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            card(.split, L.t("moves.split.title"), L.t("moves.split.line"), key: nil) {
                SplitScene { tried.insert(.split) }
            }
            card(.beside, L.t("moves.beside.title"), L.t("moves.beside.line"), key: "\u{2325} click") {
                BesideScene { tried.insert(.beside) }
            }
            card(.scale, L.t("moves.scale.title"), L.t("moves.scale.line"),
                 key: ShortcutStore.shared.key(for: "view.devices")?.display) {
                ScaleScene { tried.insert(.scale) }
            }
            card(.inspect, L.t("moves.inspect.title"), L.t("moves.inspect.line"),
                 key: ShortcutStore.shared.key(for: "view.inspector")?.display) {
                InspectScene { tried.insert(.inspect) }
            }
        }
    }

    private func card<Scene: View>(_ move: Move, _ title: String, _ line: String, key: String?,
                                   @ViewBuilder scene: () -> Scene) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            scene()
                .frame(height: 104)
                .frame(maxWidth: .infinity)
                .background(Palette.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.ink)
                if let key {
                    Text(key)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 4)
                        .frame(height: 16)
                        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.accent)
                    .opacity(tried.contains(move) ? 1 : 0)
                    .accessibilityLabel(L.t("moves.done"))
                    .accessibilityHidden(!tried.contains(move))
            }
            Text(line)
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .animation(Motion.settle, value: tried)
    }
}

// MARK: - the pieces the scenes are drawn with

/// A small window: its frame, a strip along the top, a page below.
private struct MiniFrame: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Palette.ground)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

/// A page: a few grey lines of text, and its letter.
private struct MiniPage: View {
    let letter: String
    var tint: Color = Palette.accent

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(letter).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                    ForEach([0.9, 0.7, 0.8], id: \.self) { share in
                        Capsule().fill(Palette.faint.opacity(0.45)).frame(height: 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .scaleEffect(x: share, anchor: .leading)
                    }
                }
                .padding(7)
            }
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}

/// A tab in the strip.
private struct MiniTab: View {
    let letter: String
    var active = false

    var body: some View {
        Text(letter)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(active ? Palette.ink : Palette.muted)
            .frame(width: 40, height: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(active ? Palette.wash : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}

/// Shows itself every few seconds until it is done, unless motion is
/// reduced: `show` runs, then `hide` a moment later.
private struct Demo: ViewModifier {
    let done: Bool
    let show: () -> Void
    let hide: () -> Void

    func body(content: Content) -> some View {
        content.task(id: done) {
            try? await Task.sleep(nanoseconds: 900_000_000)
            while !Task.isCancelled {
                if !done, !Motion.reduced {
                    withAnimation(.easeInOut(duration: 0.8)) { show() }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    withAnimation(.easeInOut(duration: 0.45)) { hide() }
                }
                try? await Task.sleep(nanoseconds: 2_600_000_000)
            }
        }
    }
}

// MARK: - split: a tab carried to the page's edge

private struct SplitScene: View {
    let done: () -> Void
    @State private var carried: CGSize = .zero
    @State private var ghost = false
    @State private var split = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let page = CGRect(x: 10, y: 30, width: size.width - 20, height: size.height - 40)
            let home = CGPoint(x: 76, y: 18)
            let edge = CGPoint(x: page.maxX - 22, y: page.midY)
            let at = ghost ? edge : CGPoint(x: home.x + carried.width, y: home.y + carried.height)
            let lit = !split && at.x > page.maxX - page.width * 0.36 && at.y > page.minY - 6
            ZStack(alignment: .topLeading) {
                MiniFrame()
                MiniTab(letter: "A", active: true).position(x: 30, y: 18)
                if split {
                    HStack(spacing: 4) {
                        MiniPage(letter: "A")
                        MiniPage(letter: "B", tint: Palette.ink)
                    }
                    .frame(width: page.width, height: page.height)
                    .offset(x: page.minX, y: page.minY)
                    .transition(.opacity)
                } else {
                    MiniPage(letter: "A")
                        .frame(width: page.width, height: page.height)
                        .offset(x: page.minX, y: page.minY)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Palette.accent.opacity(0.22))
                        .frame(width: page.width / 2 - 2, height: page.height)
                        .offset(x: page.midX + 2, y: page.minY)
                        .opacity(lit ? 1 : 0)
                    MiniTab(letter: "B")
                        .scaleEffect(carried == .zero && !ghost ? 1 : 1.08)
                        .shadow(color: .black.opacity(carried == .zero && !ghost ? 0 : 0.2), radius: 4, y: 2)
                        .position(at)
                        .gesture(DragGesture(minimumDistance: 1)
                            .onChanged { carried = $0.translation }
                            .onEnded { _ in
                                if lit {
                                    withAnimation(Motion.settle) { split = true }
                                    done()
                                }
                                withAnimation(Motion.settle) { carried = .zero }
                            })
                        .onHover { inside in if inside { NSCursor.openHand.push() } else { NSCursor.pop() } }
                }
            }
        }
        .modifier(Demo(done: split, show: { ghost = true }, hide: { ghost = false }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("moves.split.title"))
        .accessibilityAction(named: L.t("moves.try")) {
            withAnimation(Motion.settle) { split = true }
            done()
        }
    }
}

// MARK: - a link ⌥-clicked opens beside

private struct BesideScene: View {
    let done: () -> Void
    @State private var split = false
    @State private var ghost = false
    @State private var asked = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                MiniFrame()
                MiniTab(letter: "A", active: true).position(x: 30, y: 18)
                HStack(spacing: 4) {
                    MiniPage(letter: "A")
                        .overlay(alignment: .bottomLeading) { link }
                    if split || ghost {
                        MiniPage(letter: "B", tint: Palette.ink).transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .frame(width: size.width - 20, height: size.height - 40)
                .offset(x: 10, y: 30)
                Text(L.t("moves.hold"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 7).frame(height: 18)
                    .background(Capsule().fill(.regularMaterial))
                    .overlay(Capsule().strokeBorder(Palette.hairline))
                    .position(x: size.width / 2, y: 18)
                    .opacity(asked || ghost ? 1 : 0)
            }
        }
        .modifier(Demo(done: split, show: { ghost = true }, hide: { ghost = false }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("moves.beside.title"))
        .accessibilityAction(named: L.t("moves.try")) {
            withAnimation(Motion.settle) { split = true }
            done()
        }
    }

    private var link: some View {
        Text(L.t("moves.link"))
            .font(.system(size: 10.5, weight: .medium))
            .underline()
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 7).padding(.bottom, 7)
            .contentShape(Rectangle())
            .onTapGesture {
                if NSEvent.modifierFlags.contains(.option) {
                    withAnimation(Motion.settle) { split = true; asked = false }
                    done()
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { asked = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        withAnimation(.easeOut(duration: 0.3)) { asked = false }
                    }
                }
            }
            .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
    }
}

// MARK: - a device scaled by its corner

private struct ScaleScene: View {
    let done: () -> Void
    static let start = 0.78
    @State private var scale = ScaleScene.start
    @State private var from: Double?
    @State private var shown = false
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let phone = CGSize(width: 46, height: 92)
            ZStack {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(white: 0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .overlay(alignment: .top) {
                                    VStack(spacing: 4) {
                                        ForEach([0.8, 0.6, 0.7], id: \.self) { share in
                                            Capsule().fill(Palette.faint.opacity(0.5)).frame(height: 3)
                                                .scaleEffect(x: share, anchor: .leading)
                                        }
                                    }
                                    .padding(6).padding(.top, 6)
                                }
                                .padding(3)
                        )
                        .frame(width: phone.width, height: phone.height)
                    // The corner to drag.
                    Circle()
                        .fill(Palette.ground)
                        .overlay(Circle().strokeBorder(Palette.hairline))
                        .overlay(Image(systemName: "arrow.down.right").font(.system(size: 7, weight: .bold)).foregroundStyle(Palette.muted))
                        .frame(width: 15, height: 15)
                        .offset(x: 7, y: 7)
                        .gesture(DragGesture(minimumDistance: 1)
                            .onChanged { drag in
                                let base = from ?? scale
                                if from == nil { from = base }
                                let grow = Double(drag.translation.width + drag.translation.height) / 140
                                scale = min(1.3, max(0.5, base + grow))
                                shown = true
                            }
                            .onEnded { _ in
                                from = nil
                                if abs(scale - Self.start) > 0.12 { done() }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                                    withAnimation(.easeOut(duration: 0.3)) { shown = false }
                                }
                            })
                        .onHover { inside in if inside { NSCursor.crosshair.push() } else { NSCursor.pop() } }
                }
                .scaleEffect(grown ? 1.05 : scale, anchor: .center)
                Text("\(Int(((grown ? 1.05 : scale) * 100 / Self.start * 0.75).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 7).frame(height: 18)
                    .background(Capsule().fill(.regularMaterial))
                    .overlay(Capsule().strokeBorder(Palette.hairline))
                    .opacity(shown || grown ? 1 : 0)
            }
            .frame(width: size.width, height: size.height)
        }
        .modifier(Demo(done: from != nil || abs(scale - Self.start) > 0.12, show: { grown = true }, hide: { grown = false }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("moves.scale.title"))
        .accessibilityAdjustableAction { direction in
            withAnimation(Motion.settle) { scale = min(1.3, max(0.5, scale + (direction == .increment ? 0.15 : -0.15))) }
            done()
        }
    }
}

// MARK: - the inspector, docked

private struct InspectScene: View {
    let done: () -> Void
    @State private var open = false
    @State private var ghost = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let page = CGRect(x: 10, y: 30, width: size.width - 20, height: size.height - 40)
            ZStack(alignment: .topLeading) {
                MiniFrame()
                MiniTab(letter: "A", active: true).position(x: 30, y: 18)
                MiniPage(letter: "A")
                    .frame(width: page.width, height: page.height)
                    .offset(x: page.minX, y: page.minY)
                // The inspector, docked along the page's bottom.
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(white: 0.18))
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 5) {
                            ForEach(["Elements", "Console", "Sources"], id: \.self) { name in
                                Text(name).font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        .padding(5)
                    }
                    .frame(width: page.width, height: page.height * 0.48)
                    .offset(x: page.minX, y: page.maxY - page.height * 0.48)
                    .opacity(open || ghost ? 1 : 0)
                    .offset(y: open || ghost ? 0 : 10)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(Motion.settle) { open.toggle() }
                if open { done() }
            }
            .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
        }
        .modifier(Demo(done: open, show: { ghost = true }, hide: { ghost = false }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("moves.inspect.title"))
        .accessibilityAction(named: L.t("moves.try")) {
            withAnimation(Motion.settle) { open = true }
            done()
        }
    }
}
