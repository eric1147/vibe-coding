import SwiftUI

@main
struct LatteWalkApp: App {
    @UIApplicationDelegateAdaptor(PushCenter.self) private var push

    var body: some Scene {
        WindowGroup {
            PetWebView()
                .background(Color(red: 223 / 255, green: 231 / 255, blue: 252 / 255).ignoresSafeArea())
        }
    }
}
