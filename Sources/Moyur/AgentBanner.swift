import SwiftUI

// What the window shows of a coding agent (AgentControl). When one
// connects, the question, rising from the foot of the window with the
// page's own questions, in the window it asked in only. Never anything over
// the page after that: while it is allowed, the tab it is working in wears
// a dot on its icon's corner (AgentMark), moving with it from tab to tab and
// gone once it is idle. A card at the foot of the column, drawn as "Update
// ready" is — or a pill at the far end of the strip when the tabs are
// across the top — names each agent and what it is doing, with one button:
// Pause (all), then Disconnect (all), and Resume while paused; File has the
// same, ⌃⌥⌘. for the button. All for as long as one is connected, and gone
// with it. Not on the tab's row, where it covered the title.
//
// Neither the question nor its buttons take the keys: Return never allows,
// and nothing an agent sends reaches these buttons, which only a click of
// yours presses: a press through Accessibility, with no mouse event in the
// window behind it, is ignored (AgentRules.isClick). Mouse events made up by
// another process trusted with Accessibility and input are out of scope.

struct AgentBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        Group {
            // Which window it asked in is the session's to say, once it has
            // said hello: watched there, not here.
            if let session = agents.session {
                AgentSessionBar(session: session, browser: browser, chatHere: browser.panelHere == "Moyur")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: agents.session?.id)
    }
}

private struct AgentSessionBar: View {
    @ObservedObject var session: AgentSession
    let browser: Browser
    /// The chat is in the side panel: what its own session asks is there.
    let chatHere: Bool

    var body: some View {
        if session.browser === browser, session.consent.state == .asking {
            AgentQuestion(session: session)
        } else if session.browser === browser, let pending = session.pending, !(session.inside && chatHere) {
            AgentAskCard(session: session, ask: pending)
        }
    }
}

/// What an allowed agent waits on you for: something only you can do, in
/// its words, with Done and Can't; or a press that could buy, send, post,
/// delete or sign in, with Allow and Don't. Rising from the foot of the
/// window as the question did; only your click answers it.
struct AgentAskCard: View {
    @ObservedObject var session: AgentSession
    let ask: AgentAsk
    /// In the chat, among what it did, rather than over the window's foot.
    var inChat = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 12) {
                // Only when you turned it on in Settings › AI and agents, and
                // never for a payment.
                if ask.siteOffer, case .press(_, let site) = ask.kind {
                    Button { AgentControl.shared.tickSite(session, event: NSApp.currentEvent) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: session.siteTicked ? "checkmark.square.fill" : "square")
                            Text("Allow on \(site) for 10 minutes")
                        }
                        .foregroundStyle(Palette.muted)
                        .contentShape(Rectangle())
                        .background(ClickSpot { session.siteSpot = $0 })
                    }
                }
                Spacer(minLength: 8)
                Button { AgentControl.shared.answerAsk(session, yes: false, event: NSApp.currentEvent) } label: {
                    Text(no)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(ClickSpot { session.noSpot = $0 })
                }
                Button { AgentControl.shared.answerAsk(session, yes: true, event: NSApp.currentEvent) } label: {
                    Text(yes)
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Palette.ink, in: Capsule())
                        .background(ClickSpot { session.yesSpot = $0 })
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: inChat ? .infinity : 420, alignment: .leading)
        .padding(inChat ? 12 : 16)
        .background(inChat ? Palette.wash.opacity(0.6) : Palette.ground, in: RoundedRectangle(cornerRadius: inChat ? 10 : 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: inChat ? 10 : 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(inChat ? 0 : 0.12), radius: 20, y: 6)
        .padding(.horizontal, inChat ? 0 : 16)
    }

    private var icon: String {
        switch ask.kind {
        case .press: return "hand.raised"
        case .personal: return "person.crop.circle"
        case .person: return "person.wave.2"
        case .visit: return "globe"
        }
    }

    private var title: String {
        let who = session.inside ? "Moyur" : "“\(session.client)”"
        switch ask.kind {
        case .person: return "\(who) needs you"
        case .press(let label, _): return "\(who) wants to press “\(label)”"
        case .personal: return session.inside ? "Use your sign-ins for this?" : "\(who) wants to use your own profile"
        case .visit(let site): return "Go to \(site)?"
        }
    }

    private var detail: String {
        switch ask.kind {
        case .person(let text): return text
        case .visit:
            return "You didn't name this site, and an address can carry words from what Moyur has read for you. Allow it if it fits what you asked."
        case .personal where session.inside:
            return "Moyur's tab would be signed in to the websites you're signed in to, for this chat, with a coloured border. "
                + "It still asks before anything that could buy, send, post or delete."
        case .personal:
            return "Its tabs would have your sign-ins and cookies, for this session only, with a coloured border while it lasts. "
                + "Otherwise agents use a profile of their own."
        case .press(_, let site):
            let why = ask.why.isEmpty ? "It could buy, send, post, delete or sign in" : ask.why
            return (site.isEmpty ? "" : "On \(site). ") + why + ", so it waits for you. Only this once."
        }
    }

    private var yes: String {
        if case .person = ask.kind { return "Done" }
        return "Allow"
    }

    private var no: String {
        if case .person = ask.kind { return "Can't Do It" }
        return "Don't"
    }
}

/// Connected, in the chrome: a card at the foot of the column, drawn as
/// "Update ready" is (`.row`), a mark there when the column is icons only
/// (`.icon`), or a pill at the far end of the strip, as the update's
/// (`.door`). Each with Stop.
struct AgentStatus: View {
    enum Style { case row, icon, door }
    @ObservedObject var browser: Browser
    let style: Style
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let here = agents.sessions.filter { $0.browser === browser && $0.consent.state == .allowed }
        if let session = here.first(where: { $0 === agents.session }) ?? here.first {
            AgentStatusFace(session: session, others: here.filter { $0 !== session }, style: style, prefs: browser.prefs)
        }
    }

    /// The card's height in the column: a row's, the line under it saying
    /// what the agent does, a line for each agent more, and a line more for
    /// "Always allowed".
    static func cardHeight(row: CGFloat, agents: Int = 1, auto: Bool) -> CGFloat {
        row + activityLine + CGFloat(max(agents - 1, 0)) * 16 + (auto ? 12 : 0)
    }

    /// The line under the name: what it does, or Paused and Resume.
    static let activityLine: CGFloat = 20

    /// For the column: how tall this window's card is.
    @MainActor static func cardHeight(row: CGFloat, in browser: Browser) -> CGFloat {
        let here = AgentControl.shared.sessions.filter { $0.browser === browser && $0.consent.state == .allowed }
        return cardHeight(row: row, agents: here.count, auto: here.contains { $0.auto })
    }
}

/// An agent's colour: its tab group's, its tabs' marks'.
enum AgentColour {
    static func of(_ index: Int?) -> Color {
        guard let index, Spaces.colours.indices.contains(index), index > 0 else { return .accentColor }
        return Spaces.colours[index]
    }
}

/// One more agent's line on the card: its colour, name and what it does.
private struct AgentOtherLine: View {
    @ObservedObject var session: AgentSession
    let size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(AgentColour.of(session.colour)).frame(width: 6, height: 6)
            Text(AgentWords.withDoing(session))
                .font(.system(size: size))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(Palette.muted)
        }
        // Takes the width it is given, never asks for more: the first line
        // decides how wide the card's words may be.
        .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}

private struct AgentStatusFace: View {
    @ObservedObject var session: AgentSession
    var others: [AgentSession] = []
    let style: AgentStatus.Style
    @ObservedObject var prefs: Preferences
    @ObservedObject private var agents = AgentControl.shared
    @Environment(\.greys) private var greys
    @State private var hovering = false

    var body: some View {
        if session.consent.state == .allowed {
            switch style {
            case .icon:
                Button { AgentControl.shared.pauseOrDisconnect() } label: {
                    Image(systemName: agents.paused ? "xmark.circle" : "pause.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                        .background(ClickSpot { AgentControl.shared.stopButton = $0 })
                }
                .buttonStyle(.plain)
                .shortcutHelp(AgentWords.short(session) + ". " + AgentWords.buttonHelp(several: several, paused: agents.paused),
                              "file.stopAgent")
            case .row: card
            case .door: pill
            }
        }
    }

    private var several: Bool { !others.isEmpty }

    /// Working: its colour; quiet or paused, muted.
    private var mark: some View {
        Image(systemName: "cursorarrow.rays")
            .foregroundStyle(session.busy && !agents.paused ? AgentColour.of(session.colour) : Palette.muted)
    }

    /// The one button: Pause (all), then Disconnect (all). Its words where
    /// there is room, its symbol where there isn't.
    private func button(wide: Bool) -> some View {
        let paused = agents.paused
        let title = wide ? AgentWords.button(several: several, paused: paused) : ""
        return Group {
            if wide {
                CardButton(title: title, act: { AgentControl.shared.pauseOrDisconnect() }) {
                    ClickSpot { AgentControl.shared.stopButton = $0 }
                }
            } else {
                Button { AgentControl.shared.pauseOrDisconnect() } label: {
                    Image(systemName: paused ? "xmark" : "pause.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Palette.ink.opacity(0.8))
                        .frame(width: 22, height: 18)
                        .background(Palette.ground, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                        .contentShape(Capsule())
                        .background(ClickSpot { AgentControl.shared.stopButton = $0 })
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityLabel(AgentWords.button(several: several, paused: paused))
            }
        }
        .shortcutHelp(AgentWords.buttonHelp(several: several, paused: paused), "file.stopAgent")
    }

    private var resume: some View {
        CardButton(title: "Resume", act: { AgentControl.shared.resumeAll() })
            .help("Let the agents go on with what they were doing")
    }

    /// Let in without asking: always said, said out loud for a few seconds.
    private var always: some View {
        Text("Always allowed")
            .font(.system(size: 10, weight: session.justAdmitted ? .medium : .regular))
            .foregroundStyle(session.justAdmitted ? Palette.ink : Palette.muted.opacity(0.8))
            .lineLimit(1)
    }

    /// The first line: the name whole, then the button; the mark first to
    /// go, then the button's words, in a narrow column.
    private func first(mark withMark: Bool, wide: Bool) -> some View {
        HStack(spacing: 8) {
            if withMark { mark.font(.system(size: 12)) }
            Text(session.client)
                .font(.system(size: prefs.sideTitle))
                .lineLimit(1)
                .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : Palette.muted)
            Spacer(minLength: 0)
            button(wide: wide)
        }
    }

    /// Under the name: what it is doing, or Paused with Resume.
    private var doing: some View {
        HStack(spacing: 6) {
            Text(agents.paused ? "Paused" : AgentWords.doing(session))
                .font(.system(size: prefs.sideTitle - 1.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(agents.paused ? Palette.ink.opacity(0.75) : Palette.muted)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            if agents.paused { resume }
        }
        .frame(height: AgentStatus.activityLine)
    }

    /// The column's: each agent and what it does, and the button.
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                first(mark: true, wide: true)
                first(mark: false, wide: true)
                first(mark: true, wide: false)
                first(mark: false, wide: false)
            }
            .frame(height: prefs.sideRow - 8)
            doing
            if session.auto { always.frame(height: 12) }
            ForEach(others) { AgentOtherLine(session: $0, size: prefs.sideTitle - 1).frame(height: 16) }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .frame(height: AgentStatus.cardHeight(row: prefs.sideRow, agents: others.count + 1, auto: session.auto))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hovering ? greys.hover : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering = $0 }
        .help(AgentWords.short(session) + ". " + AgentWords.buttonHelp(several: several, paused: agents.paused))
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: agents.paused)
    }

    /// The strip's: the update's pill, the button at its end.
    private var pill: some View {
        HStack(spacing: 4) {
            mark.font(.system(size: 10, weight: .medium))
            Text(others.isEmpty ? session.client : "\(session.client) +\(others.count)")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(hovering ? Palette.ink : Palette.ink.opacity(0.75))
            Text("·").font(.system(size: 11)).foregroundStyle(Palette.muted)
            Text(agents.paused ? "Paused" : session.auto ? "Always allowed" : AgentWords.doing(session))
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 220, alignment: .leading)
                .foregroundStyle(Palette.muted)
            if agents.paused { resume.padding(.leading, 2) }
            button(wide: true).padding(.leading, 2)
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .padding(.vertical, 2)
        .background(Palette.ground.opacity(hovering ? 1 : 0.6), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(Capsule())
        .fixedSize()
        .onHover { hovering = $0 }
        .help(AgentWords.short(session) + ". " + AgentWords.buttonHelp(several: several, paused: agents.paused))
        .animation(Motion.quick, value: hovering)
    }
}

/// On the icon's corner of an agent's tab, the row's layout never changing
/// for it: while the agent works there, a small dot in the accent colour;
/// otherwise, for as long as the tab is open, a fainter hollow ring, so a
/// tab an agent opened is always told from yours. Each ringed with the row's
/// ground so it reads on any icon.
struct AgentMark: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if tab.agentWorking {
            Circle()
                .fill(AgentColour.of(tab.agentColour))
                .frame(width: 6, height: 6)
                .padding(1.5)
                .background(Circle().fill(Palette.ground))
                .offset(x: 3, y: 3)
                .allowsHitTesting(false)
                .help("A coding agent is working in this tab")
                .transition(.opacity)
        } else if tab.agent {
            Circle()
                .strokeBorder(tab.agentColour == nil ? Palette.muted : AgentColour.of(tab.agentColour), lineWidth: 1)
                .frame(width: 5.5, height: 5.5)
                .padding(1.5)
                .background(Circle().fill(Palette.ground))
                .offset(x: 3, y: 3)
                .allowsHitTesting(false)
                .help("Opened by a coding agent")
        }
    }
}

/// An agent's tab with your own profile: a border in its colour round the
/// page, for as long as it is shown.
struct AgentBorder: View {
    @ObservedObject var tab: Tab
    let corner: CGFloat

    var body: some View {
        if tab.agentPersonal {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(AgentColour.of(tab.agentColour), lineWidth: 3)
                .allowsHitTesting(false)
                .help("An agent is using your own profile in this tab")
        }
    }
}

/// File › Pause All Agents, then Disconnect All Agents (⌃⌥⌘. both), and
/// Resume Agents while paused: there while one is connected.
struct StopAgentMenuItem: View {
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let allowed = agents.sessions.filter { $0.consent.state == .allowed }
        let one = allowed.count == 1 ? allowed.first?.client : nil
        Button(agents.shownIn == nil ? "Pause Agents"
               : one.map { agents.paused ? "Disconnect \($0)" : "Pause \($0)" }
               ?? (agents.paused ? "Disconnect All Agents" : "Pause All Agents")) {
            AgentControl.shared.pauseOrDisconnect()
        }
        .shortcut("file.stopAgent")
        .disabled(agents.shownIn == nil)
        if agents.paused {
            Button("Resume Agents") { AgentControl.shared.resumeAll() }
        }
    }
}

/// What the line says.
enum AgentWords {
    @MainActor
    static func line(_ session: AgentSession) -> String {
        session.busy ? "\(session.client) is using Moyur" : "\(session.client), idle"
    }

    /// Said for a few seconds once let in without asking.
    @MainActor
    static func admitted(_ session: AgentSession) -> String {
        "\(session.client) let in automatically"
    }

    /// In the strip, where there is room for one short line.
    @MainActor
    static func short(_ session: AgentSession) -> String {
        session.auto ? "\(line(session)) · Allowed automatically" : line(session)
    }

    /// What it does now, or did last: "typing in e2c on wikipedia.org".
    @MainActor
    static func doing(_ session: AgentSession) -> String {
        if session.pending != nil { return "waiting for you" }
        if !session.busy { return session.doing.isEmpty ? "idle" : "idle · was \(session.doing)" }
        return session.doing.isEmpty ? "using Moyur" : session.doing
    }

    /// Its name and what it does, on one line.
    @MainActor
    static func withDoing(_ session: AgentSession) -> String {
        AgentControl.shared.paused ? "\(session.client) · paused" : "\(session.client) · \(doing(session))"
    }

    /// The card's one button.
    static func button(several: Bool, paused: Bool) -> String {
        paused ? (several ? "Disconnect all" : "Disconnect") : (several ? "Pause all" : "Pause")
    }

    static func buttonHelp(several: Bool, paused: Bool) -> String {
        paused ? "Disconnect \(several ? "them all" : "it"). Its tabs stay where they are."
            : "Pause \(several ? "them all" : "it"): nothing it asks runs until you resume. Pressed again, disconnects."
    }
}

/// "Claude Code wants to use Moyur", Allow or Don't Allow.
private struct AgentQuestion: View {
    @ObservedObject var session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cursorarrow.rays")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("“\(session.client)” wants to use Moyur")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Ticked only by a fresh click on it, as Allow is pressed.
            Toggle("Let it see my open tabs", isOn: Binding(
                get: { session.wantsTabs },
                set: { _ in AgentControl.shared.toggleTabs(event: NSApp.currentEvent) }))
                .toggleStyle(.checkbox)
                .background(ClickSpot { AgentControl.shared.tabsBox = $0 })
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 23)
            // Offered only for a program its signature names (AgentTrust);
            // otherwise, why not.
            if let why = session.noAlways {
                Text("Can't be remembered: \(why).")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 23)
            } else {
                Toggle("Always allow \(session.client)", isOn: Binding(
                    get: { session.wantsAlways },
                    set: { _ in AgentControl.shared.toggleAlways(event: NSApp.currentEvent) }))
                    .toggleStyle(.checkbox)
                    .background(ClickSpot { AgentControl.shared.alwaysBox = $0 })
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .padding(.leading, 23)
                    .help(alwaysHelp)
            }
            HStack(spacing: 12) {
                Spacer(minLength: 8)
                Button { AgentControl.shared.answer(allow: false, event: NSApp.currentEvent) } label: {
                    Text("Don't Allow")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(ClickSpot { AgentControl.shared.refuseButton = $0 })
                }
                Button { AgentControl.shared.answer(allow: true, event: NSApp.currentEvent) } label: {
                    Text("Allow")
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Palette.ink, in: Capsule())
                        .background(ClickSpot { AgentControl.shared.allowButton = $0 })
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(16)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
        .padding(.horizontal, 16)
    }

    private var alwaysHelp: String {
        guard let launcher = session.launcher else { return "" }
        return "Next time, if it is started by \(launcher.name), signed by \(launcher.who), and calls itself “\(session.client)”, "
            + "it is let in without asking, for 30 days at most and 7 after it was last used, seeing only its own tabs. "
            + "Stop shows as ever, and stopping it asks again next time. Forget it in Settings › AI and agents."
    }

    /// The name is the program's own word for itself; this is macOS's.
    private var detail: String {
        let from = session.program.isEmpty ? "" : "From \(session.program) on this Mac. "
        return from + "It works in tabs of its own while you watch, until you press Stop. "
            + "It never sees passwords, card numbers, private tabs or Settings."
    }
}

/// An AppKit view the size of the control it sits behind, so a click can be
/// checked to have landed on that control (AgentRules.isClick). It takes no
/// clicks itself.
private struct ClickSpot: NSViewRepresentable {
    let made: (NSView) -> Void

    final class Spot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Spot()
        made(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
