import Combine
import GoogleSignIn
import UIKit

// MARK: - Google Sign-In wrapper (subscription only)
//
// The ONLY Google login in the app, used ONLY on the Get
// Subscriptions screen: the user signs in with the Gmail
// they paid with, and the redeem code they enter is
// verified against that Gmail (WSSubscription.swift,
// spec v2). Google login is NEVER an app-wide gate —
// nothing outside GetSubscriptionsView touches this class.
//
// Client IDs (public identifiers, safe in source — the
// same values live in the Google Cloud console, project
// "WorkTweaks Subscription"):
//   iOS client: 928684216747-47eojdatloko1f2sdu5hphqsgn7ksepd
//     .apps.googleusercontent.com
//   URL scheme: com.googleusercontent.apps
//     .928684216747-47eojdatloko1f2sdu5hphqsgn7ksepd
//     (set in project.pbxproj via
//     INFOPLIST_KEY_CFBundleURLTypes, because the project
//     generates its Info.plist). WorkTweaksApp forwards
//     incoming URLs here via .onOpenURL so the SDK can
//     finish the sign-in.
//
// The signed-in Gmail is persisted in UserDefaults
// ("wt.googleEmail") so the subscription screen can show
// it right away, before the SDK finishes restoring the
// previous sign-in. Signing out clears the Gmail — it
// does NOT cancel the subscription tier (the tier is per
// install, stored by SubscriptionStore).

@MainActor
final class WSGoogleSignIn: ObservableObject {
    static let shared = WSGoogleSignIn()

    /// iOS OAuth client ID (public identifier).
    static let clientID = "928684216747-47eojdatloko1f2sdu5hphqsgn7ksepd.apps.googleusercontent.com"

    private static let emailKey = "wt.googleEmail"
    private static let nameKey = "wt.googleDisplayName"

    /// The signed-in Gmail (lowercased), or nil.
    @Published private(set) var email: String?
    @Published private(set) var displayName: String?
    @Published private(set) var isSignedIn = false
    @Published private(set) var isBusy = false
    /// Last sign-in failure, shown on the subscription
    /// screen (English key — translations come later).
    @Published var errorMessage: String?

    private init() {
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: Self.clientID)
        // Show the last known Gmail immediately; the real
        // session is confirmed by restorePreviousSignIn()
        // (called from GetSubscriptionsView.onAppear).
        let savedEmail = UserDefaults.standard.string(forKey: Self.emailKey)
        if let savedEmail, !savedEmail.isEmpty {
            email = savedEmail.lowercased()
            displayName = UserDefaults.standard.string(forKey: Self.nameKey)
            isSignedIn = GIDSignIn.sharedInstance.currentUser != nil
        }
    }

    /// Handles the OAuth redirect URL. Called from
    /// WorkTweaksApp.onOpenURL. Returns true when the URL
    /// belonged to Google Sign-In.
    static func handleOpenURL(_ url: URL) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    /// Starts the Google sign-in flow from the topmost view
    /// controller. On success publishes the Gmail; on
    /// failure publishes errorMessage (cancelled sign-in is
    /// silent — no error shown).
    func signIn() {
        guard !isBusy, let presenter = Self.presentingViewController() else { return }
        isBusy = true
        errorMessage = nil
        GIDSignIn.sharedInstance.signIn(withPresenting: presenter) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                self.isBusy = false
                if let error {
                    // The user backing out of the Google sheet
                    // is not an error worth showing.
                    if (error as NSError).code != GIDSignInError.canceled.rawValue {
                        self.errorMessage = "Google sign-in failed — try again."
                    }
                    return
                }
                guard let user = result?.user else {
                    self.errorMessage = "Google sign-in failed — try again."
                    return
                }
                self.applySignedInUser(user)
            }
        }
    }

    /// Restores the previous Google session, if any (the SDK
    /// keeps the tokens in the keychain). Silent on failure —
    /// the user just signs in again.
    func restorePreviousSignIn() {
        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, _ in
            Task { @MainActor in
                guard let self, let user else { return }
                self.applySignedInUser(user)
            }
        }
    }

    /// Signs out of Google. The subscription tier stays
    /// (it is per install, not per login session).
    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        email = nil
        displayName = nil
        isSignedIn = false
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: Self.emailKey)
        UserDefaults.standard.removeObject(forKey: Self.nameKey)
    }

    private func applySignedInUser(_ user: GIDGoogleUser) {
        let gmail = user.profile?.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        guard !gmail.isEmpty else {
            errorMessage = "Google sign-in returned no Gmail — try again."
            return
        }
        email = gmail
        displayName = user.profile?.name
        isSignedIn = true
        errorMessage = nil
        UserDefaults.standard.set(gmail, forKey: Self.emailKey)
        if let name = displayName {
            UserDefaults.standard.set(name, forKey: Self.nameKey)
        }
    }

    /// The topmost presented view controller of the key
    /// window — the sign-in sheet presents from here.
    private static func presentingViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let window = scene.windows.first(where: { $0.isKeyWindow })
        else { return nil }
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
