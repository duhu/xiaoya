import Foundation
import XiaoyaCore

// MARK: - Unified Companion Protocol Event Bus (Native Widgets + JS Bridge v2)

@MainActor
final class DabingPetEventBus {
    static let shared = DabingPetEventBus()

    private weak var controller: NativeDabingPetController?
    private var pendingEvents: [PetCompanionEvent] = []

    private init() {}

    func attach(_ controller: NativeDabingPetController) {
        self.controller = controller
        guard !pendingEvents.isEmpty else { return }
        let queued = pendingEvents
        pendingEvents.removeAll()
        for event in queued {
            controller.handleCompanionEvent(event)
        }
    }

    func emit(_ event: PetCompanionEvent) {
        if let controller {
            controller.handleCompanionEvent(event)
        } else {
            if pendingEvents.count >= 8 {
                pendingEvents.removeFirst()
            }
            pendingEvents.append(event)
        }
    }

    func currentStateSnapshot() -> JSONValue {
        if let controller {
            return controller.stateSnapshotJSON()
        }
        let profile = DabingPetProfile.load()
        let bond = DabingBondInfo.compute(xp: profile.bondXp)
        return .object([
            "visible": .bool(profile.visible),
            "mode": .string("rest"),
            "bondLevel": .number(Double(bond.level)),
            "bondTitle": .string(bond.title),
            "scarfId": .string(profile.scarfId),
            "accessory": .string(profile.settings.accessory.rawValue)
        ])
    }
}
