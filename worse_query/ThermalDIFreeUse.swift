import Foundation

// MARK: - Thermal / Dynamic Island free-use limits (v8.0)
//
// Disable Thermal, Enable Thermal, and Disable Dynamic
// Island are each FREE ONLY 1 time (one free use each,
// counted separately per action). After that one free use,
// the action is locked behind the subscription — unlimited
// use requires an active Premium subscription.
//
// This reuses the existing Premium system exactly
// (PremiumRedeem.swift): Premium state is
// PremiumStore.isPremium (UserDefaults "wt.premiumUnlocked",
// unlocked by a WT-XXXXXX-XXXXXX redeem code, HMAC-SHA256
// spec v1, Rp 5,000 manual QRIS). Nothing here invents a
// new payment system, and nothing here touches the Deploy
// counter ("wt.airliftDeployCount", 2 free Airlift deploys).
//
// Counters follow the Deploy counter pattern: a plain
// UserDefaults integer per action, counted only on a
// SUCCESSFUL run (failures never consume a use), and a
// reinstall resets the counters — the same accepted
// local-counter behavior as the Airlift counter. Premium
// users never consume free uses.
//
// Gate enforcement: callers MUST check
// ThermalDIFreeUse.canUse(_:) at the action entry point
// (the menu button that starts the action) and open Get
// Subscriptions instead of running when it is false —
// the same pattern as DeployView.swift's Airlift button
// ("if method == .airlift && !PremiumStore.canUseAirliftDeploy
// { showSubscriptions = true }"). Hiding the row is not
// enough; the gate lives on the button that runs the action.

enum ThermalDIFreeUse {

    /// Free uses per action. One per action, not shared.
    static let freeUsesPerAction = 1

    /// One gated action. Each has its own counter.
    enum Action: String, CaseIterable {
        case disableThermal
        case enableThermal
        case disableDynamicIsland

        /// UserDefaults key for this action's use counter.
        /// Same "wt." prefix and naming style as the Deploy
        /// counter ("wt.airliftDeployCount").
        var countKey: String {
            switch self {
            case .disableThermal: return "wt.disableThermalUseCount"
            case .enableThermal: return "wt.enableThermalUseCount"
            case .disableDynamicIsland: return "wt.disableDynamicIslandUseCount"
            }
        }

        /// The exact English tr() key describing this
        /// action's limit, shown on the Subscriptions page
        /// and in the paywall notice. Translations are
        /// handled elsewhere — these keys stay English here.
        var limitMessageKey: String {
            switch self {
            case .disableThermal:
                return "Disable Thermal is free 1 time. After that, you need an active subscription for unlimited use."
            case .enableThermal:
                return "Enable Thermal is free 1 time. After that, you need an active subscription for unlimited use."
            case .disableDynamicIsland:
                return "Disable Dynamic Island is free 1 time. After that, you need an active subscription for unlimited use."
            }
        }
    }

    /// Uses of this action already spent on this install.
    static func uses(for action: Action) -> Int {
        UserDefaults.standard.integer(forKey: action.countKey)
    }

    /// Free uses left for this action (0 or 1).
    static func freeUsesLeft(for action: Action) -> Int {
        max(0, freeUsesPerAction - uses(for: action))
    }

    /// True when this install may run this action: Premium,
    /// or the one free use is still unspent.
    static func canUse(_ action: Action) -> Bool {
        PremiumStore.isPremium || uses(for: action) < freeUsesPerAction
    }

    /// Counts one SUCCESSFUL run of this action. Callers
    /// must only call this when the action actually
    /// succeeded — a failed or cancelled run never consumes
    /// the free use. Premium users do not consume free uses.
    static func recordSuccess(for action: Action) {
        guard !PremiumStore.isPremium else { return }
        UserDefaults.standard.set(uses(for: action) + 1, forKey: action.countKey)
    }

    // MARK: - Row subtitles (exact tr() keys)

    /// "1 free use left" while the free use is unspent,
    /// "Free use used" once it is spent. Shown under the
    /// action's menu row while the user is not premium —
    /// same pattern as AppDataView's "Free Airlift deploys
    /// left: %d of 2" line. Pass through wtLang.tr(...).
    static func freeUseLabelKey(for action: Action) -> String {
        freeUsesLeft(for: action) > 0 ? "1 free use left" : "Free use used"
    }

    /// Shown when the paywall opens for a spent action.
    /// Pass through wtLang.tr(...).
    static let paywallMessageKey = "You have used your 1 free use. Subscribe for unlimited use."
}
