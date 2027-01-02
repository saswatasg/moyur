import SwiftUI

// What's new, once, after an update.
//
// New features start off, so someone who never opens Settings never meets
// them (a reply on X). The first time a newer version opens, a small card
// shows its new switches, each with a line of what it does and the switch
// itself, and — so nothing gets lost — the switches from earlier versions
// that are still off. Nothing else: few words. Closed, it
// doesn't come back for that version. Not after a fresh install: the welcome
// is for that. Every version's notes are in Settings › General › About and updates › What's New…
//
// A release edits `toggles` (its new switches, marked with its version),
// `releases` (that it has a card) and `notes` (what it brought).
//
// A few switches lead: first on every card, above that version's own, for
// as long as they are off. Sync with iCloud and Handoff do, since 22 Nov
// 2026: on for a new install (SyncDefault.swift), offered here to everyone
// who had Moyur before and never turned them on.

enum WhatsNew {
    /// A switch the card offers: the same setting as in Settings.
    struct Toggle {
        let title: String
        let detail: String
        /// The version it came in.
        let since: String
        let get: @MainActor (Preferences) -> Bool
        let set: @MainActor (Preferences, Bool) -> Void
        /// Whether it can do anything now: a switch that needs another one
        /// on stays off the card until it is.
        var shown: @MainActor (Preferences) -> Bool = { _ in true }
        /// First on every card while it is off, whatever its version.
        var lead = false
    }

    /// The version of a switch Moyur had before its first card, 0.1.0. The
    /// card never offers one as new, nor among the earlier ones still off:
    /// they were there from the start, and would otherwise all come back,
    /// sixty at once, on the first card past their old numbers.
    static let fromTheStart = "0"

    /// A version that has a card.
    struct Release {
        let version: String
    }

    /// Every switch worth meeting, the leading ones first, then oldest
    /// last. The card shows the leading ones still off, this version's, and
    /// the older ones still off. Only switches that are off unless turned
    /// on: the ones on for everyone who never touched them since 25 Nov 2026
    /// (HTTPS first, video keys, smooth wheel, the loading line, unread
    /// counts, swipe back closes, Home tiles, site styles, commands, Capture,
    /// pin folders) left the card then, so turning one off isn't asked about
    /// again.
    static let toggles: [Toggle] = [
        // Leading, in this order (see the top of this file).
        Toggle(title: "Sync with iCloud", detail: "Your tabs, pins, bookmarks and history on your other Macs, end-to-end encrypted.",
               since: fromTheStart, get: { _ in ICloudSync.shared.on },
               set: { _, on in on ? ICloudSync.shared.turnOnOrWait() : ICloudSync.shared.turnOff() },
               // Never beside the folder sync: the two would undo each other.
               shown: { _ in ICloudSync.shared.on || !Sync.shared.on }, lead: true),
        Toggle(title: "Handoff to your iPhone", detail: "The page in front comes up in your iPhone's and iPad's app switcher.",
               since: fromTheStart, get: { $0.handoff }, set: { $0.handoff = $1 }, lead: true),
    ] + (AI.shipped ? [
        Toggle(title: "Moyur's AI", detail: "Ask in the side panel, or about the page you're on. Choose where answers come from there.",
               since: fromTheStart, get: { $0.ai }, set: { $0.ai = $1 }),
    ] : []) + [
        Toggle(title: "Lock Moyur with Touch ID", detail: "When Moyur opens and when your Mac locks, the windows stay covered until Touch ID or your password says it's you.",
               since: "0.3.0", get: { _ in AppLock.shared.enabled }, set: { _, on in AppLock.shared.set(on) },
               shown: { _ in AppLock.possible }),

        Toggle(title: "Double click to rename", detail: "Click on the tab you're on to rename it, as Rename in its menu does, instead of editing its address.",
               since: fromTheStart, get: { $0.tabClickRenames }, set: { $0.tabClickRenames = $1 },
               shown: { !$0.iconColumn }),

        Toggle(title: "Backspace goes back", detail: "⌫ goes back a page and ⇧⌫ forward, when you aren't typing in a field.",
               since: fromTheStart, get: { $0.backspaceGoesBack }, set: { $0.backspaceGoesBack = $1 }),

        Toggle(title: "Return takes the top suggestion", detail: "Return goes to the place on top of the field's list as you type; ↑ lets go of it.",
               since: fromTheStart, get: { $0.returnTakesTop }, set: { $0.returnTakesTop = $1 }),

        Toggle(title: "Links from pins open in a new tab", detail: "A link clicked in a pinned tab opens in a tab of its own, and the pin stays on its page.",
               since: fromTheStart, get: { $0.pinLinksOpenTabs }, set: { $0.pinLinksOpenTabs = $1 }),

        Toggle(title: "Keep the window when its last tab closes", detail: "⌘W on the last, empty tab leaves it there; ⇧⌘W still closes the window.",
               since: fromTheStart, get: { $0.keepWindowAfterLast }, set: { $0.keepWindowAfterLast = $1 }),

        Toggle(title: "Fade scroll bars", detail: "Thin bars over the page that come up as it scrolls and fade when it stops, even with a mouse.",
               since: fromTheStart, get: { $0.scrollbarsFade }, set: { $0.scrollbarsFade = $1 }),

        Toggle(title: "Update ready, in the window", detail: "When a new version is waiting, \"Update ready\" and Restart at the foot of the sidebar, or a pill by the tabs. On; × hides it until the next one.",
               since: fromTheStart, get: { $0.showsUpdateReady }, set: { $0.showsUpdateReady = $1 }),

        Toggle(title: "Touch ID before filling a password", detail: "Touch ID, or your Mac's password, before a saved password goes into a page.",
               since: fromTheStart, get: { $0.asksBeforeFilling }, set: { $0.asksBeforeFilling = $1 }),
        Toggle(title: "Sidebar button", detail: "Beside the window's buttons, it hides the sidebar as ⌃⌘S does.",
               since: fromTheStart, get: { $0.foldButton }, set: { $0.foldButton = $1 }),

        Toggle(title: "⌘T finds your open tabs", detail: "As you type in ⌘T's field, a matching open tab or pin comes first.",
               since: fromTheStart, get: { $0.arcTabPopup }, set: { $0.arcTabPopup = $1 },
               shown: { $0.floatingNewTab }),
        Toggle(title: "One button per space", detail: "Every space beside the bookmarks, one click away.",
               since: fromTheStart, get: { $0.spaceButtons }, set: { $0.spaceButtons = $1 },
               shown: { $0.usesSpaces }),

        Toggle(title: "Always show the address bar", detail: "The page's full address stays in sight, to type in.",
               since: fromTheStart, get: { $0.addressLine }, set: { $0.addressLine = $1 }),
        Toggle(title: "Glass window", detail: "The sidebar and the window's edge as frosted glass over your desktop.",
               since: fromTheStart, get: { $0.glass }, set: { $0.glass = $1 }),
        Toggle(title: "Ask which space a link opens in", detail: "For links from other apps.",
               since: fromTheStart, get: { $0.asksSpaceForLinks }, set: { $0.asksSpaceForLinks = $1 }),
        Toggle(title: "High contrast tab text", detail: "Tab titles in full black or white.",
               since: fromTheStart, get: { $0.highContrastText }, set: { $0.highContrastText = $1 }),

        Toggle(title: "⌘1–⌘9 switch spaces", detail: "The tabs move to ⌃1–⌃9.",
               since: fromTheStart, get: { $0.spacesOnCommand }, set: { $0.spacesOnCommand = $1 },
               shown: { $0.usesSpaces }),
        Toggle(title: "Same tabs in every window", detail: "Every window lists the same open tabs.",
               since: fromTheStart, get: { $0.mirrorsTabs }, set: { $0.mirrorsTabs = $1 }),
        Toggle(title: "⌥-click a link opens it in Split View", detail: "Beside the page you're reading.",
               since: fromTheStart, get: { $0.optionClickSplits }, set: { $0.optionClickSplits = $1 }),
        Toggle(title: "Bounce at the top and bottom", detail: "Pages stretch past their ends and spring back, as in Safari.",
               since: fromTheStart, get: { $0.bounces }, set: { $0.bounces = $1 }),

        Toggle(title: "⌘-click on a pin opens a new tab", detail: "Or takes a page that wandered off into the loose tabs.",
               since: fromTheStart, get: { $0.pinCommandOpensTab }, set: { $0.pinCommandOpensTab = $1 }),

        Toggle(title: "Send links to a space", detail: "Links to the sites you choose open in their space, with its sign-ins.",
               since: fromTheStart, get: { $0.sendsLinksToSpaces }, set: { $0.sendsLinksToSpaces = $1 },
               shown: { $0.usesSpaces }),

        Toggle(title: "Profiles in one window", detail: "A space of another profile opens in the same window, with that profile's sign-ins.",
               since: fromTheStart, get: { $0.profilesInOneWindow }, set: { $0.profilesInOneWindow = $1 }),

        Toggle(title: "Close goes back", detail: "Closing the tab you're on takes you to the one you were on before it, as ⌃Tab would.",
               since: fromTheStart, get: { $0.closeGoesBack }, set: { $0.closeGoesBack = $1 }),

        Toggle(title: "Your Apple passwords", detail: "Accounts from Apple's Passwords app under the sign-in field, with a code from your Mac.",
               since: fromTheStart, get: { $0.applePasswords }, set: { $0.applePasswords = $1 }),
        Toggle(title: "Ask before quitting", detail: "⌘Q asks first, so a slip doesn't close every window.",
               since: fromTheStart, get: { $0.confirmsQuit }, set: { $0.confirmsQuit = $1 }),
        Toggle(title: "Tab numbers while ⌘ is held", detail: "See which tab ⌘1–⌘9 goes to.",
               since: fromTheStart, get: { $0.showsTabShortcuts }, set: { $0.showsTabShortcuts = $1 }),
        Toggle(title: "A sidebar of icons only", detail: "The tabs as icons down the side, nothing that grows under the pointer.",
               since: fromTheStart, get: { $0.sideIcons }, set: { $0.sideIcons = $1 }),
        Toggle(title: "Escape twice to leave full screen", detail: "One Escape stays with the page, a second leaves full screen.",
               since: fromTheStart, get: { $0.escapeTwice }, set: { $0.escapeTwice = $1 }),

        Toggle(title: "Suggestions from your search engine", detail: "Searches suggested as you type. What you type is sent to your engine; never from a private tab.",
               since: fromTheStart, get: { $0.engineSuggests }, set: { $0.engineSuggests = $1 }),
        Toggle(title: "Pins keep their site", detail: "Links elsewhere open in a peek, and ⌘W takes a pin back to its page.",
               since: fromTheStart, get: { $0.pinsKeepSite }, set: { $0.pinsKeepSite = $1 }),
        Toggle(title: "Darken light pages", detail: "While Moyur is dark, pages with no dark look of their own are darkened.",
               since: fromTheStart, get: { $0.darkensPages }, set: { $0.darkensPages = $1 }),
        Toggle(title: "Roomier tabs", detail: "Taller rows and larger titles in the sidebar.",
               since: fromTheStart, get: { $0.roomyTabs }, set: { $0.roomyTabs = $1 }),
        Toggle(title: "New tab in a floating field", detail: "⌘T raises the address field over the page you are on.",
               since: fromTheStart, get: { $0.floatingNewTab }, set: { $0.floatingNewTab = $1 }),

        Toggle(title: "Pinned rows", detail: "Pins as rows with their names, under the squares. Right-click a tab to pin it as a row.",
               since: fromTheStart, get: { $0.listsPins }, set: { $0.listsPins = $1 }),
        Toggle(title: "Start with a fresh window", detail: "Your pinned tabs, tab groups and named tabs, and none of last time's others.",
               since: fromTheStart, get: { $0.startsFresh }, set: { $0.startsFresh = $1 }),

        Toggle(title: "Sidebar on the right", detail: "The tabs down the right edge of the window.",
               since: fromTheStart, get: { $0.sidebar && $0.sidePosition == .right },
               set: { prefs, on in
                   if on { prefs.sidebar = true }
                   prefs.sidePosition = on ? .right : .left
               }),
        Toggle(title: "Videos wait for a click", detail: "Videos don't start by themselves, even without sound.",
               since: fromTheStart, get: { $0.waitsForPlay }, set: { $0.waitsForPlay = $1 }),
        Toggle(title: "Always show the downloads button", detail: "Your downloads one click away, beside the other buttons.",
               since: fromTheStart, get: { $0.alwaysShowsDownloads }, set: { $0.alwaysShowsDownloads = $1 }),

        Toggle(title: "Spaces", detail: "Separate sets of tabs, each with its own sign-ins. ⌃1–⌃9 to switch.",
               since: fromTheStart, get: { $0.usesSpaces }, set: { $0.usesSpaces = $1 }),
        Toggle(title: "A sidebar that hides", detail: "The page takes the whole window; the tabs come out at the edge.",
               since: fromTheStart, get: { $0.sidebar && $0.sideHides },
               set: { prefs, on in
                   if on { prefs.sidebar = true }
                   prefs.sideHides = on
               }),
        Toggle(title: "Bookmarks bar", detail: "Your bookmarks in a row above the page.",
               since: fromTheStart, get: { $0.bookmarksBar }, set: { $0.bookmarksBar = $1 }),
        Toggle(title: "Float the video when you switch apps", detail: "A playing video follows you out into a small window.",
               since: fromTheStart, get: { $0.floatsAway }, set: { prefs, on in if on { prefs.floatOwn = .tabsOrApps } else { prefs.floatsAway = false } }),
        Toggle(title: "Pages at 120 Hz", detail: "Smoother scrolling and animations on screens that can. Uses more battery.",
               since: fromTheStart, get: { $0.fastPages != .never }, set: { $0.fastPages = $1 ? .onPower : .never }),
        Toggle(title: "Scroll with the middle button", detail: "Click the wheel, then move the mouse to scroll, as on Windows.",
               since: fromTheStart, get: { $0.autoScroll }, set: { $0.autoScroll = $1 }),
    ]

    static let releases: [Release] = [
        Release(version: "1.10.0"),
        Release(version: "1.9.0"),
        Release(version: "1.8.1"),
        Release(version: "1.8.0"),
        Release(version: "1.7.2"),
        Release(version: "1.7.1"),
        Release(version: "1.7.0"),
        Release(version: "1.6.1"),
        Release(version: "1.6.0"),
        Release(version: "1.5.1"),
        Release(version: "1.5.0"),
        Release(version: "1.4.2"),
        Release(version: "1.4.1"),
        Release(version: "1.4.0"),
        Release(version: "1.3.0"),
        Release(version: "1.2.0"),
        Release(version: "1.1.0"),
        Release(version: "1.0.2"),
        Release(version: "1.0.1"),
        Release(version: "0.4.0"),
        Release(version: "0.3.2"),
        Release(version: "0.3.1"),
        Release(version: "0.3.0"),
        Release(version: "0.2.0"),
        Release(version: "0.1.0"),
    ]

    /// What a card opened now lists: first the leading switches still off,
    /// then the version's own; under their caption, the earlier ones still
    /// off.
    @MainActor static func rows(for release: Release, prefs: Preferences) -> (leading: [Toggle], own: [Toggle], earlier: [Toggle]) {
        (toggles.filter { $0.lead && !$0.get(prefs) && $0.shown(prefs) },
         toggles.filter { !$0.lead && $0.since == release.version && $0.shown(prefs) },
         toggles.filter { !$0.lead && $0.since != fromTheStart && older($0.since, than: release.version) && !$0.get(prefs) && $0.shown(prefs) })
    }

    /// This version's card, when it has one.
    static var current: Release? { releases.first { $0.version == Updater.version } }

    /// Version strings in order: 1.0.10 after 1.0.9.
    static func older(_ one: String, than other: String) -> Bool {
        let a = one.split(separator: ".").compactMap { Int($0) }
        let b = other.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    private static let seenKey = "whatsnew.seen"

    /// At launch, once: whether the card is due, by what was seen last. Not
    /// on a fresh install (the welcome is up, and this version counts as
    /// seen); otherwise once per version that has a card. Where an update
    /// brings a new welcome, the card comes after it (WelcomePanel.finish):
    /// the welcome says nothing of what changed.
    static func due(seen: String?, version: String, welcoming: Bool, welcomed: Bool) -> (due: Bool, seen: Bool) {
        if welcoming { return (false, !welcomed) }
        return seen == version ? (false, false) : (true, true)
    }

    /// The same for this Mac, written down. Never in a test world unless the
    /// bench asks.
    @MainActor static func due(prefs: Preferences, welcoming: Bool) -> Bool {
        let store = Store.settings
        guard let current, !Store.testing else { return false }
        let answer = due(seen: store.string(forKey: seenKey), version: current.version, welcoming: welcoming, welcomed: prefs.welcomed)
        if answer.seen { store.set(current.version, forKey: seenKey) }
        return answer.due
    }

    /// Moyur › What's New… and the About window's button (idea 968): this
    /// version's card again, exactly as after an update, switches and all.
    /// Nothing is marked: the card was already seen once.
    @MainActor static func showAgain(in browser: Browser) {
        guard current != nil else { return }
        browser.newsShowing = true
    }

    // MARK: - every version's notes

    /// What a version brought, for Settings › General › About and updates › What's New…
    struct Notes {
        let version: String
        let date: String
        /// A sentence or two: what the version is about.
        let headline: String
        let new: [String]
        let better: [String]
        let fixed: [String]
    }

    /// Newest first.
    static let notes: [Notes] = [
        Notes(
            version: "1.10.0", date: "2 January 2027",
            headline: "A new look: tabs that open into the page, nineteen new themes, and a private window.",
            new: [
                "The open tab flows into the page and takes its colour, along the top or down the side. Both layouts now have the same buttons, names and menus.",
                "The page\u{2019}s address is always in sight, in its own row under the tabs or above them in the sidebar, and tabs keep their titles. A more compact look is in Settings \u{203A} Search \u{203A} Address bar.",
                "The everyday tools are in one \u{22EE} menu, in the same place in both layouts, beside Ask Moyur, your extensions and downloads. The dial that chose how much Moyur shows is gone.",
                "Split View is one page cut in two, three or four. Carry a tab over the page and it opens where the tab will go before you let go.",
                "Nineteen themes, drawn for Moyur, in three groups. Art: Moyur Classic, Warli, Pattachitra, Madhubani, Kalamkari, Shatranj, Maya and Hasya. Cities: Kolkata, Delhi, Mumbai, Bengaluru, Chennai, Hyderabad, Ahmedabad and Pune. Plain: Light, Dark and Black.",
                "Private windows, with \u{21E7}\u{2318}N. No extensions, no history, no AI and no iCloud in them, and everything is forgotten when the window closes. They lock after five minutes away.",
                "Page Check looks at a page\u{2019}s speed, accessibility, good practice and search readiness, on your Mac and with no AI, and says how to fix what it finds.",
                "Settings \u{203A} Advanced holds the developer tools and the rare controls, with a way back to normal, or to reset every setting.",
                "A warning when a password you save or fill in is known from a leak. The password never leaves your Mac.",
                "Moyur\u{2019}s own warning before a site known to be dangerous, a reading list in your bookmarks, Secure DNS, and a preview when you point at a tab.",
                "Site Settings, beside the address, shows the quality a video is really playing at.",
                "A new welcome, which says hello in every language Moyur speaks.",
            ],
            better: [
                "Shortcuts you may know from Chrome: \u{2318}D bookmarks the page, \u{2318}S saves it, \u{21E7}\u{2318}B shows the bookmarks bar, and \u{2325}\u{2318}\u{2190} and \u{2325}\u{2318}\u{2192} change tabs. Hiding the tabs is now \u{2303}\u{2318}S. Duplicate Tab is in a tab\u{2019}s right-click menu, with no shortcut until you give it one. Any shortcut you set yourself is kept.",
                "Two fingers sideways go back and forward, links from other apps open as ordinary tabs, and downloads list by their button.",
                "A tab\u{2019}s right-click menu is half as long, with the rest under More.",
                "Closing tabs one after another keeps the cross under the pointer.",
                "Pinned folders work with the tabs along the top too, as buttons that open their list.",
                "Ask Moyur, a button for Moyur\u{2019}s AI.",
                "The + stands clear of the last tab, and you can have several empty new tabs.",
                "The earlier themes gave way to the new ones, and yours moves to the closest. Themes you made yourself are kept, though new ones can\u{2019}t be made.",
            ],
            fixed: [
                "On a video call, changing tabs could freeze your picture for the others.",
                "A download cut short by quitting left a file that looked finished.",
                "After you went on past a certificate warning, the address didn\u{2019}t say Not secure.",
                "Pinning your first tab by dragging it could drop the tab halfway.",
                "In a narrow sidebar, the buttons at the bottom ran past its edge.",
            ]
        ),
        Notes(
            version: "1.9.0", date: "25 December 2026",
            headline: "Settings you can find your way around, and a shorter welcome.",
            new: [
                "Settings is fourteen pages named for what you\u{2019}d look for, like Passwords and autofill or Tabs and startup. What most people change is on the page, and the rest is behind a row with a \u{203A}, with Back to return. Nothing is gone, search finds every setting, and old links to a page still work.",
                "The welcome is four short steps: bring your things over, choose where tabs go, pick a look, and a few last choices.",
                "Get to know Moyur, a list on new tabs after the welcome: five things to try, each with a button that does it or shows you, ticked once you have. Already using Moyur? Turn it on in Settings \u{203A} About Moyur.",
            ],
            better: [
                "Plainer words in Settings: the sidebar is called the sidebar.",
            ],
            fixed: [
                "Sync with iCloud, Handoff, and Back up and restore had lost their switches and buttons in Settings since 1.4.1. They\u{2019}re back, in Settings \u{203A} You and Moyur.",
            ]
        ),
        Notes(
            version: "1.8.1", date: "25 December 2026",
            headline: "Easier to read, and tidier from new tabs to Settings.",
            new: [
                "Every theme has a \u{2022}\u{2022}\u{2022} beside its name, to make a copy to edit or share one of yours. It took a right-click before.",
                "Downloads has an Open Folder button.",
            ],
            better: [
                "Quiet text, like New tab and the notes beside your tools, stands out more in most themes.",
                "On a new tab, your sites sit in the middle, your to-dos and notes stand clear of the theme\u{2019}s picture, and the box says you can search from it.",
                "History, Bookmarks, Downloads and Passwords share one width, and bringing bookmarks or passwords in is one line: another browser, or a file.",
                "VPN and proxy settings are laid out like the rest, and the proxy\u{2019}s Apply shows only when there\u{2019}s something to apply.",
            ],
            fixed: [
                "In a small window, Settings \u{203A} How it looks ran past both sides and cut off its close button.",
                "The proxy\u{2019}s note was cut short after three lines.",
                "The welcome tour pointed to the wrong page for Sync with iCloud.",
            ]
        ),
        Notes(
            version: "1.8.0", date: "24 December 2026",
            headline: "Moyur\u{2019}s own AI, in the side panel: ask it anything, or tell it to do something and watch it work.",
            new: [
                "View \u{203A} Side Panel \u{203A} Moyur, beside Claude, ChatGPT, Gemini and Perplexity. Ask about the page you\u{2019}re on, or anything else.",
                "You choose where answers come from: an AI on this Mac (Ollama or LM Studio), a free account (Gemini, Groq or Mistral), or a key of your own (Anthropic, OpenAI, OpenRouter or another service). Keys stay in this Mac\u{2019}s keychain.",
                "Tell it to do something, like \u{201C}find a red kettle under \u{20B9}1,500\u{201D}, and it does, in a tab of its own that starts signed out, with each step in the list and Stop beside it. It asks before it uses your sign-ins, and before a press that could buy, send, post, delete or sign in. Passwords and card numbers it leaves to you. Settings \u{203A} Tools \u{203A} AI \u{203A} Do things when told turns it off.",
            ],
            better: [
                "Summaries and questions about a page moved from a card over the page into the side panel, where the conversation stays while you browse.",
            ],
            fixed: [
                "A coding agent waiting for your Allow was told nobody had answered after about a minute, though your later yes still went through. It waits for you now.",
            ]
        ),
        Notes(
            version: "1.7.2", date: "17 December 2026",
            headline: "Your passwords locked to this Mac, or kept to move with you: your choice.",
            new: [
                "Settings \u{203A} Privacy and passwords \u{203A} Keep passwords on this Mac only. On, as it comes: saved passwords are in this Mac\u{2019}s own keychain, never synced, and a copy taken to another Mac or a backup opens none of them. Off: they\u{2019}re in your login keychain, which Migration Assistant or a Time Machine restore brings to a new Mac. Changing it moves every saved password.",
            ],
            better: [
                "Passwords you saved before move to the keychain you chose, by themselves. One saved by another app moves the first time you use it.",
                "Importing Safari\u{2019}s export reads its passwords straight from the file, never writing them out on the way.",
                "Settings tidied: the Touch ID lock and Apple Passwords sit with your passwords, the bookmarks bar and the back, forward and reload buttons with the rest of the window, and Ask which space with the other links from other apps.",
            ],
            fixed: []
        ),
        Notes(
            version: "1.7.1", date: "16 December 2026",
            headline: "Back and Forward by key on every page, and a crash at launch gone.",
            new: [],
            better: [
                "The extension Home page choice, for an extension that offers a page for new tabs, is in Settings \u{203A} Tabs and windows \u{203A} New tabs, with the rest of the new tab.",
            ],
            fixed: [
                "\u{2318}[ and \u{2318}] did nothing once you had clicked in a page. They go back and forward again, and with the caret in an editor, such as a Google Doc, they are still its own.",
                "Moyur could quit as it opened, when an extension from the Chrome Web Store was being installed or updated just then.",
                "Usage reports were missing from Settings \u{203A} Privacy and passwords, where What\u{2019}s New and the welcome send you to turn them off. They\u{2019}re there.",
                "With swipes on, a quick swipe back to the page before sometimes did nothing.",
                "Two messages named parts of Settings that aren\u{2019}t there any more.",
            ]
        ),
        Notes(
            version: "1.7.0", date: "16 December 2026",
            headline: "Usage reports that say more about what to fix and make better, still without anything about you.",
            new: [
                "The weekly report now also says, in ranges: how long Moyur was open, how many pages, searches and downloads (never which), the most tabs at once, the month Moyur was set up and the version it came from, which browser things were brought over from, macOS\u{2019}s accessibility switches, what failed by its code, and what agents did by tool name.",
                "Settings \u{203A} Privacy and passwords \u{203A} Usage reports still turns them off, and See what\u{2019}s sent shows the whole report. moyur.saswatasg.com/privacy lists every part.",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "1.6.1", date: "16 December 2026",
            headline: "The Chrome Web Store on every new tab, for adding Chrome extensions.",
            new: [
                "A Chrome Web Store tile among the new tab\u{2019}s sites. Its pages offer Add to Moyur where they say Add to Chrome.",
                "Don\u{2019}t want it? Click Edit sites and its \u{00D7}, or turn off Settings \u{203A} Tabs and windows \u{203A} Chrome Web Store on new tabs. Needs macOS 15.4 or later, like extensions.",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "1.6.0", date: "16 December 2026",
            headline: "Anonymous usage and crash reports, so it\u{2019}s clear what to fix and make better.",
            new: [
                "Once a week Moyur sends an anonymous usage report: its version and macOS\u{2019}s, the kind of Mac, how many tabs and windows (in ranges), how it\u{2019}s set up, and which features were used. Crash and hang reports from macOS go as they come. Never pages, addresses or anything you type, and no identifier that lasts past a month.",
                "Settings \u{203A} Privacy and passwords \u{203A} Usage reports turns them off, and See what\u{2019}s sent shows this week\u{2019}s report exactly as it would go. moyur.saswatasg.com/privacy lists all of it.",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "1.5.1", date: "15 December 2026",
            headline: "Smallest, Fit and 100% under every device, and a welcome tune that is the flute alone.",
            new: [
                "Under every Device Preview device: Smallest, Fit and 100%, one press each. Fit fills the pane, or the screen for a device in a window of its own.",
            ],
            better: [
                "A device is never drawn so small that its page comes out wrong: phones and tablets stop at half size, where text still draws as on the device, and the pane scrolls to a device that needs more room.",
                "The welcome\u{2019}s music is the bansuri\u{2019}s tune alone, without the low drone under it.",
            ],
            fixed: [
                "An iPad fitted into a narrow pane no longer shows its menu over its status bar, its text too large for its page.",
            ]
        ),
        Notes(
            version: "1.5.0", date: "15 December 2026",
            headline: "Devices and the Web Inspector in the window, splits from a link\u{2019}s drag, and a welcome that shows the everyday moves.",
            new: [
                "Device Preview sits in a pane beside the page, follows the tab in front and stays in the window in full screen. Drag the pane\u{2019}s edge to give it room; pop a device out to its own window, and put it back. \u{2325}\u{2318}P shows and hides the pane, with the devices you had.",
                "Drag a link, a bookmark or an address to the left or right edge of the page and it opens beside it, as a pair.",
                "The welcome has a page of everyday moves to try on the spot: split the page, open a link beside it, scale a device and dock the inspector. It shows once after this update and starts from the choices you already made.",
            ],
            better: [
                "The Web Inspector docks under the page, and under a device in the pane, taking part of the height so the page stays in sight.",
                "Scale a device by dragging either bottom corner, with its size in a badge as you go; double-click the corner to fit. The size menu is gone; \u{2318}+, \u{2318}\u{2212} and \u{2318}0 still work.",
                "About Moyur, Mark Up PDF and a popped-out device stay on the full-screen space instead of moving to a desktop of their own.",
            ],
            fixed: [
                "Sound from a closed device or side page stops at once, instead of playing until Moyur quits.",
                "A Web Inspector that once opened in its own window now docks again.",
            ]
        ),
        Notes(
            version: "1.4.2", date: "14 December 2026",
            headline: "A Develop menu with every developer tool on an easy key, and devices you can scale like a photo.",
            new: [
                "A Develop menu in the menu bar holds every developer tool, each on a \u{2325}\u{2318} key: Web Inspector \u{2325}\u{2318}I, JavaScript Console \u{2325}\u{2318}J, Inspect Element \u{2325}\u{2318}C, Page Source \u{2325}\u{2318}U, Device Preview \u{2325}\u{2318}P, Close All Devices \u{21E7}\u{2325}\u{2318}P, Reload Page From Origin \u{2325}\u{2318}R, Empty Caches \u{2325}\u{2318}E and Developer Mode \u{21E7}\u{2325}\u{2318}I.",
                "Scale a Device Preview device like a photo: drag the handle at its corner, pick Fit to Screen, 50%, 75%, 100% or 150% from the size in its bar, or press \u{2318}+, \u{2318}\u{2212} and \u{2318}0 with the device in front. The page keeps the device\u{2019}s own size.",
                "Page Source shows the page\u{2019}s files in the Web Inspector, and Empty Caches clears every page\u{2019}s cached files while cookies and sign-ins stay.",
            ],
            better: [
                "\u{2318}R on a device reloads that device, and the developer items left the View menu for the Develop menu, so nothing shows twice. Shortcuts you changed keep working.",
            ],
            fixed: [
                "A device scaled to half size shows its page at the device\u{2019}s full width.",
            ]
        ),
        Notes(
            version: "1.4.1", date: "14 December 2026",
            headline: "Simpler Settings and a leaner menu bar, the page\u{2019}s tools in the window, and a hint now and then.",
            new: [
                "Settings has nine pages named for what they hold: Basics, How it looks, Tabs and windows, Browsing the web, Privacy and passwords, Sync and backup, Tools, Keyboard and mouse, and Agents. The settings few people change wait under More in each card.",
                "The Tools menu in the window has This Page: Capture Whole Page, Record Page, Device Preview, Add to Dock and Mark Up PDF. The site\u{2019}s menu, from its icon in the address field, has Hide Elements, Hidden on This Site and Edit Site Style.",
                "A hint now and then: one line at the foot of the window when what you\u{2019}re doing has a quicker way, such as two tabs on the same page. Never in your first day, at most one a day, never the same one twice. Settings \u{203A} Basics \u{203A} Show hints now and then turns them off.",
                "The welcome has a page for bigger jobs: tab groups, Device Preview, capture and record, sites as apps, Send Tab, PDF markup, backup and sync, and the blocker, each in a line.",
            ],
            better: [
                "A leaner menu bar: items that were there twice, or that now live in the window, are gone. Copy Address, Copy Clean Link, Copy as Markdown Link and Paste and Go sit together in Edit. Every shortcut still works.",
                "Sync with iCloud, Handoff and Back up and restore have a page of their own, Sync and backup.",
            ],
            fixed: [
                "Dragging a Device Preview window no longer sends it, and the other devices, behind the browser.",
                "The icon beside Connections for each download shows again.",
            ]
        ),
        Notes(
            version: "1.4.0", date: "14 December 2026",
            headline: "Device Preview, tab groups you can save and tidy, web apps in the Dock, and pages you can record.",
            new: [
                "Device Preview\u{2026}, in the View menu: the tab on up to four devices at once (iPhones, iPads, Pixels, Galaxies, widths such as 375 and 390, displays up to 4K, or a device you shape yourself), each in a window of its own drawn like the device. Mirror copies your clicks and typing to every device, Follow keeps pages and scrolling together, Independent leaves each on its own. Every device has the Web Inspector and Inspect an Element.",
                "Save and Close Group, from a group\u{2019}s menu: the tabs close and the group waits in Tabs \u{203A} Saved Groups, on your other Macs too with Sync with iCloud on.",
                "Tidy Tabs into Groups puts loose tabs from the same site into a group named for it, and Close Duplicate Tabs closes pages open twice. Both are in the Tabs menu and the column\u{2019}s right-click menu; \u{21E7}\u{2318}T brings closed ones back.",
                "Hold \u{2325} while dropping a tab on another to put the two in a group.",
                "Add to Dock\u{2026}, in the File menu and a tab\u{2019}s menu: a site as an app of its own in Applications \u{203A} Moyur Apps, opening in its own window and signed in as it is in Moyur.",
                "Mark Up PDF\u{2026}: highlight, underline, strike out and add notes to a PDF, then save a copy, or open it in Preview to sign.",
                "Send Tab To, for your other Macs with Sync with iCloud on: the page opens there behind the tab you\u{2019}re on.",
                "Capture Whole Page takes all of a long page in one click, and Record Page saves the page as a video with its sound to Downloads. Both stay on this Mac.",
            ],
            better: [
                "A folded tab group shows its chevron and how many tabs it holds, even while its tab is in front.",
                "The tools sit in one menu in the top bar by default (Settings \u{203A} Moyur \u{203A} Tools in one menu).",
                "Fewer settings: putting the column away and the Web Inspector\u{2019}s look are one choice each, VPN and proxy moved to Advanced, and the welcome music is off until you turn it on.",
            ],
            fixed: [
                "Updates check again: a hidden test copy could keep a real install from updating.",
            ]
        ),
        Notes(
            version: "1.3.0", date: "13 December 2026",
            headline: "A new Mac gets back what you had in Moyur: through iCloud, or from a backup file.",
            new: [
                "Back up and restore, in Settings \u{203A} Sync and other devices: one file with your spaces, pins, bookmarks, all your history, Notes, open tabs, themes, profiles, extensions and settings. Give it a password and the file is encrypted; leave it empty and it isn\u{2019}t. Restore puts a backup in place and restarts Moyur, keeping what was there in a folder beside Moyur\u{2019}s.",
                "Sync with iCloud now also carries, between Macs, the last 90 days of your history, the themes you made and Moyur\u{2019}s settings. Sign in to the same iCloud on a new Mac, turn sync on, and they come back.",
            ],
            better: [
                "History merges page by page between Macs, and a page you remove, or a history you clear, goes from your other Macs too.",
                "The welcome\u{2019}s Bring Things Over page offers to restore a Moyur backup, and says what iCloud will bring.",
            ],
            fixed: []
        ),
        Notes(
            version: "1.2.0", date: "13 December 2026",
            headline: "Moyur has a new licence: free for personal use, with commercial use by licence.",
            new: [
                "From this version Moyur is under the PolyForm Noncommercial License 1.0.0. You can use it, change it and share it for personal use, and so can schools, charities and other noncommercial groups. Selling Moyur, building it into a paid product or using it in a business\u{2019}s work needs a commercial licence: ask at moyur.saswatasg.com/feedback. Versions up to and including 1.1.0 stay under MIT.",
            ],
            better: [
                "About Moyur and Settings \u{203A} About say what the licence allows in a line, and open the licence and the acknowledgements from two links of their own.",
            ],
            fixed: []
        ),
        Notes(
            version: "1.1.0", date: "12 December 2026",
            headline: "Every theme brings its own art to the new tab, the tools sit beside your tabs, and Settings has fewer switches that did nearly the same thing.",
            new: [
                "Art on every new tab, drawn for each theme in its own colours: Warli\u{2019}s village in a ring dance, a Kolam line looping round its dots, Ajrakh block print, Mor pankh\u{2019}s feathers from the corners, lamps on dark water for Karuna, kites for Hasya, rain on the glass for Monsoon, and more. It keeps to the edges, clear of the greeting and the address field. Plain, Paper, Ink and Pitch black stay plain.",
            ],
            better: [
                "The tools are always at the foot of the tab column, with their names: the second column of tools on the right has gone, and with it the setting for where tools go.",
                "Behind a new tab: Theme art, Your picture or Nothing. A picture you chose before stays. The ten scenic walls, stickers, colours and gradients have made way for the theme art.",
                "Fewer switches that overlapped: Glass is one switch, the \u{2318}T field is one floating field in the middle of the window, the bookmarks bar is Off, Above the page or In the sidebar, and clicking the tab you\u{2019}re on either edits its address or renames it. Choices made before carry over to the nearest one kept.",
            ],
            fixed: []
        ),
        Notes(
            version: "1.0.2", date: "9 December 2026",
            headline: "Send Feedback opens a short form on Moyur\u{2019}s site, instead of an email.",
            new: [],
            better: [
                "Help › Send Feedback, Settings, and Tell Moyur in a site\u{2019}s card open the feedback form at moyur.saswatasg.com/feedback in a tab, with Moyur\u{2019}s version and your macOS version shown on it and a box to leave them out. Leave your email only if you\u{2019}d like a reply.",
            ],
            fixed: [
                "Feedback no longer goes to an email address that had no inbox behind it.",
            ]
        ),
        Notes(
            version: "1.0.1", date: "9 December 2026",
            headline: "Moyur 1.0: notarised by Apple, updates that come to you, a build for Intel Macs, and a home of its own at moyur.saswatasg.com.",
            new: [
                "Moyur for Intel Macs, beside the one for Apple Silicon. Each updates from its own feed.",
                "moyur.saswatasg.com, Moyur\u{2019}s own site: the download, how to connect an agent, and every release\u{2019}s notes since 0.1.0.",
            ],
            better: [
                "Notarised by Apple: Moyur opens on any Mac without a warning, and so does each update.",
                "Updates come to you: Moyur checks moyur.saswatasg.com every hour, fetches a newer build quietly, and it\u{2019}s the one that opens next time, with nothing interrupted meanwhile. Shield\u{2019}s list of sites where blocking breaks the page comes from there too, signed.",
                "An agent\u{2019}s press on an unnamed button whose icon Moyur can\u{2019}t read waits for your Allow when it\u{2019}s in a form, in a dialog, or on a sign-in page.",
            ],
            fixed: []
        ),
        Notes(
            version: "0.4.0", date: "9 December 2026",
            headline: "Coding agents browse in Moyur in tabs and sign-ins of their own, reading pages in about half the words, with a page of Settings for them and a card that says what each is doing.",
            new: [
                "Settings › Agents, a page of its own. Connect Claude Code, Codex, Claude or Cursor with a click, choose where agents sign in, and choose the folders and extra tools they may use. Connect an agent moved here from Settings › Advanced.",
                "Up to four agents at once, each in a tab group and colour of its own, signing in with a profile kept apart from yours. Your own sign-ins only with your yes, each time.",
                "What agents did: each session\u{2019}s steps, kept for 7 days with passwords, codes and card numbers masked. Export or Clear it in Settings › Agents.",
                "The agents\u{2019} card at the foot of the tab column says what each agent is doing, with Pause all, then Disconnect all.",
                "Files an agent\u{2019}s tabs download go into Moyur Agent in your downloads folder, and are never opened.",
                "Extra tools you can give agents in Settings › Agents: what their tabs fetch, their console, recipes for steps that worked, and JavaScript on your own test sites. All are off until you turn them on.",
                "The moyur command connects any agent from Terminal, and an HTTP door on this Mac only lets other programs in with a key.",
            ],
            better: [
                "Agents read pages in about half the words they took before: pages as Markdown, each control on a short line, and menus and footers folded away.",
                "Agents\u{2019} tabs load only what agents need: no images, fonts or video, with ads and trackers blocked. They stay off screen and never take your window.",
                "More presses wait for your Allow: sending a form with a password, card or UPI field, Enter in one, anything on a payment site, and buttons named in Hindi or Bengali.",
                "Cookie banners in agents\u{2019} tabs are always answered \u{201C}only necessary\u{201D}.",
            ],
            fixed: [
                "Moyur\u{2019}s cookie-banner helper filled every site\u{2019}s console with its own messages. It\u{2019}s quiet now.",
            ]
        ),
        Notes(
            version: "0.3.2", date: "6 December 2026",
            headline: "Back and forward where your eye starts, space names that stay off your tabs, and a word when a passkey can\u{2019}t be used yet.",
            new: [],
            better: [
                "Back, forward and reload sit right after the window\u{2019}s buttons. To have them at the far end again, turn off Settings › Advanced › Back, forward and reload on the left.",
                "A space\u{2019}s name shows for a second as you switch to it, under its icon, no longer over your tabs.",
                "Today centres its sites when there are only a few.",
                "Connect an agent, in Settings › Advanced, spots an agent linked to another copy of Moyur, and one click links this one.",
            ],
            fixed: [
                "Passwords you saved before Moyur was renamed went missing from the list under a sign-in box and from Settings › Privacy › Passwords. They\u{2019}re back.",
                "A site\u{2019}s \u{201C}Sign in with a passkey\u{201D} button seemed to do nothing. Moyur now says why at the foot of the window: it can\u{2019}t use your Mac\u{2019}s passkeys until Apple approves it, so sign in with your password for now.",
                "Swiping between spaces, the tabs jumped a little as the new space landed, and New tab slid away with them. Now they land where they came in, under a New tab that stays put, and a quick short flick brings the next space even while Moyur is busy.",
                "With Reduce Motion on and Slide the column in and out on, the column hopped sideways as it began to fade. It fades where it stands.",
                "Moyur\u{2019}s bridge for coding agents told them it was version 0.2.0.",
            ]
        ),
        Notes(
            version: "0.3.1", date: "5 December 2026",
            headline: "Today on every new tab, downloads that pause and pick up again, a pitch-black theme, simpler Settings, and signing in from the side panel.",
            new: [
                "Today on every new tab: your eight most-visited sites from this Mac\u{2019}s history, the ones in your Home bookmarks first; Continue reading, for long pages you left part of the way, opening where you were; your to-dos and latest notes; the tabs open on your iPhone; and how many ads and trackers were blocked this week. Edit sites keeps a site with the pin or hides it with the ×.",
                "Moyur\u{2019}s own downloads: a big file comes in over several connections at once, with its speed and the time left. Pause and Resume pick up where it was, after a dropped connection or quitting Moyur, and three come in at a time while the rest wait their turn. Settings › General › Downloads › Connections for each download.",
                "Pitch black, a theme of pure black with white text and nothing in between. Settings › Look.",
            ],
            better: [
                "Settings is six plain pages: General, Look, Tabs and spaces, Privacy, Tools and Advanced, with no tabs inside them and no More options to open. Everything in the menu bar has its place there by the same name, and search still finds anything.",
                "Typing has its own part of Settings › General: smart quotes and dashes, text replacement, spelling and inline predictions.",
                "Moyur speaks for itself now: the Arc-style setup and the comparisons with other browsers are gone. Bring Things Over still brings your spaces from Arc.",
            ],
            fixed: [
                "Signing in with Google, Apple or Microsoft from a website in the side panel said “Popup was blocked” and never came back. The sign-in window opens now, hands the result back to the site in the panel, and closes, and the panel keeps its page.",
            ]
        ),
        Notes(
            version: "0.3.0", date: "5 December 2026",
            headline: "Fewer ads, a VPN of your own, cookie banners answered for you, and twenty more languages.",
            new: [
                "Block ads and trackers now uses EasyList and EasyPrivacy as well as Moyur's own list. Between updates, a small signed list Moyur checks once a day can let a site that breaks work again, or catch up with YouTube.",
                "Allow ads on a site that needs them, from its site card: For This Visit, until you leave it, or Always, kept in Settings › Privacy where you can take it back.",
                "When a site won't show its page until you allow its ads, a quiet line at the foot of the page says so and opens the site card. Not Now hides it.",
                "A VPN for Moyur alone: bring a WireGuard file from Proton VPN, Mullvad, IVPN or your own server in Settings › Privacy › VPN and proxy, then turn it on from the VPN tool. If the VPN drops, pages wait for it instead of going out without it.",
                "Cookie banners answered “only necessary cookies” for you, on the sites whose banner Moyur knows, and hidden where there's no way to say no. Moyur never says yes for you. Hidden on This Site… lists it, with the way to answer that site's banners yourself.",
                "Open in Chrome, in the File menu and the site card, for a site that won't work in Moyur. It's named after the browser it will use: Chrome, or else Edge, Brave, Firefox or Safari.",
                "Lock Moyur with Touch ID, for a shared Mac: when Moyur opens and when your Mac locks. Settings › Privacy.",
                "Twenty more languages for Moyur's own words: Spanish, French, German, Portuguese, Italian, Russian, Japanese, Korean, Chinese (Simplified and Traditional), Arabic, Turkish, Indonesian, Vietnamese, Thai, Dutch, Polish, Ukrainian, Persian and Swahili. Thirty-three in all.",
            ],
            better: [
                "The language list keeps English first, then the Indian languages, then the rest, each with its English name beside it.",
            ],
            fixed: [
                "With the tabs as a column of icons, Site Information… on a tab you had just pinned opened nothing. It opens the pin's card now.",
                "The names under the Dock's tools fit in every language. A few in Telugu, Tamil, Kannada and Malayalam were cut short.",
            ]
        ),
        Notes(
            version: "0.2.0", date: "4 December 2026",
            headline: "The peacock feather: a new mark and theme, new welcome music, and Todo and Notes beside the page.",
            new: [
                "Todo, kept in Apple Reminders in a list called Moyur, so your to-dos are on your iPhone too. A day in the words becomes the due date: “Call the bank tomorrow”. ⌘U, or its row beside the tabs.",
                "Notes, plain text beside the page: pin them, search them, and with Sync with iCloud on, have them on your other Macs. ⌘J.",
                "⌘E adds a to-do or a note from any page, with its link if you tick Link this page. ⇧⌘E clips the words you've selected to a note that remembers the page.",
                "Mor pankh, the new default theme: feather teal with a gold eye, light and dark.",
                "A new mark: the peacock feather, its gold eye near the tip, on a teal icon.",
                "New welcome music, Bansuri dawn: a bamboo flute in Raag Bhupali over the soft breath of a harmonium.",
            ],
            better: [
                "The browser takes its name, Moyur (ময়ূর, Bengali for peacock), everywhere you see it. Your tabs, spaces, settings and passwords came across as they were.",
            ],
            fixed: []
        ),
        Notes(
            version: "0.1.0", date: "3 December 2026",
            headline: "Moyur's first version: a calm browser that bends to you.",
            new: [
                "Lean to Loaded: one dial, from the page alone to every tool with its name, in the View menu and in Settings › Tools.",
                "Themes: twenty to pick from, and a theme maker in Settings › Look › Theme. Share one as a file or as text.",
                "Thirteen languages for Moyur's own words: English and twelve Indian languages, chosen in the welcome or in Settings › General.",
                "Focus sessions that keep chosen sites quiet, a reminder to take a break, and Read Aloud with the Mac's own voices.",
                "Keyboard Shortcuts: every key at once with ⌘/, or the ⌘ button beside the tabs.",
                "What's playing, beside the tabs or in the Dock: play, pause, mute, float the video over every app, or go to its tab.",
                "Bring Things Over starts with everything ticked, and Choose opens each kind's list: leave out single bookmarks or folders, sites from history or passwords, open tabs, spaces or extensions. Files another browser exported are chosen from the same way.",
                "A new mark: a P drawn as a pen, a peacock's eye for its counter, on a teal icon.",
                "A welcome that shows the way round: the dial, light and dark and the themes, the tools, bringing things over. A quiet raga plays under it, made by Moyur itself, with a switch to turn it off. Help › Welcome Tour shows it again.",
                "Coding agents can browse in tabs of their own while you watch. Connect Claude Code, Codex, Claude or Cursor with one click in Settings › General › About and updates › Developer. They read a page as one short line per control, so they use far fewer tokens.",
                "An agent stops and asks before any press that could buy, send, post, delete or sign in, and it can ask you to do a step only you should, like signing in.",
            ],
            better: [
                "Nothing needs a gesture: Hide Tabs and Show Tabs, Back and Forward and the space buttons do what swipes and the window's edge did. Swipes can be turned on in Settings › Advanced.",
                "With the tabs down the side, New tab is the first row and opens its tab right under it. The tools are a row each at the bottom, and fold into icons only when the tabs need the room.",
                "Settings in short tabs, with what most people never need behind More options.",
                "A calm greeting on every new tab, in your language.",
            ],
            fixed: [
                "Darkened pages: a light paper tile some older sites set behind their text no longer hides it.",
                "Reading Mode reads pages that break their paragraphs with line breaks, leaves a wiki's infobox out, and skips placeholder pictures.",
            ]
        ),
    ]
}

/// The card: what's new in this version, its switches right there, and
/// the earlier ones still off.
struct WhatsNewCard: View {
    let release: WhatsNew.Release
    @ObservedObject var prefs: Preferences
    let close: () -> Void
    let notes: () -> Void
    /// A link from the card (the privacy page), opened in a tab.
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// The leading and earlier switches, read once as the card opens
    /// (WhatsNew.rows): one turned on here stays in the list rather than
    /// vanishing under the hand. The version's own are read as they stand.
    @State private var listed: (leading: [WhatsNew.Toggle], own: [WhatsNew.Toggle], earlier: [WhatsNew.Toggle])?
    /// Sync with iCloud's switch is its own, not a preference's.
    @ObservedObject private var icloud = ICloudSync.shared
    /// Whether this card is the one that says usage reports now go: read as
    /// it opens, and said once (UsageReports.swift).
    @State private var tellsUsage: Bool?

    var body: some View {
        Plate("New in Moyur \(release.version)", width: 460, close: close) {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        let tellingUsage = tellsUsage ?? !UsageReports.shared.told
                        if tellingUsage { usage }
                        // A version with no switches of its own says what
                        // it brought instead, in its notes' words: what's
                        // new, or for a version of fixes alone, what's better.
                        let own = WhatsNew.rows(for: release, prefs: prefs).own
                        let note = WhatsNew.notes.first(where: { $0.version == release.version })
                        if own.isEmpty, !(tellingUsage && release.version == UsageReports.since), let brought = note.map({ $0.new.isEmpty ? $0.better : $0.new }), !brought.isEmpty {
                            Card {
                                ForEach(Array(brought.enumerated()), id: \.offset) { index, line in
                                    if index > 0 { Rule() }
                                    Text(line)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Palette.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                }
                            }
                        }
                        if !(listed?.leading ?? []).isEmpty || !own.isEmpty {
                            rows((listed?.leading ?? []) + own)
                        }
                        if let earlier = listed?.earlier, !earlier.isEmpty {
                            Caption("From earlier versions, in case you missed them")
                                .padding(.top, 6)
                            rows(earlier)
                        }
                    }
                }
                .frame(maxHeight: 470)
                .fixedSize(horizontal: false, vertical: true)
            }
        } foot: {
            HStack {
                Button(action: notes) {
                    Text("Everything that's new…")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(.plain)
                Spacer()
                Pill("Close", filled: true, action: close)
            }
        }
        .onAppear {
            if listed == nil { listed = WhatsNew.rows(for: release, prefs: prefs) }
            if tellsUsage == nil {
                tellsUsage = !UsageReports.shared.told
                UsageReports.shared.markTold()
            }
        }
    }

    /// Usage reports, said once to everyone who had Moyur before them.
    private var usage: some View {
        Card {
            VStack(alignment: .leading, spacing: 5) {
                Text("Anonymous usage reports")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                Text("Moyur now sends anonymous usage and crash reports once a week, to help make it better: your Mac's kind, its settings, which features you use. Never pages, addresses or anything you type.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Button("Privacy Policy") {
                        if let url = URL(string: "https://moyur.saswatasg.com/privacy#usage") { open(url) }
                    }
                    .buttonStyle(.plain)
                    .underline()
                    .foregroundStyle(Palette.ink)
                    Text("· Off in Settings › Privacy and security.")
                        .foregroundStyle(Palette.muted)
                }
                .font(.system(size: 11.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func rows(_ toggles: [WhatsNew.Toggle]) -> some View {
        Card {
            ForEach(Array(toggles.enumerated()), id: \.offset) { index, toggle in
                if index > 0 { Rule() }
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(toggle.title)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                        Text(toggle.detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Switch(on: Binding(get: { toggle.get(prefs) }, set: { toggle.set(prefs, $0) }))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }
}

/// Every version's notes, newest first: Settings › General › About and updates › What's New…
struct ReleaseNotesPanel: View {
    let close: () -> Void

    var body: some View {
        Plate("What's New", width: 560, close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(WhatsNew.notes, id: \.version) { note in
                        version(note)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .listHeight(480)
        }
    }

    private func version(_ note: WhatsNew.Notes) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Moyur \(note.version)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                if !note.date.isEmpty {
                    Text(note.date)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
            }
            Text(note.headline)
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            list("New", note.new)
            list("Better", note.better)
            list("Fixed", note.fixed)
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Palette.faint)
                        Text(line)
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12.5))
                }
            }
        }
    }
}
