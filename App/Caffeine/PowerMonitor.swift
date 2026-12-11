import Foundation
import IOKit.ps
import PEACore

/// Reads AC versus battery and calls back when it changes.
/// The callback always runs on the main actor.
@MainActor
final class PowerMonitor {
    var onChange: ((PowerSource) -> Void)?
    private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let created = IOPSNotificationCreateRunLoopSource(powerSourceChanged, context).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), created, .commonModes)
        source = created
        deliver()
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        source = nil
        onChange = nil
    }

    func current() -> PowerSource {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return Self.read(snapshot)
    }

    fileprivate func deliver() {
        onChange?(current())
    }

    private static func read(_ snapshot: CFTypeRef) -> PowerSource {
        let name = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? ?? ""
        if name == (kIOPSACPowerValue as String) || name == (kIOPMUPSPowerKey as String) {
            return .ac
        }
        guard name == (kIOPSBatteryPowerValue as String) else { return .unknown }
        return .battery(percent: percent(in: snapshot))
    }

    /// The emptiest battery. Current and max may already be a percent, or a charge.
    private static func percent(in snapshot: CFTypeRef) -> Int? {
        let list = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
        var levels: [Int] = []
        for item in list {
            guard let info = IOPSGetPowerSourceDescription(snapshot, item)?.takeUnretainedValue() as? [String: Any],
                  let current = integer(info, kIOPSCurrentCapacityKey),
                  let max = integer(info, kIOPSMaxCapacityKey),
                  let percent = PowerPercent.percent(current: current, max: max)
            else { continue }
            levels.append(percent)
        }
        return levels.min()
    }

    private static func integer(_ info: [String: Any], _ key: CFString) -> Int? {
        let value = info[key as String]
        if let number = value as? Int { return number }
        return (value as? NSNumber)?.intValue
    }
}

private func powerSourceChanged(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated { monitor.deliver() }
    }
}
