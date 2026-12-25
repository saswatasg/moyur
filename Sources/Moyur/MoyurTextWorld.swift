import Foundation

// Moyur's own words by key (Moyur 0.3.0): every word of the twenty languages
// added after the Indian ones, and the Indian languages' words for the groups
// that came after the first two (the blocker, the VPN and the rest). Each
// language is its own file in Words/; `L.gaps` names any key one lacks, or a
// `%@` one drops.
//
// Written by Claude, not yet by native speakers: every language should be
// read by one before a release. Menu and Settings names (View, Help ›
// Welcome Tour, Settings › Privacy and security) stay in English, as the rest of the
// window still is; Apple's own names (Reminders, Touch ID) are the ones
// macOS uses in each language.

extension L {
    static let keyed: [String: [String: String]] = [
        "es": spanish, "fr": french, "de": german, "pt": portuguese, "it": italian,
        "ru": russian, "ja": japanese, "ko": korean, "zh-Hans": chineseSimplified, "zh-Hant": chineseTraditional,
        "ar": arabic, "tr": turkish, "id": indonesian, "vi": vietnamese, "th": thai,
        "nl": dutch, "pl": polish, "uk": ukrainian, "fa": persian, "sw": swahili,
        "hi": hindiLater, "bn": bengaliLater, "mr": marathiLater, "te": teluguLater,
        "ta": tamilLater, "gu": gujaratiLater, "ur": urduLater, "kn": kannadaLater,
        "or": odiaLater, "ml": malayalamLater, "pa": punjabiLater, "as": assameseLater,
    ]
}
