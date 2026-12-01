import CryptoKit
import Foundation

// MARK: - WorkTweaks Premium (v8.0)
//
// Deploy Package via Airlift is free for 2 uses per install,
// then needs Premium. Premium is unlocked with a redeem code
// the user gets from Adnan on WhatsApp after paying Rp 5,000
// via QRIS. Codes are verified OFFLINE with HMAC-SHA256 —
// no server, no account.
//
// Code spec v1 (the private redeem-code generator web uses
// this EXACT spec — do not change the alphabet, the message
// string, or the byte order):
//   alphabet: ABCDEFGHJKMNPQRSTUVWXYZ23456789 (Crockford
//     Base32 without I/L/O/0/1)
//   format: WT-XXXXXX-XXXXXX (12 payload chars: first 6 =
//     random ID, last 6 = tag)
//   tag: HMAC-SHA256(secret, "worktweaks-premium:v1:" + ID),
//     first 4 digest bytes as a big-endian UInt32, then 6
//     chars from the top 30 bits:
//     char[i] = alphabet[(value >> (27 - 5*i)) & 31]
//
// SECRET: never hardcoded in source. The build injects it
// from the GitHub Actions secret REDEEM_SUBSCRIPTIONS (see
// .github/workflows/build-ipa.yml, which writes the
// build-time-only file worse_query/RedeemSecret.swift before
// xcodebuild). With no secret configured the file holds an
// empty string and no code validates (fails closed). The
// secret still ends up in the app binary, so it stops casual
// guessing — not someone who extracts it from the binary.
// The real control is that codes are only issued by Adnan
// over WhatsApp after payment.
//
// NOTE on the alphabet: it holds 31 symbols, so a 5-bit group
// of 31 has no character. The generator retries with a fresh
// random ID when that happens (~1 in 6 generations), so no
// issued code ever needs index 31. Validation matches: a
// recomputed tag containing a 31 group is INVALID (returns
// false) — never a crash, never an out-of-bounds index, no
// invented 32nd character.

enum PremiumRedeem {
    /// The redeem-code secret, injected at build time (see
    /// the note above). Never a literal in committed source.
    private static var secret: String { RedeemSecret.value }

    static let alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

    /// Uppercase, no spaces or dashes: "wt-abc123-def456"
    /// becomes "WTABC123DEF456".
    static func normalized(_ code: String) -> String {
        code.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    /// True when the code is a well-formed WT code whose tag
    /// matches its ID under spec v1.
    static func validate(code: String) -> Bool {
        let n = normalized(code)
        guard n.count == 14, n.hasPrefix("WT") else { return false }
        let payload = String(n.dropFirst(2))
        guard payload.allSatisfy({ alphabet.contains($0) }) else { return false }
        let id = String(payload.prefix(6))
        let tag = String(payload.suffix(6))
        guard let expected = expectedTag(for: id) else { return false }
        return tag == expected
    }

    /// The tag for an ID, or nil when the HMAC's top 30 bits
    /// contain a 5-bit group of 31 (no alphabet character for
    /// it — see the note above). A nil tag never validates.
    static func expectedTag(for id: String) -> String? {
        let message = "worktweaks-premium:v1:" + id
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

// MARK: - Premium state (UserDefaults, survives restarts)

enum PremiumStore {
    /// Free Deploy-via-Airlift uses per install. A reinstall
    /// resets the counter — that is the accepted local-counter
    /// behavior; no device fingerprinting.
    static let freeAirliftUses = 2

    private static let countKey = "wt.airliftDeployCount"
    private static let premiumKey = "wt.premiumUnlocked"
    private static let codeKey = "wt.premiumRedeemCode"

    static var airliftDeployCount: Int {
        get { UserDefaults.standard.integer(forKey: countKey) }
        set { UserDefaults.standard.set(newValue, forKey: countKey) }
    }

    static var isPremium: Bool {
        get { UserDefaults.standard.bool(forKey: premiumKey) }
        set { UserDefaults.standard.set(newValue, forKey: premiumKey) }
    }

    static var redeemedCode: String? {
        get { UserDefaults.standard.string(forKey: codeKey) }
        set { UserDefaults.standard.set(newValue, forKey: codeKey) }
    }

    static var freeUsesLeft: Int { max(0, freeAirliftUses - airliftDeployCount) }

    /// True when this install may deploy via Airlift: Premium,
    /// or a free use still left.
    static var canUseAirliftDeploy: Bool { isPremium || airliftDeployCount < freeAirliftUses }

    /// Counts one successful Deploy-via-Airlift completion.
    /// Callers must only call this when the deploy actually
    /// succeeded — failures never consume a use. Premium users
    /// do not consume free uses.
    static func recordAirliftDeploySuccess() {
        guard !isPremium else { return }
        airliftDeployCount += 1
    }

    /// Validates the code and, on success, unlocks Premium and
    /// remembers the code. Returns false for an invalid code.
    @discardableResult
    static func redeem(code: String) -> Bool {
        guard PremiumRedeem.validate(code: code) else { return false }
        isPremium = true
        redeemedCode = PremiumRedeem.normalized(code)
        return true
    }
}
