import Foundation
import IOKit.pwr_mgt

/// One power assertion. A timed session also sets a kernel timeout, so a hung
/// PEA cannot keep the Mac awake past the end. Releasing an id the kernel
/// already dropped is harmless: the id is cleared either way.
final class WakeAssertion {
    private var id: IOPMAssertionID = 0

    /// `timeout` is nil for an indefinite session. Zero means the session is already over.
    func hold(keepsScreenOn: Bool, timeout: TimeInterval?) -> Bool {
        release()
        guard timeout != 0 else { return false }
        let type = (keepsScreenOn
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        var created: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "PEA Adrenaline" as CFString,
            &created
        )
        guard result == kIOReturnSuccess, created != 0 else {
            Log.adrenaline.error("Could not start the power assertion: \(result)")
            return false
        }
        id = created
        if let timeout {
            let seconds = max(1, Int(timeout.rounded(.up)))
            IOPMAssertionSetProperty(id, kIOPMAssertionTimeoutKey as CFString, NSNumber(value: seconds))
            IOPMAssertionSetProperty(
                id,
                kIOPMAssertionTimeoutActionKey as CFString,
                kIOPMAssertionTimeoutActionRelease as CFString
            )
        }
        return true
    }

    func release() {
        guard id != 0 else { return }
        IOPMAssertionRelease(id)
        id = 0
    }
}
