import Combine
import CryptoKit
import Foundation

// MARK: - WorkTweaks Subscriptions (Plus / Pro)
//
// Replaces the old single-tier Premium redeem system
// (PremiumRedeem.swift, deleted): Premium is gone. There
// are two tiers, Plus (Rp 5.000) and Pro (Rp 10.000),
// unlocked by a Gmail-bound redeem code the user gets from
// Adnan after paying manually (QRIS; Adnan verifies the
// payment photo himself, max 1x24 jam). Codes are verified
// OFFLINE with HMAC-SHA256 — no server, no account —
// against the Gmail from the deep link that brings the
// user back from the subscription website (see
// SubscriptionDeepLink below). There is NO Google login in
// the app anymore (round 2, 2026-12-11): login happens on
// the website (https://worktweaks-subscription.vercel.app),
// which returns the user to the app with a
// worktweaks://subscribe?code=...&tier=...&email=...
// link. The app only verifies the code and unlocks the
// tier — it never signs in to Google itself.
//
// Quotas are counters per install, and a use is consumed
// ONLY when the apply / deploy actually SUCCEEDS —
// failures never consume a use. A reinstall resets the
// counters (accepted local-counter behavior; no device
// fingerprinting). Pro never consumes anything (unlimited).
//
//   Airlift deploy:  free 2 per install, then Plus +10
//                    (12 total), Pro unlimited.
//   Normal deploy:   no free use, Plus 20, Pro unlimited.
//                    (Normal deploy used to be free and
//                    unlimited — it is now subscription-only.
//                    See canUseNormalDeploy.)
//   Disable Thermal: free 1, then Plus +3 (4 total),
//                    Pro unlimited.
//   Enable Thermal:  free 1, then unlimited for any
//                    subscriber (Plus or Pro). No per-tier
//                    number was specified — see
//                    ThermalDIFreeUse.Action.plusAdditionalUses.
//   Disable Dynamic Island: free 1, then unlimited for any
//                    subscriber. Same note as Enable Thermal.
//   Daemons (safe list): free 1, then Plus +3 (4 total),
//                    Pro unlimited.
//   Daemons (bigger-saving list): no free use; Plus 2
//                    applies, Pro unlimited.
//   iOS 18 Icon:     no free use, Plus 3, Pro unlimited.
//
// The free uses come FIRST, then the tier quota. One
// counter per feature counts every successful use, so e.g.
// a Plus user's Airlift allowance is 2 free + 10 tier =
// 12 successful deploys, checked as
// count < freeUses + tierQuota.

// MARK: - Tier

enum SubscriptionTier: String, CaseIterable {
    case none
    case plus
    case pro

    /// "Plus" / "Pro". Proper names — never translated.
    var displayName: String {
        switch self {
        case .none: return ""
        case .plus: return "Plus"
        case .pro: return "Pro"
        }
    }

    /// Tier used inside the v2 code message (lowercase).
    var codeValue: String { rawValue }

    /// Rank for upgrade comparisons (none < plus < pro).
    var rank: Int {
        switch self {
        case .none: return 0
        case .plus: return 1
        case .pro: return 2
        }
    }
}

// MARK: - Subscription state + quotas (UserDefaults)

enum SubscriptionStore {
    // MARK: Keys

    /// Active tier: "plus" / "pro", "" (or missing) = none.
    /// Views observe this with @AppStorage("wt.subscriptionTier")
    /// so the UI flips the moment a code redeems.
    static let tierKey = "wt.subscriptionTier"
    static let emailKey = "wt.subscriptionEmail"
    static let codeKey = "wt.subscriptionCode"

    /// Successful-deploy counters. "wt.airliftDeployCount"
    /// is the OLD Premium key, kept on purpose so installs
    /// that already spent free Airlift uses keep their count.
    static let airliftDeployCountKey = "wt.airliftDeployCount"
    static let normalDeployCountKey = "wt.normalDeployCount"
    static let iconPackUseCountKey = "wt.iconPackUseCount"

    // MARK: Quotas

    static let freeAirliftUses = 2
    static let plusAirliftUses = 10
    static let plusNormalDeployUses = 20
    static let plusIconPackUses = 3

    // MARK: Tier state

    static var tier: SubscriptionTier {
        get {
            let raw = UserDefaults.standard.string(forKey: tierKey) ?? ""
            return SubscriptionTier(rawValue: raw) ?? .none
        }
        set {
            UserDefaults.standard.set(newValue == .none ? "" : newValue.rawValue, forKey: tierKey)
        }
    }

    static var hasSubscription: Bool { tier != .none }
    static var isPlus: Bool { tier == .plus }
    static var isPro: Bool { tier == .pro }

    /// The Gmail the redeemed code is bound to (lowercased).
    /// Stored so the subscription screen can show it; the
    /// tier is per install, not per login session — it is
    /// set by the deep-link redeem and stays until a
    /// higher-tier code replaces it.
    static var boundEmail: String? {
        get { UserDefaults.standard.string(forKey: emailKey) }
        set { UserDefaults.standard.set(newValue, forKey: emailKey) }
    }

    static var redeemedCode: String? {
        get { UserDefaults.standard.string(forKey: codeKey) }
        set { UserDefaults.standard.set(newValue, forKey: codeKey) }
    }

    // MARK: - Deploy quotas

    static var airliftDeployCount: Int {
        get { UserDefaults.standard.integer(forKey: airliftDeployCountKey) }
        set { UserDefaults.standard.set(newValue, forKey: airliftDeployCountKey) }
    }

    static var normalDeployCount: Int {
        get { UserDefaults.standard.integer(forKey: normalDeployCountKey) }
        set { UserDefaults.standard.set(newValue, forKey: normalDeployCountKey) }
    }

    /// Successful Airlift deploys still allowed on this
    /// install (nil = unlimited, Pro). Free uses first,
    /// then the tier quota: Plus gets 2 + 10 = 12 total.
    static var airliftUsesLeft: Int? {
        if isPro { return nil }
        let total = freeAirliftUses + (isPlus ? plusAirliftUses : 0)
        return max(0, total - airliftDeployCount)
    }

    /// Free Airlift uses left — the number the App Data
    /// menu row used to show under the old Premium system.
    static var freeAirliftUsesLeft: Int {
        max(0, freeAirliftUses - airliftDeployCount)
    }

    static var canUseAirliftDeploy: Bool {
        airliftUsesLeft.map { $0 > 0 } ?? true
    }

    /// Successful Normal deploys still allowed (nil =
    /// unlimited, Pro). No free use: non-subscribers cannot
    /// deploy via normal at all.
    static var normalDeployUsesLeft: Int? {
        if isPro { return nil }
        if isPlus { return max(0, plusNormalDeployUses - normalDeployCount) }
        return 0
    }

    static var canUseNormalDeploy: Bool {
        normalDeployUsesLeft.map { $0 > 0 } ?? true
    }

    /// Counts one SUCCESSFUL Airlift deploy. Callers must
    /// only call this when the deploy actually succeeded —
    /// failures never consume a use. Pro never counts.
    static func recordAirliftDeploySuccess() {
        guard !isPro else { return }
        airliftDeployCount += 1
    }

    /// Counts one SUCCESSFUL Normal deploy. Same rule as
    /// Airlift: success only, Pro never counts. Called from
    /// DeployView (it observes DeployManager.lastResult —
    /// DeployManager itself is not subscription-aware).
    static func recordNormalDeploySuccess() {
        guard !isPro else { return }
        normalDeployCount += 1
    }

    // MARK: - iOS 18 Icon quota

    static var iconPackUseCount: Int {
        get { UserDefaults.standard.integer(forKey: iconPackUseCountKey) }
        set { UserDefaults.standard.set(newValue, forKey: iconPackUseCountKey) }
    }

    /// Successful icon-pack applies still allowed (nil =
    /// unlimited, Pro). No free use: subscription only.
    static var iconPackUsesLeft: Int? {
        if isPro { return nil }
        if isPlus { return max(0, plusIconPackUses - iconPackUseCount) }
        return 0
    }

    static var canUseIconPack: Bool {
        iconPackUsesLeft.map { $0 > 0 } ?? true
    }

    /// Counts one SUCCESSFUL icon-pack apply (success only,
    /// Pro never counts). Called from WebClipIconPackView.
    static func recordIconPackSuccess() {
        guard !isPro else { return }
        iconPackUseCount += 1
    }

    // MARK: - Redeem

    /// Validates the code against the given Gmail and, on
    /// success, activates its tier. A code for a LOWER tier
    /// than the active one never downgrades (returns
    /// .alreadyHigherTier).
    static func redeem(code: String, email: String) -> SubscriptionRedeemResult {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanEmail.isEmpty else { return .needsEmail }
        guard let codeTier = SubscriptionRedeem.validate(code: code, email: cleanEmail) else {
            return .invalid
        }
        guard codeTier.rank >= tier.rank else { return .alreadyHigherTier }
        tier = codeTier
        boundEmail = cleanEmail
        redeemedCode = SubscriptionRedeem.normalized(code)
        return .success(codeTier)
    }
}

enum SubscriptionRedeemResult {
    case success(SubscriptionTier)
    case invalid
    case needsEmail
    case alreadyHigherTier
}

// MARK: - Gmail-bound redeem codes, spec v2
//
// Code spec v2 (the private redeem-code generator web must
// use this EXACT spec — do not change the alphabet, the
// message string, or the byte order):
//   alphabet: ABCDEFGHJKMNPQRSTUVWXYZ23456789 (Crockford
//     Base32 without I/L/O/0/1 — 31 symbols)
//   format: WT-XXXXXX-XXXXXX (12 payload chars: first 6 =
//     random ID, last 6 = tag). Same shape as v1.
//   message: "worktweaks-subscription:v2:" + tier + ":" +
//     email + ":" + id
//     tier:  "plus" or "pro" (lowercase)
//     email: the buyer's Gmail, lowercased + trimmed
//     id:    the 6-char random ID from the code
//   tag: HMAC-SHA256(secret, message), first 4 digest bytes
//     as a big-endian UInt32, then 6 chars from the top 30
//     bits:
//     char[i] = alphabet[(value >> (27 - 5*i)) & 31]
//
// The tier is NOT printed in the code: verification tries
// "plus" first, then "pro", recomputing the tag with the
// Gmail the user is signed in with. Only the tier the
// generator used produces a matching tag, so the tier is
// recovered from the code itself — a Plus code can never
// validate as Pro (the signed message differs), and a code
// issued for one Gmail never validates for another.
//
// Generator (web, private): pick the tier Adnan sold, pick
// a random 6-char ID from the alphabet, compute the tag for
// (tier, buyer Gmail, ID); if the tag computation hits a
// 5-bit group of 31, retry with a fresh ID (~1 in 6
// generations). Emit WT-<ID>-<TAG>.
//
// SECRET: never hardcoded in source. The build injects it
// from the GitHub Actions secret REDEEM_SUBSCRIPTIONS (see
// .github/workflows/build-ipa.yml, which writes the
// build-time-only file worse_query/RedeemSecret.swift before
// xcodebuild). With no secret configured the file holds an
// empty string and NO code validates (validate returns nil
// before touching HMAC — fail closed; v1 only relied on
// the empty key being unknown, v2 enforces it). The secret
// still ends up in the app binary, so it stops casual
// guessing — not someone who extracts it from the binary.
// The real control is that codes are only issued by Adnan
// after he verifies the payment photo himself.
//
// NOTE on the alphabet (same quirk as v1): it holds 31
// symbols, so a 5-bit group of 31 has no character. The
// generator retries with a fresh random ID when that
// happens (~1 in 6 generations), so no issued code ever
// needs index 31. Validation matches: a recomputed tag
// containing a 31 group is INVALID (returns nil) — never
// a crash, never an out-of-bounds index, no invented 32nd
// character.

enum SubscriptionRedeem {
    /// The redeem-code secret, injected at build time (see
    /// the note above). Never a literal in committed source.
    private static var secret: String { RedeemSecret.value }

    static let alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

    /// Uppercase, no spaces or dashes: "wt-abc123-def456"
    /// becomes "WTABC123DEF456".
    static func normalized(_ code: String) -> String {
        code.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    /// The tier this code unlocks for this Gmail, or nil
    /// when the code is malformed, the secret is missing, or
    /// the tag matches neither tier. Tries Plus, then Pro.
    static func validate(code: String, email: String) -> SubscriptionTier? {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanEmail.isEmpty, !secret.isEmpty else { return nil }
        let n = normalized(code)
        guard n.count == 14, n.hasPrefix("WT") else { return nil }
        let payload = String(n.dropFirst(2))
        guard payload.allSatisfy({ alphabet.contains($0) }) else { return nil }
        let id = String(payload.prefix(6))
        let tag = String(payload.suffix(6))
        for tier in [SubscriptionTier.plus, SubscriptionTier.pro] {
            if let expected = expectedTag(for: id, tier: tier, email: cleanEmail),
               tag == expected {
                return tier
            }
        }
        return nil
    }

    /// The tag for an ID + tier + Gmail, or nil when the
    /// HMAC's top 30 bits contain a 5-bit group of 31 (no
    /// alphabet character for it — see the note above), or
    /// when no secret is configured (fail closed). A nil tag
    /// never validates.
    static func expectedTag(for id: String, tier: SubscriptionTier, email: String) -> String? {
        guard !secret.isEmpty else { return nil }
        let message = "worktweaks-subscription:v2:\(tier.codeValue):\(email):\(id)"
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        let digest = Data(mac)
        guard digest.count >= 4 else { return nil }
        let value = UInt32(digest[0]) << 24 | UInt32(digest[1]) << 16 | UInt32(digest[2]) << 8 | UInt32(digest[3])
        var chars: [Character] = []
        chars.reserveCapacity(6)
        for i in 0..<6 {
            let group = Int((value >> (27 - 5 * i)) & 31)
            guard group < alphabet.count else { return nil }
            chars.append(alphabet[alphabet.index(alphabet.startIndex, offsetBy: group)])
        }
        return String(chars)
    }
}

// MARK: - Temporary compatibility shim (delete me)
//
// DeployManager.swift:763 still calls
// PremiumStore.recordAirliftDeploySuccess() — that file was
// NOT assigned to the subscription worker, so it could not
// be updated here. This shim keeps the app compiling by
// forwarding the one remaining call to the new tier store
// (same success-only semantics). Delete this enum as soon
// as DeployManager.swift calls
// SubscriptionStore.recordAirliftDeploySuccess() directly.
// Nothing else may use PremiumStore: the old redeem system
// (codes, wt.premiumUnlocked, isPremium) is gone.

// MARK: - Subscription deep link (APP -> WEB -> APP)
//
// Round 2 (2026-12-11): Google Sign-In left the app (it
// force-closed on device). The flow is now:
//   app --(Safari)--> https://worktweaks-subscription.vercel.app?tier=plus|pro
//   web: user pays (QRIS), signs in with the Gmail they
//        paid with, Adnan verifies and issues a code
//   web --(worktweaks:// link)--> app: the code is
//        verified here with the SAME spec-v2 HMAC logic
//        (SubscriptionRedeem.validate, above — nothing
//        reimplemented) and the tier unlocks.
//
// Link shape (built by the website):
//   worktweaks://subscribe?code=WT-XXXXXX-XXXXXX&tier=plus|pro&email=xxx@gmail.com
// The scheme is registered in project.pbxproj
// (INFOPLIST_KEY_CFBundleURLTypes, "worktweaks") AND
// re-injected by the CI workflow with PlistBuddy (the
// pbxproj entry alone did not survive into the 001d7d6c
// IPA's Info.plist — see build-ipa.yml).
//
// Safety: unknown schemes / hosts and links with missing
// parameters are ignored silently — never a crash, never
// a stray alert. Only a well-formed subscribe link with
// all three parameters produces a notice (success or a
// specific error). The tier param is cross-checked against
// the tier the code itself validates to: a Plus code
// handed back with tier=pro is rejected, never silently
// upgraded. A lower-tier code never downgrades an active
// tier (SubscriptionStore.redeem enforces that).

@MainActor
final class SubscriptionDeepLinkHandler: ObservableObject {
    static let shared = SubscriptionDeepLinkHandler()

    /// The subscription website (same URL the intro and the
    /// Get Subscriptions cards open in Safari).
    static let webBaseURL = "https://worktweaks-subscription.vercel.app"

    /// One notice for RootView to show as an alert. Nil =
    /// no notice (including every safely-ignored URL).
    struct Notice {
        let title: String
        let message: String
    }

    @Published var notice: Notice?

    private init() {}

    /// Handles an incoming URL. Only worktweaks://subscribe
    /// links do anything; everything else is ignored.
    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "worktweaks",
              url.host?.lowercased() == "subscribe",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return }
        let query = components.queryItems ?? []
        func value(_ name: String) -> String? {
            query.first(where: { $0.name == name })?.value
        }
        // Incomplete link: ignore safely (no crash, no
        // alert) — the website always sends all three.
        guard let code = value("code"), !code.isEmpty,
              let email = value("email"), !email.isEmpty
        else { return }
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanEmail.isEmpty else { return }

        // The tier the code itself validates to (nil = the
        // code is wrong for this Gmail, or malformed).
        guard let codeTier = SubscriptionRedeem.validate(code: code, email: cleanEmail) else {
            if isMalformed(code) {
                show(title: "Invalid code",
                     message: "That code doesn't look right — check the code and try again, or chat Adnan.")
            } else {
                show(title: "Code doesn't match this Gmail",
                     message: "This code was not issued for \(cleanEmail) — open the link from the website while signed in with the Gmail you paid with, or chat Adnan.")
            }
            return
        }
        // The website also states the tier it sold: it must
        // agree with the tier the code validates to.
        if let tierParam = value("tier"),
           let statedTier = SubscriptionTier(rawValue: tierParam.lowercased()),
           statedTier != codeTier {
            show(title: "Code and tier don't match",
                 message: "This code unlocks \(codeTier.displayName), not \(statedTier.displayName) — open the link from the website again, or chat Adnan.")
            return
        }
        switch SubscriptionStore.redeem(code: code, email: cleanEmail) {
        case .success(let tier):
            show(title: "\(tier.displayName) activated",
                 message: "\(tier.displayName) is now active — thank you! Your code is bound to \(cleanEmail).")
        case .alreadyHigherTier:
            show(title: "You already have a higher tier",
                 message: "This code unlocks \(codeTier.displayName), but you already have \(SubscriptionStore.tier.displayName) active.")
        case .invalid:
            // validate() above already passed, so this is
            // unreachable in practice — kept for exhaustiveness.
            show(title: "Invalid code",
                 message: "That code doesn't look right — check the code and try again, or chat Adnan.")
        case .needsEmail:
            // Unreachable: the email was guarded non-empty
            // above. Never a crash, just no notice.
            return
        }
    }

    /// True when the code cannot even be a v2 code (wrong
    /// length / prefix / characters) — as opposed to a
    /// well-formed code that simply isn't for this Gmail.
    private func isMalformed(_ code: String) -> Bool {
        let n = SubscriptionRedeem.normalized(code)
        guard n.count == 14, n.hasPrefix("WT") else { return true }
        let payload = String(n.dropFirst(2))
        return !payload.allSatisfy({ SubscriptionRedeem.alphabet.contains($0) })
    }

    private func show(title: String, message: String) {
        // Translate at notice time, like GetSubscriptionsView
        // did for its redeem messages — the alert shows the
        // final text as-is.
        let lang = WTLangStore.shared
        notice = Notice(title: lang.tr(title), message: lang.tr(message))
    }
}

enum PremiumStore {
    static func recordAirliftDeploySuccess() {
        SubscriptionStore.recordAirliftDeploySuccess()
    }
}
