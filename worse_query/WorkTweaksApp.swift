import SwiftUI

@main
struct WorkTweaksApp: App {
    init() {
        // mond (mond.swift) registers these defaults; `atomic_write`
        // is mond's "Persist after reboot" — MobileGestalt is rewritten
        // in place on the same inode so iOS does not regenerate the
        // cache (and wipe the tweaks) on reboot/respring.
        UserDefaults.standard.register(defaults: [
            "atomic_write": true,
            // Sound effects on from the very first launch (fix
            // round 10, Task D): the onboarding Next / Get Started
            // taps must sound without the user enabling anything
            // first. SoundEffects.enabled and the Sandbox toggle
            // already default to true; registering here makes the
            // default explicit at app start, before any view
            // reads it. The toggle can still turn sounds off.
            "wt.soundEffectsEnabled": true,
            // Mascots on from the very first launch (fix
            // round 10, Task F follow-up): the corner friends
            // and header friends must show without the user
            // enabling anything first. Every read site already
            // defaults to true (@AppStorage `= true` in
            // SandboxView, WelcomeView, SharedUI, TweaksView
            // and MascotFriends, plus MascotSettings.enabled's
            // `?? true`), but those are per-view fallbacks —
            // no stored value exists until the toggle is
            // touched. Registering here makes the default
            // explicit at app start, before any view reads it,
            // the same as the sound fix above. The toggle can
            // still turn mascots off.
            "wt.mascotsEnabled": true,
            // Language default: English (US) is the main language.
            "wt.language": "en-US"
        ])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(WTLangStore.shared)
        }
    }
}
