import AppKit
import Foundation
import UserNotifications

public enum NotificationSoundOption: String, CaseIterable, Identifiable, Sendable {
    case glass = "Glass"
    case ping = "Ping"
    case pop = "Pop"
    case hero = "Hero"
    case submarine = "Submarine"
    case tink = "Tink"
    case purr = "Purr"
    case funk = "Funk"
    case systemDefault = "System Default"
    case silent = "Silent"

    public var id: String { rawValue }

    public var unSound: UNNotificationSound? {
        switch self {
        case .silent:
            return nil
        case .systemDefault:
            return .default
        default:
            return UNNotificationSound(named: UNNotificationSoundName("\(rawValue).aiff"))
        }
    }

    @MainActor
    public func preview() {
        switch self {
        case .silent:
            return
        case .systemDefault:
            NSSound.beep()
        default:
            if let sound = NSSound(named: NSSound.Name(rawValue)) {
                sound.play()
            } else {
                NSSound.beep()
            }
        }
    }
}

public enum NotificationEventKind: Sendable {
    case permissionNeeded
    case messageAnswered
    case taskCompleted
}

public struct NotificationPreferences: Sendable {
    public let enabled: Bool
    public let onlyWhenInBackground: Bool
    public let onPermissionNeeded: Bool
    public let onMessageAnswered: Bool
    public let onTaskCompleted: Bool
    public let sound: NotificationSoundOption

    public init(
        enabled: Bool,
        onlyWhenInBackground: Bool,
        onPermissionNeeded: Bool,
        onMessageAnswered: Bool,
        onTaskCompleted: Bool,
        sound: NotificationSoundOption
    ) {
        self.enabled = enabled
        self.onlyWhenInBackground = onlyWhenInBackground
        self.onPermissionNeeded = onPermissionNeeded
        self.onMessageAnswered = onMessageAnswered
        self.onTaskCompleted = onTaskCompleted
        self.sound = sound
    }

    public func allows(_ kind: NotificationEventKind) -> Bool {
        guard enabled else { return false }
        switch kind {
        case .permissionNeeded: return onPermissionNeeded
        case .messageAnswered: return onMessageAnswered
        case .taskCompleted: return onTaskCompleted
        }
    }
}

@MainActor
public final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = NotificationService()

    private var isConfigured = false

    private override init() {
        super.init()
    }

    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public func configure() {
        guard isBundledApp, !isConfigured else { return }
        isConfigured = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
    }

    public func requestPermission() {
        guard isBundledApp else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    public func notify(
        kind: NotificationEventKind,
        title: String,
        body: String,
        preferences: NotificationPreferences,
        forceForeground: Bool = false
    ) {
        guard preferences.allows(kind) else { return }

        let isAppActive = NSApplication.shared.isActive
        if preferences.onlyWhenInBackground && isAppActive && !forceForeground {
            return
        }

        // Bounce Dock icon if Boyboy is in the background
        if !isAppActive {
            let attentionType: NSApplication.RequestUserAttentionType =
                (kind == .permissionNeeded) ? .criticalRequest : .informationalRequest
            NSApplication.shared.requestUserAttention(attentionType)
        }

        // Play custom sound directly for crisp macOS feedback
        if preferences.sound != .silent {
            preferences.sound.preview()
        }

        guard isBundledApp else { return }
        configure()

        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            // Sound is already played via NSSound for reliable custom sound playback;
            // keep UNNotificationSound only when app is not active or default.
            if !isAppActive {
                content.sound = preferences.sound.unSound
            }

            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await MainActor.run {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }
}
