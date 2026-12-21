import Foundation
import Testing
@testable import WhitePointCore

/// These talk to the real WindowServer and notification system, so they briefly change the screen.
/// They run only with WHITEPOINT_INTEGRATION=1 and put the original settings back afterwards.
private let enabled = ProcessInfo.processInfo.environment["WHITEPOINT_INTEGRATION"] == "1"

@MainActor
@Suite(.serialized, .enabled(if: enabled, "set WHITEPOINT_INTEGRATION=1 to run against the real system"))
struct SystemIntegrationTests {
    /// Runs `body`, then restores the setting and the screen to what they were.
    private func preservingSettings(_ body: () throws -> Void) rethrows {
        let wasEnabled = WhitePoint.isEnabled
        let oldIntensity = WhitePoint.intensity
        defer {
            WhitePoint.intensity = oldIntensity
            WhitePoint.isEnabled = wasEnabled
            _ = try? WhitePoint.apply()
        }
        try body()
    }

    @Test func privateFunctionsExistOnThisMacOS() {
        #expect(WhitePoint.isAvailable)
        #expect(WhitePoint.changeNotifications == [
            "dev.wahajahmed.WhitePoint.settingsChanged",
            "com.apple.mediaaccessibility.displayFilterSettingsChanged",
        ])
    }

    @Test func settingRoundTrips() throws {
        try preservingSettings {
            WhitePoint.intensity = 0.5
            #expect(abs(WhitePoint.intensity - 0.5) < 1e-9)
            WhitePoint.intensity = 0.1  // below the slider: clamped like iOS
            #expect(abs(WhitePoint.intensity - 0.25) < 1e-9)
            WhitePoint.isEnabled = true
            #expect(WhitePoint.isEnabled)
            WhitePoint.isEnabled = false
            #expect(!WhitePoint.isEnabled)
        }
    }

    @Test func currentAdjustmentFollowsThePreference() throws {
        try preservingSettings {
            WhitePoint.intensity = 0.8
            WhitePoint.isEnabled = true
            let on = WhitePoint.currentAdjustment()
            WhitePoint.isEnabled = false
            let off = WhitePoint.currentAdjustment()
            // Skip the exact numbers if the user has Color Filters or Invert Colors on.
            if off.matrix == [1, 0, 0, 0, 1, 0, 0, 0, 1] {
                #expect(abs(on.scale - 0.24) < 1e-6)
                #expect(off.scale == 1)
            }
            #expect(on.scale < off.scale || on.matrix != off.matrix)
        }
    }

    @Test func windowServerAcceptsTheAdjustment() throws {
        try preservingSettings {
            WhitePoint.isEnabled = true
            try WhitePoint.apply()
            try WhitePoint.restoreStock()
        }
    }

    @Test func switchingItOnTellsOtherProcesses() async throws {
        let wasEnabled = WhitePoint.isEnabled
        defer { WhitePoint.isEnabled = wasEnabled; _ = try? WhitePoint.apply() }
        await confirmation(expectedCount: 1...) { posted in
            let observer = DarwinObserver(WhitePoint.settingsChangedNotification) { posted() }
            WhitePoint.isEnabled = !wasEnabled
            await waitForNotifications()
            withExtendedLifetime(observer) {}
        }
    }

    @Test func changingTheIntensityTellsOtherProcesses() async throws {
        let oldIntensity = WhitePoint.intensity
        defer { WhitePoint.intensity = oldIntensity }
        await confirmation(expectedCount: 1...) { posted in
            let observer = DarwinObserver(WhitePoint.settingsChangedNotification) { posted() }
            WhitePoint.intensity = oldIntensity > 0.5 ? 0.4 : 0.6
            await waitForNotifications()
            withExtendedLifetime(observer) {}
        }
    }

    /// universalaccessd answers this notification by resetting the scale, which would flash the screen.
    @Test func ourChangesDoNotWakeUniversalaccessd() async throws {
        let (wasEnabled, oldIntensity) = (WhitePoint.isEnabled, WhitePoint.intensity)
        defer { (WhitePoint.isEnabled, WhitePoint.intensity) = (wasEnabled, oldIntensity); _ = try? WhitePoint.apply() }
        await confirmation(expectedCount: 0) { posted in
            let observer = DarwinObserver("com.apple.mediaaccessibility.displayFilterSettingsChanged") { posted() }
            WhitePoint.isEnabled = !wasEnabled
            WhitePoint.intensity = oldIntensity > 0.5 ? 0.4 : 0.6
            try? WhitePoint.apply()
            await waitForNotifications()
            withExtendedLifetime(observer) {}
        }
    }

    @Test func aChangeMadeByAnotherProcessIsSeenHere() throws {
        let cli = productsDirectory.appendingPathComponent("whitepoint")
        try #require(FileManager.default.isExecutableFile(atPath: cli.path), "run `swift build` first")
        try preservingSettings {
            let target = WhitePoint.intensity > 0.5 ? 40 : 60
            let process = try Process.run(cli, arguments: ["set", "\(target)"])
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            let deadline = Date().addingTimeInterval(3)
            while abs(WhitePoint.intensity - Double(target) / 100) > 1e-9, Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            #expect(abs(WhitePoint.intensity - Double(target) / 100) < 1e-9)
        }
    }
}

/// `swift build` puts the CLI here; the path is worked out from this file's location in the package.
private var productsDirectory: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/debug")
}

/// Darwin notifications arrive on the main queue, so give it time to run.
private func waitForNotifications() async { try? await Task.sleep(for: .milliseconds(500)) }

/// Calls back for each Darwin notification with one name.
private final class DarwinObserver {
    private let callback: () -> Void

    init(_ name: String, callback: @escaping () -> Void) {
        self.callback = callback
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                Unmanaged<DarwinObserver>.fromOpaque(observer!).takeUnretainedValue().callback()
            },
            name as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}
