import SwiftUI

/// Charge Limit's controls in the menu-bar panel: a tile to toggle it and a slider for the limit.
struct ChargeLimitPanel: View {
    let module: ChargeLimitModule

    var body: some View {
        Group {
            if module.isSupported {
                VStack(spacing: 10) {
                    toggleTile
                    limitTile
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Charge Limit isn't available")
                        .font(.system(size: 14, weight: .semibold))
                    Text("It needs an Apple silicon MacBook with macOS 26.4 or later.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .tile()
            }
        }
        .onAppear(perform: module.refresh)
    }

    private var toggleTile: some View {
        Button(action: module.toggle) {
            HStack(spacing: 12) {
                Image(systemName: module.symbolName)
                    .font(.system(size: 16))
                    .foregroundStyle(module.isOn ? Color.black : Color.primary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(module.isOn ? Color.orange : Color.primary.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Charge Limit")
                        .font(.system(size: 14, weight: .semibold))
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let macOSLevelText {
                        Text(macOSLevelText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(module.isApplying)
        .tile()
        .accessibilityAddTraits(module.isOn ? .isSelected : [])
    }

    private var limitTile: some View {
        let range = module.limitRange
        let span = Double(range.upperBound - range.lowerBound)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Limit")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(module.limit)%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ThickSlider(
                value: Double(module.limit - range.lowerBound) / span,
                onChange: { value in
                    let steps = (value * span / Double(ChargeLimitModule.step)).rounded()
                    module.previewLimit(range.lowerBound + Int(steps) * ChargeLimitModule.step)
                },
                onCommit: module.commitLimit,
                step: Double(ChargeLimitModule.step) / span
            )
            .accessibilityLabel("Limit")
            .accessibilityValue("\(module.limit) percent")
            if range.lowerBound < 80 {
                Text("macOS asks for your password when you set a limit below 80%.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .disabled(module.isApplying)
        .tile()
    }

    private var statusText: String {
        guard let battery = module.battery else { return "" }
        let level = battery.measuredPercent
        if module.isApplying { return "Waiting for macOS…" }
        if module.isAlDenteRunning { return "\(level)% · quit AlDente first, it resets this limit" }
        if module.isLimitUnknown { return "\(level)% · macOS didn't report its limit, reopen this to retry" }
        guard let limit = module.activeLimit else { return "\(level)% · off, click to turn on" }
        if !battery.isPluggedIn { return "\(level)% · on battery, limit \(limit)%" }
        if battery.isCalibrating {
            return battery.isFull
                ? "Full. Starts draining to \(limit)% within about 12 hours, or when you reconnect the charger"
                : "\(level)% · macOS is calibrating the battery and ignores the limit until it's full"
        }
        if battery.isCharging { return "\(level)% · charging, limit \(limit)%" }
        return battery.percent > limit ? "\(level)% · draining to \(limit)%" : "\(level)% · holding at \(limit)%"
    }

    /// Explains the gap when macOS shows a different level, because the limit follows macOS's number.
    private var macOSLevelText: String? {
        guard let battery = module.battery, !module.isApplying, abs(battery.percent - battery.measuredPercent) > 1
        else { return nil }
        return module.isOn && !battery.isCalibrating ? "macOS shows \(battery.percent)%, the limit uses that" : "macOS shows \(battery.percent)%"
    }
}
