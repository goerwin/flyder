import SwiftUI
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var models: AppModels { (UIApplication.shared.delegate as! AppDelegate).models }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(model: models.folder, voice: models.voice))
        window.makeKeyAndVisible()
        self.window = window
    }

    /// Back in the app: files may have changed on other devices meanwhile.
    func sceneWillEnterForeground(_ scene: UIScene) {
        let models = models
        Task {
            await models.folder.refresh()
            await models.folder.checkOpenFile()
            await models.voice.enteredForeground()
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) { models.voice.enteredBackground() }

    /// Leaving the app (home, app switcher, a call) saves edits right away, so killing it
    /// next can't lose them. It starts here, the first moment the app knows it's leaving.
    func sceneWillResignActive(_ scene: UIScene) {
        let model = models.folder
        let task = UIApplication.shared.beginBackgroundTask(withName: "Save edits")
        Task {
            await model.flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
