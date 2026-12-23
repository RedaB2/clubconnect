import SwiftUI
import UIKit
import UserNotifications

@MainActor final class AnnouncementAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        AnnouncementPush.shared.received(token.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        AnnouncementPush.shared.registrationProblem = "This device couldn’t register for push alerts. Try again."
    }

    // UIKit expects these completions on the main thread. The async delegate variants can finish on any thread.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let account = notification.request.content.userInfo["account"] as? String
        Task { @MainActor in
            completionHandler(AnnouncementPush.shared.canPresent(account) ? [.banner, .sound, .list] : [])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let club = info["club"] as? String, account = info["account"] as? String
        Task { @MainActor in
            if let club, let account { AnnouncementPush.shared.open(club: club, account: account) }
            completionHandler()
        }
    }
}

@MainActor @Observable final class AnnouncementPush {
    static let shared = AnnouncementPush()
    struct Tap: Equatable { let club: String; let account: String }
    private weak var store: ClubStore?
    private var generation = UUID()
    private(set) var status = UNAuthorizationStatus.notDetermined
    var registrationProblem: String?
    var tap: Tap?
    private var activeAccount: String? {
        guard let store, store.phase == .community, !store.isPreview else { return nil }
        return store.me.id
    }
    private var permitted: Bool { [.authorized, .provisional, .ephemeral].contains(status) }
    private var installation: String {
        let key = "campusync.push-installation"
        if let value = UserDefaults.standard.string(forKey: key) { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: key)
        return value
    }

    func open(club: String, account: String) { tap = .init(club: club, account: account) }
    func canPresent(_ account: String?) -> Bool { account != nil && activeAccount?.lowercased() == account?.lowercased() }

    func synchronize(_ current: ClubStore) async {
        generation = UUID()
        let key = generation
        store = current
        guard let account = activeAccount else {
            registrationProblem = nil
            return
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard !Task.isCancelled, key == generation, activeAccount == account else { return }
        status = settings.authorizationStatus
        if permitted {
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            if status == .denied {
                do { try await updateDevice(current, token: nil); registrationProblem = nil }
                catch { if key == generation { registrationProblem = error.localizedDescription } }
            }
        }
    }

    func ask(_ current: ClubStore) async {
        guard !current.isPreview else { return }
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await synchronize(current)
        } catch { registrationProblem = error.localizedDescription }
    }

    func received(_ value: String) {
        guard permitted, let store, let account = activeAccount else { return }
        let key = generation
        Task {
            guard key == generation, activeAccount == account else { return }
            do {
                try await updateDevice(store, token: value)
                if key == generation { registrationProblem = nil }
            } catch {
                if key == generation { registrationProblem = error.localizedDescription }
            }
        }
    }

    func signingOut(_ current: ClubStore) async {
        generation = UUID()
        store = nil
        tap = nil
        UIApplication.shared.unregisterForRemoteNotifications()
        // Revoking the Auth session also cascades its registrations if this courtesy removal fails.
        try? await updateDevice(current, token: nil)
    }

    private func updateDevice(_ store: ClubStore, token: String?) async throws {
        let body: [String: Any] = [
            "installation_id": installation,
            "device_token": token as Any? ?? NSNull(),
            "development": (Bundle.main.object(forInfoDictionaryKey: "CampuSyncPushEnvironment") as? String) == "development"
        ]
        _ = try await store.rpc("update_push_device", body: JSONSerialization.data(withJSONObject: body))
    }
}

struct AnnouncementPermissionRow: View {
    @Environment(ClubStore.self) private var store
    private let push = AnnouncementPush.shared
    var body: some View {
        switch push.status {
        case .notDetermined:
            Button("Enable app notifications") { Task { await push.ask(store) } }
        case .denied:
            Button("Allow notifications in Settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            }
        default: EmptyView()
        }
        if let problem = push.registrationProblem {
            Text(problem).font(.footnote).foregroundStyle(.secondary)
            Button("Retry push registration") { Task { await push.synchronize(store) } }
        }
    }
}

private struct AnnouncementPushHandling: ViewModifier {
    @Environment(ClubStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @State private var showing: Club?
    let paused: Bool
    private let push = AnnouncementPush.shared
    private var account: String? { store.phase == .community && !store.isPreview ? store.me.id : nil }

    func body(content: Content) -> some View {
        content
            .task(id: account) { await push.synchronize(store); handleTap() }
            .onChange(of: scene) { _, phase in
                if phase == .active { Task { await push.synchronize(store); handleTap() } }
            }
            .onChange(of: push.tap) { _, _ in handleTap() }
            .onChange(of: paused) { _, _ in handleTap() }
            .onChange(of: account) { _, _ in showing = nil }
            .sheet(item: $showing) { club in
                NavigationStack {
                    AnnouncementBoard(club: club)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showing = nil } } }
                }.brandScope(club)
            }
    }

    private func handleTap() {
        guard !paused, let tap = push.tap, let account else { return }
        push.tap = nil
        guard account.lowercased() == tap.account.lowercased(),
              let entry = store.catalog.first(where: { $0.joined && $0.id == tap.club }) else { return }
        showing = entry.club
    }
}

extension View {
    func announcementPushHandling(paused: Bool) -> some View { modifier(AnnouncementPushHandling(paused: paused)) }
}
