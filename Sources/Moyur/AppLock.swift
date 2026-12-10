import LocalAuthentication
import SwiftUI

// Lock Moyur with Touch ID (Moyur 0.3.0), off unless turned on in Settings ›
// Privacy: when Moyur opens, and whenever the Mac's screen locks or sleeps,
// every window is covered until Touch ID (or the Mac's password) says it's
// you. For a shared Mac, where the browser holds more of a person than any
// other app. The pages go on underneath; nothing is closed or forgotten.

@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    nonisolated static let key = "privacy.lock"

    @Published private(set) var locked: Bool
    @Published private(set) var enabled: Bool
    @Published var problem: String?
    private var asking = false

    private init() {
        let on = Store.settings.bool(forKey: Self.key)
        enabled = on
        locked = on
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppLock.shared.lock() }
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.lock() }
        }
    }

    /// Whether this Mac can ask: Touch ID, or at least its password.
    static var possible: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func lock() {
        if enabled { locked = true }
    }

    func unlock() {
        guard locked, !asking else { return }
        asking = true
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L.t("lock.reason")) { ok, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    AppLock.shared.asking = false
                    if ok { AppLock.shared.locked = false }
                }
            }
        }
    }

    /// Settings' switch: turning it on asks first, so nobody locks
    /// themselves out of a Mac that can't ask.
    func set(_ on: Bool) {
        guard on != enabled else { return }
        guard on else {
            enabled = false
            Store.settings.set(false, forKey: Self.key)
            return
        }
        guard Self.possible else {
            problem = L.t("lock.impossible")
            return
        }
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L.t("lock.reason")) { ok, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard ok else { return }
                    AppLock.shared.enabled = true
                    AppLock.shared.problem = nil
                    Store.settings.set(true, forKey: AppLock.key)
                }
            }
        }
    }
}

/// Over everything in a window while Moyur is locked.
struct LockCover: View {
    @ObservedObject private var lock = AppLock.shared

    var body: some View {
        if lock.locked {
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Palette.muted)
                Text(L.t("lock.title"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Pill(L.t("lock.unlock"), filled: true) { lock.unlock() }
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.ground)
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .onAppear { lock.unlock() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L.t("lock.title"))
        }
    }
}
