import FlyderCore
import SwiftUI
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var model: FolderModel?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let launch = LaunchOptions(ProcessInfo.processInfo)
        let history = HistoryWriter(store: launch.history)
        history.pruneSoon()
        let model = FolderModel(
            bookmarks: SecurityScopedBookmarks(),
            memory: AppStateStore(url: launch.stateURL),
            connect: { CoordinatedFolder(url: $0) },
            history: history
        )
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(model: model))
        window.makeKeyAndVisible()
        self.window = window
        self.model = model
        Task {
            if let folder = launch.testFolder { await model.choose(folder) } else { await model.launch() }
        }
    }

    /// Back in the app: files may have changed on other devices meanwhile.
    func sceneWillEnterForeground(_ scene: UIScene) {
        guard let model else { return }
        Task {
            await model.refresh()
            await model.checkOpenFile()
        }
    }

    /// Leaving the app (home, app switcher, a call) saves edits right away, so killing it
    /// next can't lose them. It starts here, the first moment the app knows it's leaving.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let model else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Save edits")
        Task {
            await model.flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
