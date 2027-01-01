import SwiftUI

@main
struct LatteWalkApp: App {
    @UIApplicationDelegateAdaptor(PushCenter.self) private var push

    var body: some Scene {
        WindowGroup {
            PetWebView()
                .background(Color.white.ignoresSafeArea())   // 화면 위아래 여백도 페이지와 같은 흰색
                .preferredColorScheme(.light)               // 다크 모드에서도 시계·배터리 글씨가 보이게
        }
    }
}
