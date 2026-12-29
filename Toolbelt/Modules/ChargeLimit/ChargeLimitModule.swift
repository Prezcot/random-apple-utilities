import AppKit
import notify
import SwiftUI

/// Keeps the battery at a charge limit you pick, using macOS's own limit.
///
/// macOS saves the limit and does the work, so there's nothing for Toolbelt to keep alive. When macOS
/// overrides the limit to recalibrate the battery, it drains back to the limit by itself afterwards.
/// Whether the limit is on is always read back from macOS, so the panel never claims a limit that isn't set.
/// Turning the module off in Settings removes the limit. Quitting Toolbelt leaves it in place.
@MainActor
@Observable
final class ChargeLimitModule: ToolbeltModule {
    let id = "charge-limit"
    let name = "Charge Limit"
    let summary = "Stops charging at a limit and drains back to it. Below 80% asks for your password."
    let symbolName = "battery.75percent"

    static let step = 5
    let limitRange: ClosedRange<Int>

    private(set) var battery: BatteryStatus?
    /// The limit macOS has set, or nil when there's none.
    private(set) var activeLimit: Int?
    /// The limit the slider shows.
    private(set) var limit: Int
    /// True while macOS is asking for a password.
    private(set) var isApplying = false

    @ObservationIgnored private let client: ChargeLimitClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var notifyTokens: [Int32] = []

    private static let limitKey = "chargeLimit.limit"

    init(client: ChargeLimitClient? = ChargeLimitClient(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        let range = (client?.lowestLimit ?? 80)...95
        limitRange = range
        let saved = defaults.object(forKey: Self.limitKey) as? Int ?? 80
        limit = min(max(saved, range.lowerBound), range.upperBound)
    }

    var isSupported: Bool { client != nil && battery != nil }
    var isOn: Bool { activeLimit != nil }

    /// AlDente sets the same macOS limit and resets it whenever it starts or the charger is connected.
    var isAlDenteRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apphousekitchen.aldente-pro").isEmpty
    }

    func makePanel() -> AnyView {
        AnyView(ChargeLimitPanel(module: self))
    }

    // MARK: Lifecycle

    func activate() {
        guard client != nil, notifyTokens.isEmpty else { return }
        for name in BatteryStatus.changeNotifications {
            var token: Int32 = 0
            let status = notify_register_dispatch(name, &token, .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            if status == NOTIFY_STATUS_OK { notifyTokens.append(token) }
        }
        refresh()
    }

    func deactivate() {
        notifyTokens.forEach { notify_cancel($0) }
        notifyTokens = []
        if isOn { apply(ChargeLimitClient.noLimit) }
    }

    // MARK: Controls

    func toggle() {
        apply(isOn ? ChargeLimitClient.noLimit : limit)
    }

    /// Called continuously while the slider is dragged.
    func previewLimit(_ value: Int) {
        isDragging = true
        limit = value
    }

    /// Called when the slider is released.
    func commitLimit() {
        isDragging = false
        if !isOn {
            defaults.set(limit, forKey: Self.limitKey)
        } else if activeLimit != limit {
            apply(limit)
        }
    }

    /// Runs when the battery or calibration state changes, and when the panel opens.
    func refresh() {
        battery = BatteryStatus.current()
        guard let client, !isApplying, let current = client.limit() else { return }
        activeLimit = current < ChargeLimitClient.noLimit ? current : nil
        if let activeLimit, !isDragging, limitRange.contains(activeLimit) {
            limit = activeLimit
            defaults.set(limit, forKey: Self.limitKey)
        }
    }

    private func apply(_ newLimit: Int) {
        guard let client, !isApplying else { return }
        isApplying = true
        Task {
            _ = await client.setLimit(newLimit)
            isApplying = false
            refresh()
        }
    }
}
