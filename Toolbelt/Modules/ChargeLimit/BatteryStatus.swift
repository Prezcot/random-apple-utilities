import Foundation
import IOKit.ps
import notify

/// What the battery is doing right now.
struct BatteryStatus: Equatable {
    var percent: Int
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
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let descriptions = sources.compactMap {
            IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        }
        guard let battery = descriptions.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              let percent = battery[kIOPSCurrentCapacityKey] as? Int
        else { return nil }
        return BatteryStatus(
            percent: percent,
            isCharging: battery[kIOPSIsChargingKey] as? Bool ?? false,
            isFull: battery[kIOPSIsChargedKey] as? Bool ?? false,
            isPluggedIn: IOPSCopyExternalPowerAdapterDetails() != nil,
            isCalibrating: isCalibrating()
        )
    }

    private static func isCalibrating() -> Bool {
        var token: Int32 = 0
        guard notify_register_check(calibrationNotification, &token) == NOTIFY_STATUS_OK else { return false }
        defer { notify_cancel(token) }
        var state: UInt64 = 0
        return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state != 0
    }
}
