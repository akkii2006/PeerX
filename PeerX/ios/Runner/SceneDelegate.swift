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
      let vc = FlutterViewController(engine: app.engine, nibName: nil, bundle: nil)
      // Until PeerX draws its first frame: the logo on the screen's own colour,
      // never a black screen.
      vc.splashScreenView = SceneDelegate.splash()
      window.rootViewController = vc
      self.window = window
      window.makeKeyAndVisible()
    }
    // Opened from a link (peerx://web?… from cloud.peerx.win on this phone).
    if let u = connectionOptions.urlContexts.first(where: { $0.url.host == "web" })?.url { AppDelegate.gotLink(u.absoluteString) }
    // Flutter's own scene handling (forwards to plugins).
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  static func splash() -> UIView {
    let v = UIView()
    v.backgroundColor = .systemBackground
    if let img = UIImage(named: "LaunchImage") {
      let iv = UIImageView(image: img)
      iv.contentMode = .scaleAspectFit
      iv.translatesAutoresizingMaskIntoConstraints = false
      v.addSubview(iv)
      NSLayoutConstraint.activate([
        iv.centerXAnchor.constraint(equalTo: v.centerXAnchor),
        iv.centerYAnchor.constraint(equalTo: v.centerYAnchor),
        iv.widthAnchor.constraint(lessThanOrEqualToConstant: 120),
        iv.heightAnchor.constraint(lessThanOrEqualToConstant: 120),
      ])
    }
    return v
  }

  /// PeerX was opened by the share extension: tell the app to look for what was shared.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    if let u = URLContexts.first(where: { $0.url.scheme == "peerx" && $0.url.host == "web" })?.url {
      AppDelegate.gotLink(u.absoluteString)
      return
    }
    if URLContexts.contains(where: { $0.url.scheme == "peerx" }),
       let app = UIApplication.shared.delegate as? AppDelegate {
      app.shareChannel?.invokeMethod("ready", arguments: nil)
    }
    super.scene(scene, openURLContexts: URLContexts)
  }
}
