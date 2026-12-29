import Foundation

/// Sets macOS's own charge limit through PowerUI, the private framework System Settings uses.
/// Like CoreBrightness, it's looked up at runtime instead of linked.
///
/// macOS enforces the limit itself, including while the Mac sleeps or Toolbelt isn't running:
/// it stops charging at the limit, and runs the Mac from the battery when the charge is above it.
@MainActor
final class ChargeLimitClient {
    static let noLimit = 100
    /// PowerUI's setter doesn't accept less than this. Lower limits go through its settings file.
    private static let lowestSetterLimit = 80

    private static let requiredSelectors = [
        "initWithClientName:", "isMCLSupported", "getMCLLimitWithError:", "setMCLLimit:error:",
    ]

    private let client: NSObject

    init?() {
        guard Bundle(path: "/System/Library/PrivateFrameworks/PowerUI.framework")?.load() == true,
              let type = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
              Self.requiredSelectors.allSatisfy({ type.instancesRespond(to: NSSelectorFromString($0)) }),
              let allocated = (type as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              let client = allocated.perform(NSSelectorFromString("initWithClientName:"), with: "Toolbelt")?
                  .takeRetainedValue() as? NSObject
        else { return nil }
        self.client = client

        typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
        let (isSupported, sel) = method("isMCLSupported", as: Fn.self)
        guard isSupported(client, sel) else { return nil }
    }

    /// Limits below 80% use a settings file whose layout has only been checked on macOS 27.
    var lowestLimit: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 ? 50 : Self.lowestSetterLimit
    }

    /// The limit macOS has saved, or `noLimit`. Nil if macOS didn't answer.
    func limit() -> Int? {
        typealias Fn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> UInt8
        let (fn, sel) = method("getMCLLimitWithError:", as: Fn.self)
        var error: NSError?
        let value = fn(client, sel, &error)
        return error == nil ? Int(value) : nil
    }

    /// Below 80%, macOS asks for an administrator password. Returns false if that was cancelled or failed.
    func setLimit(_ limit: Int) async -> Bool {
        if limit < Self.lowestSetterLimit { return await writeSettingsFile(limit) }

        typealias Fn = @convention(c) (AnyObject, Selector, UInt8, AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
        let (fn, sel) = method("setMCLLimit:error:", as: Fn.self)
        var error: NSError?
        return fn(client, sel, UInt8(limit), &error) && error == nil
    }

    /// Writes the limit where PowerUI's root agent keeps it, then tells the agent to reload.
    private func writeSettingsFile(_ limit: Int) async -> Bool {
        let write = "HOME=/var/root /usr/bin/defaults write com.apple.smartcharging.topoffprotection"
        let command = [
            "\(write) mclLimitValue -int \(limit)",
            "\(write) MCLFeatureState -int 1",
            "/usr/bin/notifyutil -p com.apple.smartcharging.defaultschanged",
        ].joined(separator: " && ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "do shell script \"\(command)\" with prompt \"Toolbelt wants to limit charging to \(limit)%.\" with administrator privileges",
        ]
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
    }

    private func method<F>(_ name: String, as type: F.Type) -> (F, Selector) {
        let sel = NSSelectorFromString(name)
        return (unsafeBitCast(client.method(for: sel), to: type), sel)
    }
}
