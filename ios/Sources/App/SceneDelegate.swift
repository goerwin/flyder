import SwiftUI
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let launch = LaunchOptions(ProcessInfo.processInfo)
        let model = FolderModel(
            bookmarks: SecurityScopedBookmarks(),
            memory: AppStateStore(url: launch.stateURL),
            connect: { CoordinatedFolder(url: $0) }
        )
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(model: model))
        window.makeKeyAndVisible()
        self.window = window
        Task {
            if let folder = launch.testFolder { await model.choose(folder) } else { await model.launch() }
        }
    }
}
