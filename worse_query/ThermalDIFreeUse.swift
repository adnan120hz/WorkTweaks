import Foundation

// MARK: - Thermal / Dynamic Island / Daemons free-use + tier quotas
//
// Disable Thermal, Enable Thermal, Disable Dynamic Island,
// and Daemons (the safe/small-saving list) are each FREE
// ONLY 1 time (one free use each, counted separately per
// action). After that one free use, the action needs a
// subscription — Plus or Pro (SubscriptionStore,
// WSSubscription.swift). The Daemons bigger-saving list has
// NO free use at all: Plus gets 2 applies, Pro unlimited.
//
// Tier quotas (successful runs only; see WSSubscription.swift
// for the full quota table):
//   Disable Thermal:        Plus +3 uses after the free use
//                           (4 total), Pro unlimited.
//   Enable Thermal:         unlimited for any subscriber.
//                           No per-tier number was specified
//                           for this action — it keeps the old
//                           "subscription = unlimited" rule.
//   Disable Dynamic Island: unlimited for any subscriber.
//                           Same note as Enable Thermal.
//   Daemons (safe list):    Plus +3 uses after the free use
//                           (4 total), Pro unlimited — the
//                           Disable Thermal shape.
//   Daemons (bigger-saving list): NO free use; Plus 2
//                           applies, Pro unlimited. Counted
//                           only when an apply actually
//                           changes the bigger-saving
//                           selection (engine-owned, see
//                           WSRestoreEngine).
// Pro is unlimited for every action here.
//
// Counters follow the Deploy counter pattern: a plain
// UserDefaults integer per action, counted only on a
// SUCCESSFUL run (failures never consume a use), and a
// reinstall resets the counters — the same accepted
// local-counter behavior as the Airlift counter. The free
// use comes first, then the tier quota: one counter counts
// every successful use, checked as
// uses < action.freeUses + plusAdditionalUses (Plus) or
// unlimited (Pro, or a subscriber-only action).
//
// Gate enforcement: callers MUST check
// ThermalDIFreeUse.canUse(_:) at the action entry point
// (the menu button that starts the action) and open Get
// Subscriptions instead of running when it is false —
// the same pattern as DeployView.swift's Apply button.
// Hiding the row is not enough; the gate lives on the
// button that runs the action. This file's API is
// unchanged on purpose: ThermalDynamicIslandViews.swift
// (not owned here) calls canUse(_:) and
// recordSuccess(for:) — it must keep compiling untouched.

enum ThermalDIFreeUse {

    /// One gated action. Each has its own counter.
    enum Action: String, CaseIterable {
        case disableThermal
        case enableThermal
        case disableDynamicIsland
        /// Daemons Apply overall (the safe/small-saving list
        /// rides on this counter).
        case daemons
        /// Daemons bigger-saving list changes. No free use.
        case daemonsBiggerSaving

        /// Free uses for this action, before any subscription
        /// quota. One per action, not shared — except the
        /// bigger-saving daemons, which have none.
        var freeUses: Int {
            switch self {
            case .disableThermal, .enableThermal, .disableDynamicIsland, .daemons:
                return 1
            case .daemonsBiggerSaving:
                return 0
            }
        }

        /// UserDefaults key for this action's use counter.
        /// Same "wt." prefix and naming style as the Deploy
        /// counter ("wt.airliftDeployCount").
        var countKey: String {
            switch self {
            case .disableThermal: return "wt.disableThermalUseCount"
            case .enableThermal: return "wt.enableThermalUseCount"
            case .disableDynamicIsland: return "wt.disableDynamicIslandUseCount"
            case .daemons: return "wt.daemonsUseCount"
            case .daemonsBiggerSaving: return "wt.daemonsBiggerSavingUseCount"
            }
        }

        /// Extra successful uses a Plus subscription adds
        /// after the free use. nil = unlimited for any
        /// subscriber (Plus or Pro). Pro is unlimited for
        /// every action regardless of this value.
        var plusAdditionalUses: Int? {
            switch self {
            case .disableThermal: return 3
            case .enableThermal: return nil
            case .disableDynamicIsland: return nil
            case .daemons: return 3
            case .daemonsBiggerSaving: return 2
            }
        }

        /// The exact English tr() key describing this
        /// action's limit, shown on the Subscriptions page
        /// and in the paywall notice. Translations are
        /// handled elsewhere — these keys stay English here.
        var limitMessageKey: String {
            switch self {
            case .disableThermal:
                return "Disable Thermal is free 1 time. Plus gives 3 more uses; Pro is unlimited."
            case .enableThermal:
                return "Enable Thermal is free 1 time. After that, you need an active subscription for unlimited use."
            case .disableDynamicIsland:
                return "Disable Dynamic Island is free 1 time. After that, you need an active subscription for unlimited use."
            case .daemons:
                return "Daemons is free 1 time. Plus gives 3 more uses; Pro is unlimited."
            case .daemonsBiggerSaving:
                return "The bigger-saving daemons are for Plus and Pro. Plus gives 2 applies; Pro is unlimited."
            }
        }
    }

    /// Uses of this action already spent on this install.
    static func uses(for action: Action) -> Int {
        UserDefaults.standard.integer(forKey: action.countKey)
    }

    /// Free uses left for this action (0 or 1).
    static func freeUsesLeft(for action: Action) -> Int {
        max(0, action.freeUses - uses(for: action))
    }

    /// True when this install may run this action: Pro
    /// (unlimited), a Plus subscriber within quota (or on
    /// a subscriber-unlimited action), or the one free use
    /// still unspent.
    static func canUse(_ action: Action) -> Bool {
        if SubscriptionStore.isPro { return true }
        if SubscriptionStore.isPlus, action.plusAdditionalUses == nil { return true }
        let extra = SubscriptionStore.isPlus ? (action.plusAdditionalUses ?? 0) : 0
        return uses(for: action) < action.freeUses + extra
    }

    /// Counts one SUCCESSFUL run of this action. Callers
    /// must only call this when the action actually
    /// succeeded — a failed or cancelled run never consumes
    /// the free use or the tier quota. Pro users, and
    /// subscribers on a subscriber-unlimited action, do not
    /// consume anything.
    static func recordSuccess(for action: Action) {
        if SubscriptionStore.isPro { return }
        if SubscriptionStore.isPlus, action.plusAdditionalUses == nil { return }
        UserDefaults.standard.set(uses(for: action) + 1, forKey: action.countKey)
    }

    // MARK: - Row subtitles (exact tr() keys)

    /// "1 free use left" while the free use is unspent,
    /// "Free use used" once it is spent. Shown under the
    /// action's menu row while the user is not subscribed —
    /// same pattern as AppDataView's "Free Airlift deploys
    /// left: %d of 2" line. Pass through wtLang.tr(...).
    static func freeUseLabelKey(for action: Action) -> String {
        freeUsesLeft(for: action) > 0 ? "1 free use left" : "Free use used"
    }

    /// Shown when the paywall opens for a spent action.
    /// Pass through wtLang.tr(...).
    static let paywallMessageKey = "You have used your 1 free use. Subscribe for unlimited use."
}
