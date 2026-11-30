import Foundation
import IOKit.pwr_mgt

/// Holds this app's own power assertions.
final class KeepAwake {
    private static let durationKey = "KeepAwakeDurationMinutes"

    private var systemAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0

    var isOn: Bool { systemAssertion != 0 }
    var keepsDisplayOn: Bool { displayAssertion != 0 }

    /// How long Keep Mac Awake stays on once turned on; 0 means until turned off.
    var durationMinutes: Int {
        get { max(0, UserDefaults.standard.integer(forKey: Self.durationKey)) }
        set {
            UserDefaults.standard.set(max(0, newValue), forKey: Self.durationKey)
            if isOn { startCountdown() }
        }
    }

    /// When Keep Mac Awake turns itself off; nil while it is off or has no duration.
    private(set) var endsAt: Date?

    func setOn(_ on: Bool) {
        if on {
            create(&systemAssertion, type: "PreventUserIdleSystemSleep", name: "NightOwl: keeping Mac awake")
            if isOn { startCountdown() }
        } else {
            release(&systemAssertion)
            release(&displayAssertion)
            endsAt = nil
        }
    }

    func setDisplayOn(_ on: Bool) {
        if on {
            create(&displayAssertion, type: "PreventUserIdleDisplaySleep", name: "NightOwl: keeping display on")
        } else {
            release(&displayAssertion)
        }
    }

    /// Turns Keep Mac Awake off if its duration has run out. Returns true if it did.
    func expireIfDue(now: Date = Date()) -> Bool {
        guard let endsAt, now >= endsAt else { return false }
        setOn(false)
        return true
    }

    private func startCountdown() {
        let minutes = durationMinutes
        endsAt = minutes > 0 ? Date().addingTimeInterval(TimeInterval(minutes * 60)) : nil
    }

    private func create(_ id: inout IOPMAssertionID, type: String, name: String) {
        guard id == 0 else { return }
        if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                       name as CFString, &id) != kIOReturnSuccess {
            id = 0
        }
    }

    private func release(_ id: inout IOPMAssertionID) {
        guard id != 0 else { return }
        IOPMAssertionRelease(id)
        id = 0
    }
}
