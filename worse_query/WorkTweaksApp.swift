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
            // Language default: English (US) is the main language.
            "wt.language": "en-US"
        ])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(WTLangStore.shared)
                // Google Sign-In finishes here: the SDK needs
                // the OAuth redirect URL (subscription screen
                // only — Google login is never an app-wide gate).
                .onOpenURL { url in
                    _ = WSGoogleSignIn.handleOpenURL(url)
                }
        }
    }
}
