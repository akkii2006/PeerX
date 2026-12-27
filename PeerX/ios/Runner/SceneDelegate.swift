import Flutter
import UIKit

/// Shows the app's one Flutter engine (started in AppDelegate) in the window.
class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    if let ws = scene as? UIWindowScene, let app = UIApplication.shared.delegate as? AppDelegate {
      let window = UIWindow(windowScene: ws)
      window.rootViewController = FlutterViewController(engine: app.engine, nibName: nil, bundle: nil)
      self.window = window
      window.makeKeyAndVisible()
    }
    // Flutter's own scene handling (forwards to plugins).
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  /// PeerX was opened by the share extension: tell the app to look for what was shared.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    if URLContexts.contains(where: { $0.url.scheme == "peerx" }),
       let app = UIApplication.shared.delegate as? AppDelegate {
      app.shareChannel?.invokeMethod("ready", arguments: nil)
    }
    super.scene(scene, openURLContexts: URLContexts)
  }
}
