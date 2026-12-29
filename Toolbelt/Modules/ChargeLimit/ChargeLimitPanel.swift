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
                    Text("It needs a MacBook with macOS 26.4 or later.")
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
        if module.isApplying { return "Waiting for macOS…" }
        if module.isAlDenteRunning { return "\(battery.percent)% · quit AlDente first, it resets this limit" }
        guard let limit = module.activeLimit else { return "\(battery.percent)% · off, click to turn on" }
        if battery.isCalibrating, battery.isPluggedIn {
            return battery.isFull
                ? "\(battery.percent)% · calibrated, drains to \(limit)% within 12 hours. Reconnect the charger to start now"
                : "\(battery.percent)% · macOS is calibrating the battery to 100%, then it drains to \(limit)%"
        }
        if !battery.isPluggedIn { return "\(battery.percent)% · on battery, limit \(limit)%" }
        if battery.percent > limit { return "\(battery.percent)% · draining to \(limit)%" }
        return battery.isCharging ? "\(battery.percent)% · charging to \(limit)%" : "\(battery.percent)% · holding at \(limit)%"
    }
}
