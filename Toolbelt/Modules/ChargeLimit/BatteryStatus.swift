import Foundation
import IOKit.ps
import notify

/// What the battery is doing right now.
struct BatteryStatus: Equatable {
    /// The level macOS shows and applies the limit to. It can run several points above the measured level,
    /// and stays at 100% for a while after the battery starts draining.
    var percent: Int
    /// The level worked out from the battery's own charge readings, or `percent` if it doesn't report them.
    var measuredPercent: Int
    var isCharging: Bool
    /// Completely full. macOS keeps charging for a while after it first shows 100%.
    var isFull: Bool
    var isPluggedIn: Bool
    /// macOS charges to 100% every few weeks to recalibrate the battery, and ignores every limit meanwhile.
    /// It only checks whether that's done every 12 hours, or when the charger is connected or disconnected.
    var isCalibrating: Bool

    static let changeNotifications = [kIOPSNotifyAnyPowerSource, calibrationNotification]
    private static let calibrationNotification = "com.apple.system.powersources.chargingtofulloverride"

    /// Nil on a Mac without a battery.
    static func current() -> BatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        let descriptions = sources.compactMap {
            IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        }
        guard let battery = descriptions.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              let percent = battery[kIOPSCurrentCapacityKey] as? Int
        else { return nil }
        return BatteryStatus(
            percent: percent,
            measuredPercent: measuredPercent() ?? percent,
            isCharging: battery[kIOPSIsChargingKey] as? Bool ?? false,
            isFull: percent == 100 && battery[kIOPSIsChargedKey] as? Bool ?? false,
            isPluggedIn: IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() != nil,
            isCalibrating: isCalibrating()
        )
    }

    private static func measuredPercent() -> Int? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let data = IORegistryEntryCreateCFProperty(service, "BatteryData" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        guard let remaining = data?["RemainingCapacity"] as? Int,
              let full = data?["FullChargeCapacity"] as? Int, full > 0
        else { return nil }
        return min(Int((Double(remaining) / Double(full) * 100).rounded()), 100)
    }

    private static func isCalibrating() -> Bool {
        var token: Int32 = 0
        guard notify_register_check(calibrationNotification, &token) == NOTIFY_STATUS_OK else { return false }
        defer { notify_cancel(token) }
        var state: UInt64 = 0
        return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state != 0
    }
}
