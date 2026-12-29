import Foundation

// MARK: - Single Source of Truth for Dabing's Visual Headwear & Outfit Layering

/// Pure, deterministic look resolver eliminating silent multi-layer overrides between
/// server-equipped outfits (`growth_profiles.equipped_outfit`), local headwear accessories,
/// and seasonal holiday mini-caps.
struct DabingResolvedLook: Equatable, Sendable {
    let outfitId: String
    let festiveMiniCap: XiaoyaActiveFestival
    let accessory: DabingAccessory

    var showFestiveMiniCap: Bool { festiveMiniCap != .none }
}

enum DabingLookResolver {
    static let outfitsSuppressingHeadwear: Set<String> = [
        "santa_suit",
        "winter_cape",
        "star_crown",
        "newyear_tophat",
        "fortune_tang",
        "spring_lion",
    ]

    static func resolve(
        outfitId rawOutfitId: String,
        accessory: DabingAccessory,
        focusActive: Bool,
        focusBehavior: DabingFocusBehavior = .sleep,
        activeFestival: XiaoyaActiveFestival,
        suppressHolidayCap: Bool
    ) -> DabingResolvedLook {
        let normalizedOutfit = rawOutfitId.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveOutfit = normalizedOutfit.isEmpty ? "none" : normalizedOutfit
        let activeAccessory: DabingAccessory = (focusActive && focusBehavior == .sitQuiet && accessory == .none) ? .glasses : accessory

        // 1. Explicit equipped seasonal/achievement outfit takes priority (still allows glasses).
        if effectiveOutfit != "none" {
            let keptAccessory: DabingAccessory = (
                outfitsSuppressingHeadwear.contains(effectiveOutfit) && activeAccessory != .glasses
            ) ? .none : activeAccessory
            return DabingResolvedLook(
                outfitId: effectiveOutfit,
                festiveMiniCap: .none,
                accessory: keptAccessory
            )
        }

        // 2. Explicit user-selected headwear ALWAYS wins over complimentary holiday mini-cap.
        if activeAccessory != .none {
            return DabingResolvedLook(
                outfitId: "none",
                festiveMiniCap: .none,
                accessory: activeAccessory
            )
        }

        // 3. Complimentary holiday mini-cap only appears when user has not opted out and wears no headwear.
        let miniCap: XiaoyaActiveFestival = suppressHolidayCap ? .none : activeFestival
        return DabingResolvedLook(
            outfitId: "none",
            festiveMiniCap: miniCap,
            accessory: .none
        )
    }

    static func resolve(
        outfitId rawOutfitId: String,
        accessory: DabingAccessory,
        focusActive: Bool,
        focusBehavior: DabingFocusBehavior = .sleep,
        christmasSeason: Bool,
        suppressHolidayCap: Bool
    ) -> DabingResolvedLook {
        resolve(
            outfitId: rawOutfitId,
            accessory: accessory,
            focusActive: focusActive,
            focusBehavior: focusBehavior,
            activeFestival: christmasSeason ? .christmas : .none,
            suppressHolidayCap: suppressHolidayCap
        )
    }
}
