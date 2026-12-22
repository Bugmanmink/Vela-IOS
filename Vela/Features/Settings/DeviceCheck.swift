import Foundation
import UIKit

struct DeviceCheck: Identifiable {
    let id: String
    let title: String
    let passed: Bool
    let detail: String

    private init(_ title: String, passed: Bool, detail: String) {
        self.id = title
        self.title = title
        self.passed = passed
        self.detail = detail
    }

    /// Reads the installed app, not the build settings, so it reflects what ESign produced.
    @MainActor
    static func run() -> [DeviceCheck] {
        [app(), backgroundAudio(), alternateIcons(), storage()]
    }

    @MainActor
    private static func app() -> DeviceCheck {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let sdk = info["DTSDKName"] as? String ?? "unknown SDK"
        let identifier = Bundle.main.bundleIdentifier
        return DeviceCheck(
            "App",
            passed: identifier != nil,
            detail: "\(identifier ?? "No bundle identifier")\nVersion \(version) (\(build)), built with \(sdk)\niOS \(UIDevice.current.systemVersion)"
        )
    }

    private static func backgroundAudio() -> DeviceCheck {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        let isPresent = modes.contains("audio")
        return DeviceCheck(
            "Background audio",
            passed: isPresent,
            detail: isPresent
                ? "Allowed. Play a song and lock the screen to confirm."
                : "The signed app has lost its background audio setting."
        )
    }

    @MainActor
    private static func alternateIcons() -> DeviceCheck {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let alternates = icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        let expected = AppIconChoice.allCases.compactMap(\.alternateIconName)
        let missing = expected.filter { alternates[$0] == nil }

        if !UIApplication.shared.supportsAlternateIcons {
            return DeviceCheck("Alternate icons", passed: false, detail: "iOS says this app can't change its icon.")
        }
        return DeviceCheck(
            "Alternate icons",
            passed: missing.isEmpty,
            detail: missing.isEmpty
                ? "\(expected.joined(separator: ", ")) are in the app."
                : "Missing after signing: \(missing.joined(separator: ", "))."
        )
    }

    private static func storage() -> DeviceCheck {
        let probe = LibraryLocations.standard().root
            .appending(path: ".vela-write-check", directoryHint: .notDirectory)
        do {
            try Data("ok".utf8).write(to: probe, options: .atomic)
            try FileManager.default.removeItem(at: probe)
            return DeviceCheck("Storage", passed: true, detail: "Vela can save its library.")
        } catch {
            return DeviceCheck("Storage", passed: false, detail: error.localizedDescription)
        }
    }
}
