import AppKit
import notify
import SwiftUI

/// Keeps the battery at a charge limit you pick, using macOS's own limit.
///
/// macOS saves the limit and does the work, so there's nothing for Toolbelt to keep alive. When macOS
/// overrides the limit to recalibrate the battery, it drains back to the limit by itself afterwards.
/// Whether the limit is on is always read back from macOS, so the panel never claims a limit that isn't set.
/// Turning the module off in Settings removes a limit Toolbelt set. Quitting Toolbelt leaves it in place.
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
    /// True when macOS didn't say whether there's a limit.
    private(set) var isLimitUnknown = false
    /// The limit the slider shows.
    private(set) var limit: Int
    /// True while macOS is asking for a password or saving the limit.
    private(set) var isApplying = false

    @ObservationIgnored private let client: ChargeLimitClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var notifyTokens: [Int32] = []

    private enum Keys {
        static let limit = "chargeLimit.limit"
        /// The last limit Toolbelt set, so it doesn't remove one that was set somewhere else.
        static let ownLimit = "chargeLimit.ownLimit"
    }

    init(client: ChargeLimitClient? = ChargeLimitClient(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        limitRange = (client?.lowestLimit ?? 80)...95
        limit = 80
        battery = BatteryStatus.current()
        limit = savedLimit
    }

    var isSupported: Bool { client != nil && battery != nil }
    var isOn: Bool { activeLimit != nil }

    /// AlDente sets the same macOS limit and resets it whenever it starts or the charger is connected.
    var isAlDenteRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apphousekitchen.aldente-pro").isEmpty
    }

    private var savedLimit: Int {
        let saved = defaults.object(forKey: Keys.limit) as? Int ?? 80
        return min(max(saved, limitRange.lowerBound), limitRange.upperBound)
    }

    func makePanel() -> AnyView {
        AnyView(ChargeLimitPanel(module: self))
    }

    // MARK: Lifecycle

    func activate() {
        guard client != nil, !isActive else { return }
        isActive = true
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
        guard isActive else { return }
        isActive = false
        notifyTokens.forEach { notify_cancel($0) }
        notifyTokens = []
        removeOwnLimit()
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
            defaults.set(limit, forKey: Keys.limit)
        } else if activeLimit != limit {
            apply(limit)
        }
    }

    /// Runs when the battery or calibration state changes, and when the panel opens.
    func refresh() {
        guard let client else { return }
        battery = BatteryStatus.current()
        guard !isApplying else { return }
        let current = client.limit()
        isLimitUnknown = current == nil
        activeLimit = current.flatMap { $0 < ChargeLimitClient.noLimit ? $0 : nil }
        guard !isDragging else { return }
        if let activeLimit, limitRange.contains(activeLimit) { defaults.set(activeLimit, forKey: Keys.limit) }
        limit = savedLimit
    }

    private func apply(_ newLimit: Int) {
        guard let client, !isApplying else { return }
        isApplying = true
        let previousOwnLimit = defaults.object(forKey: Keys.ownLimit)
        let isRemoving = newLimit == ChargeLimitClient.noLimit
        // Saved first, in case Toolbelt quits while macOS is still asking for the password.
        if !isRemoving { defaults.set(newLimit, forKey: Keys.ownLimit) }
        Task {
            if await client.setLimit(newLimit) {
                if isRemoving { defaults.removeObject(forKey: Keys.ownLimit) }
                // macOS can take a moment to load a new limit.
                var checks = 0
                while client.limit() != newLimit, checks < 10 {
                    checks += 1
                    try? await Task.sleep(for: .milliseconds(200))
                }
            } else {
                defaults.set(previousOwnLimit, forKey: Keys.ownLimit)
            }
            isApplying = false
            refresh()
            // The module was turned off while macOS was asking for the password.
            if !isActive, !isRemoving { removeOwnLimit() }
        }
    }

    private func removeOwnLimit() {
        guard let ownLimit = defaults.object(forKey: Keys.ownLimit) as? Int else { return }
        let current = client?.limit()
        if current == nil || current == ownLimit { apply(ChargeLimitClient.noLimit) }
    }
}
