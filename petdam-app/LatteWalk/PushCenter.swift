import UIKit
import UserNotifications

/// 새 사진 알림: 허용을 묻고, Apple이 준 기기 번호를 페이지에 넘기고, 누른 알림의 화면을 연다.
final class PushCenter: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static var waiting: [(String?) -> Void] = []
    private static var opened: URL?
    /// 페이지가 준비되면 채워진다. 그 전에 누른 알림은 보관했다가 연다.
    static var onOpen: ((URL) -> Void)? {
        didSet { if let url = opened, let onOpen { opened = nil; onOpen(url) } }
    }

    #if DEBUG
    private static let env = "sandbox"
    #else
    private static let env = "production"
    #endif

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// ask가 true일 때만 허용 창을 띄운다.
    static func token(ask: Bool, reply: @escaping ([String: Any]) -> Void) {
        let center = UNUserNotificationCenter.current()
        let register = {
            DispatchQueue.main.async {
                var answered = false
                let once: (String?) -> Void = { token in
                    if answered { return }
                    answered = true
                    reply(token.map { ["token": $0, "env": env] } ?? [:])
                }
                waiting.append(once)
                UIApplication.shared.registerForRemoteNotifications()
                // Apple이 답하지 않아도 페이지가 계속 기다리지 않게 한다
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { once(nil) }
            }
        }
        let denied = { DispatchQueue.main.async { reply(["denied": true]) } }
        center.getNotificationSettings { now in
            switch now.authorizationStatus {
            case .authorized, .provisional, .ephemeral: register()
            case .notDetermined where ask:
                center.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { register() } else { denied() } }
            default: denied()
            }
        }
    }

    private static func finish(_ token: String?) {
        let list = waiting
        waiting = []
        list.forEach { $0(token) }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken data: Data) {
        Self.finish(data.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Self.finish(nil)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if let text = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: text) {
            if let open = Self.onOpen { open(url) } else { Self.opened = url }
        }
        done()
    }
}
