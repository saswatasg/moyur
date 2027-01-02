import SwiftUI

/// Settings › AI and agents › Connect an agent: a button for each agent, ticked
/// once it can use Moyur, on a line under the row's words, and under them
/// a link that copies the lines for any other.
struct AgentConnectChips: View {
    @ObservedObject var prefs: Preferences
    @State private var said: String?
    @State private var busy: AgentConnect.App?
    @State private var refreshed = 0
    @State private var hoveringOther = false

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    var body: some View {
        let _ = refreshed
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(AgentConnect.App.allCases) { app in
                    chip(app)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            other
            if let said {
                Text(said)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .animation(Motion.settle, value: said)
    }

    /// Any other agent: the lines its MCP settings take, copied, as
    /// `moyur connect --print` gives them.
    private var other: some View {
        Button {
            AgentSettingsModel.copy(AgentConnect.snippet())
            said = "Copied the lines for another agent: paste them into its MCP settings (into mcpServers, if it has some already)."
        } label: {
            Text("Another agent? Copy the lines for its settings")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .underline(hoveringOther)
                .contentShape(Rectangle())
        }
        .onHover { hoveringOther = $0 }
        .buttonStyle(.plain)
        .help("Copy the lines any other agent's MCP settings take")
        .accessibilityLabel("Other agent")
    }

    private func chip(_ app: AgentConnect.App) -> some View {
        // Linked to another copy of Moyur: not this one's, so not ticked,
        // and a click links this copy instead of taking Moyur off.
        let other = AgentConnect.elsewhere(app, home: home)
        let on = AgentConnect.connected(app, home: home) && !other
        let here = AgentConnect.present(app, home: home)
        return Button {
            guard busy == nil else { return }
            busy = app
            let home = self.home
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { on ? try AgentConnect.remove(app, home: home) : try AgentConnect.connect(app, home: home) }
                DispatchQueue.main.async {
                    busy = nil
                    refreshed += 1
                    switch result {
                    case .success(let text):
                        said = text
                        if !on { prefs.agents = true }
                    case .failure(let error):
                        said = "\(app.title): \(error.localizedDescription)"
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if busy == app {
                    Ring(size: 9)
                } else {
                    Tick(state: on ? .on : .off)
                }
                Text(app.title)
                    .font(.system(size: 12))
                    .foregroundStyle(on ? Palette.ink : here ? Palette.muted : Palette.faint)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(on ? Palette.wash : .clear, in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Round.button, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Round.button, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(on ? "Take Moyur off \(app.title)'s tools"
              : other ? "\(app.title) is linked to another copy of Moyur. Click to link this one instead"
              : here ? "Let \(app.title) use Moyur" : "\(app.title) doesn't seem to be on this Mac; Moyur can still add itself for when it is")
        .accessibilityLabel(app.title)
        .accessibilityValue(on ? "connected" : other ? "linked to another copy" : "not connected")
    }
}
