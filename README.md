<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Icon/brand/moyur-lockup-white.svg">
    <img src="Icon/brand/moyur-lockup.svg" alt="Moyur" width="320">
  </picture>
</p>

# Moyur

**A calm browser for the Mac, free for personal use.** ময়ূর, Moyur, is the peacock in Bengali. It keeps your tabs in a quiet sidebar or across the top, blocks ads, answers cookie banners with “only necessary”, brings your own VPN, speaks 33 languages, and lets coding agents browse beside you, asking before they press anything that matters.

**[moyur.saswatasg.com](https://moyur.saswatasg.com)**

<a href="https://moyur.saswatasg.com"><img src="site/src/img/og.jpg" alt="A peacock’s train, open, behind the words: The browser that keeps its calm. Moyur." width="840"></a>

## Download

**[Moyur for Apple Silicon or Intel](https://moyur.saswatasg.com/#download)**: open the disk image and drag Moyur to Applications. From then on it updates itself.

- macOS 14 Sonoma or later
- Signed with a Developer ID and notarised by Apple
- Free, with no account

The disk images are also attached to each [release](https://github.com/saswatasg/moyur/releases).

## What it does

- **Calm by design.** The address is always in sight, and the everyday tools are in one ⋮ menu, in the same place whichever side your tabs are on. Every action has a button, nothing shows twice, and Settings is fifteen plain pages with the rare ones a step in, with a hint now and then when there's a quicker way.
- **Every day.** Today on each new tab, Todo in Apple Reminders, Notes beside the page, downloads that pick up again, focus sessions and Read Aloud.
- **Two pages at once.** Drag a tab, link or bookmark to the page's edge to cut the page in two, three or four, or right-click a link and choose Open Link in Split View.
- **Tabs that stay tidy.** Tab groups you can fold, save and reopen, tidy by site or make by dropping one tab on another with ⌥; duplicate tabs closed in one go; any site as an app in your Dock.
- **For building sites.** Device Preview shows a page on up to four phones, tablets and displays at once, in a pane beside the page that stays put in full screen, each shaped like the device, mirrored or on its own, scaled by a drag of the corner like a photo, with the Web Inspector docked under every one. Every developer tool sits in the Develop menu, most on an easy ⌥⌘ key.
- **Pages to keep.** A whole long page as one picture, the page recorded as a video with its sound, and PDFs highlighted and noted, all on your Mac.
- **Private by default.** Ads and trackers blocked, cookie banners answered “only necessary”, a private window (⇧⌘N) that keeps nothing, your own WireGuard VPN, and Touch ID to lock Moyur's windows. No account.
- **Yours.** 33 languages, twelve of them Indian, and nineteen themes, drawn with care: eight arts, Warli and Madhubani among them, eight Indian cities, and plain Light, Dark and Black.
- **Comes with you.** Sync with your own iCloud (tabs, pins, bookmarks, notes, saved tab groups, themes, settings and recent history) and send a tab to your other Mac, or one backup file, with a password if you like, for a new Mac.
- **AI that you choose.** Ask in the side panel, about the page or anything else, with a model on your Mac, a free account or your own key. Tell it to do something and it works in a tab of its own, asking before it buys, sends, posts, deletes or signs in.
- **For coding agents.** Claude Code, Codex, Claude and Cursor connect in a click and browse in tabs and sign-ins of their own. A press that could buy, send, post, delete or sign in waits for your Allow. [How to connect one](https://moyur.saswatasg.com/agents).

## Build it yourself

You need macOS 14 or later, full Xcode (26 or later; the Command Line Tools alone can't build it), Go, and Node.js for `npm`. The first build fetches the ad-blocking lists and the cookie-banner library, so it needs a network once.

```bash
git clone https://github.com/saswatasg/moyur
cd moyur
./build.sh
open build/Moyur.app
```

The build is signed for your Mac only (ad hoc), so on the first launch right-click it and choose Open. It keeps its data in `~/Library/Application Support/Moyur`, the same folder as an installed Moyur.

`MOYUR_DEV=1 ./build.sh` makes a dev build with a yellow icon and a name of its own. `./build.sh release dmg` also makes the disk image. Signing with a Developer ID and notarising (`./build.sh release ship`) need your own certificate and are described at the top of [build.sh](build.sh).

## Where things are

| Folder | What's in it |
| --- | --- |
| `Sources/Moyur` | The browser, in Swift and SwiftUI over WebKit. Moyur's own parts start with `Moyur`: themes, Settings, notes, sync. |
| `Sources/MoyurAgent` | `moyur-agent`, the bridge coding agents run (MCP). |
| `Tunnel` | The VPN helper: WireGuard and a SOCKS5 proxy for Moyur alone, in Go. |
| `Engine` | The small program behind the optional on-device AI. |
| `Tests/MoyurTests` | Unit tests. |
| `Tests/*.py` | Probes that drive a hidden copy of `build/Moyur.app`. |
| `Icon`, `Installer` | The mark, the app icon and the disk image. |
| `site` | [moyur.saswatasg.com](https://moyur.saswatasg.com), built by `site/make.py`. |

## Tests

```bash
swift test
```

The probes each check one part of the app against a build, in a profile of their own that never touches yours:

```bash
python3 Tests/moyur_basics.py
```

`Tests/moyur_shield.py --all` checks the ad blocker and cookie banners, `Tests/agent_compact.py` speaks to `moyur-agent` as a coding agent would, and `Tests/moyur_vpn.py` checks the VPN against a local WireGuard server.

## Contributing

Issues and pull requests are welcome. Say what you saw and what you expected, with the Moyur and macOS versions. For a change to the interface, Moyur's rules are short: every action has a visible button, nothing appears in two places, and Settings stays plain.

Not sure where to start? [Tell us what you found](https://moyur.saswatasg.com/feedback).

## Privacy

Moyur never sends what you browse. Once a week it sends an anonymous usage report, and crash reports as they happen, which can be turned off in Settings › Privacy and security. What it sends and fetches, and why, is on [moyur.saswatasg.com/privacy](https://moyur.saswatasg.com/privacy).

## Licence and credits

From version 1.2.0, Moyur is under the [PolyForm Noncommercial License 1.0.0](LICENSE): free to use, change and share for personal and other noncommercial use. Commercial use (selling it, building it into a paid product, or using it in a business's work) needs a commercial licence; ask at [moyur.saswatasg.com/feedback](https://moyur.saswatasg.com/feedback). Versions up to and including 1.1.0 were released under MIT and stay under it. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists the work Moyur ships with, each under its own licence.

The licence covers the code, not the name Moyur or the feather mark. A noncommercial fork is welcome to the code, under a name and icon of its own: see [TRADEMARKS.md](TRADEMARKS.md).

A change sent to Moyur is taken on the understanding that it may be used in Moyur under this licence and under any commercial licence the copyright holder grants.

The interface and the site were checked against [Unslop](https://github.com/heydamir/unslop) by Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), CC BY 4.0. The mark began from concepts made with [logo-design-skill](https://github.com/kaankiziltug/logo-design-skill).

© 2026 Saswata Subhra Sengupta
