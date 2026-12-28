import Flutter
import FileProvider
import UIKit
import AVFoundation
import AudioToolbox
import CallKit
import Contacts
import ContactsUI
import CryptoKit
import FirebaseCore
import FirebaseMessaging
import PushKit
import Security
import UserNotifications
import Vision
import Speech
import MapKit
import NetworkExtension
import AuthenticationServices
import CoreLocation
import ActivityKit
import CoreImage
import WebRTC
import flutter_webrtc
import flutter_callkit_incoming

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  /// One Flutter engine for the whole app, started at launch. It has to run
  /// even when iOS wakes the app in the background for an incoming call
  /// (no screen yet), so it can't wait for the window. SceneDelegate shows it.
  lazy var engine = FlutterEngine(name: "peerx")
  private var voipRegistry: PKPushRegistry?

  /// What other apps share to PeerX is copied here by the share extension.
  static let shareGroup = "group.com.mistyozai.peerx"
  var shareChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()
    Messaging.messaging().delegate = self


    engine.run()
    GeneratedPluginRegistrant.register(with: engine)
    registerCallChannel()
    registerReplyChannel()
    registerFaceChannel()
    registerShareChannel()
    registerCutoutChannel()
    registerSpeechChannel()
    registerPlaceChannel()
    registerShieldChannel()
    registerLinksChannel()
    registerAutofillChannel()

    UNUserNotificationCenter.current().delegate = self
    let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
    UNUserNotificationCenter.current().requestAuthorization(
      options: authOptions,
      completionHandler: { _, _ in }
    )
    application.registerForRemoteNotifications()

    // Call pushes: wake the app and ring with the full-screen call screen.
    let registry = PKPushRegistry(queue: DispatchQueue.main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    voipRegistry = registry

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - Share to PeerX

  private static func sharedRoot() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: shareGroup)?.appendingPathComponent("shared", isDirectory: true)
  }

  /// The newest share waiting for PeerX (its manifest), after throwing away
  /// ones nobody finished.
  static func pendingShare() -> String? {
    guard let root = sharedRoot(),
          let dirs = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
    let cutoff = Date().addingTimeInterval(-30 * 60)
    var best: (Date, URL)?
    for d in dirs {
      let modified = (try? d.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      if modified < cutoff {
        try? FileManager.default.removeItem(at: d)
        continue
      }
      if best == nil || modified > best!.0 { best = (modified, d) }
    }
    guard let dir = best?.1,
          let data = try? Foundation.Data(contentsOf: dir.appendingPathComponent("manifest.json")) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func clearShare(_ id: String?) {
    guard let root = sharedRoot(), let id = id,
          id.range(of: "^[A-Za-z0-9-]{8,64}$", options: .regularExpression) != nil else { return }
    try? FileManager.default.removeItem(at: root.appendingPathComponent(id))
  }

  /// Someone tapped a PeerX call in the Phone app's Recents: who to call.
  static var callBack: String?

  override func application(_ application: UIApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
    if let handle = userActivity.handle, let id = AppDelegate.peerOf(handle) {
      AppDelegate.callBack = id
      return true
    }
    return super.application(application, continue: userActivity, restorationHandler: restorationHandler)
  }

  /// The call's handle carries who it was with (as the call plugin packs it).
  static func peerOf(_ handle: String) -> String? {
    var text = handle
    if let data = Data(base64Encoded: handle), let s = String(data: data, encoding: .utf8) { text = s }
    guard let data = text.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    for key in ["sender", "to"] {
      if let id = j[key] as? String, id.count == 32, id.allSatisfy({ $0.isHexDigit }) { return id }
    }
    return nil
  }

  private func registerShareChannel() {
    guard let registrar = engine.registrar(forPlugin: "PeerXShare") else { return }
    let channel = FlutterMethodChannel(name: "peerx/share", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getPending": result(AppDelegate.pendingShare())
      case "pickContact": ContactPicker.shared.pick(result)
      case "setCallsInRecents":
        let on = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
        UserDefaults.standard.set(on, forKey: "pxCallsInRecents")
        result(nil)
      case "takeCallBack":
        result(AppDelegate.callBack)
        AppDelegate.callBack = nil
      case "clear":
        AppDelegate.clearShare(call.arguments as? String)
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    shareChannel = channel
  }

  // MARK: - Reply from a notification

  static var replyChannel: FlutterMethodChannel?
  static var replyReady = false
  static var queuedTarget: [String: String]?
  /// A tapped message notification's chat (or "requests"), until the app listens.
  static var queuedOpen: (method: String, arg: String)?
  static var savedBrightness: CGFloat?
  static var queuedReplies: [(chat: String, text: String, done: () -> Void)] = []

  private func registerReplyChannel() {
    let channel = FlutterMethodChannel(name: "peerx/reply", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "ready" {
        // The app side is listening now: hand over answers that came in first.
        AppDelegate.replyReady = true
        let waiting = AppDelegate.queuedReplies
        AppDelegate.queuedReplies = []
        for r in waiting { AppDelegate.sendReply(r.chat, r.text, r.done) }
        if let target = AppDelegate.queuedTarget {
          AppDelegate.queuedTarget = nil
          AppDelegate.replyChannel?.invokeMethod("pzOpen", arguments: target)
        }
        if let open = AppDelegate.queuedOpen {
          AppDelegate.queuedOpen = nil
          AppDelegate.replyChannel?.invokeMethod(open.method, arguments: open.arg)
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    AppDelegate.replyChannel = channel
  }

  /// Passes an answer typed in a notification to the app, which sends it. The
  /// phone is kept awake for a few seconds for that.
  static func sendReply(_ chat: String, _ text: String, _ done: @escaping () -> Void) {
    var task = UIBackgroundTaskIdentifier.invalid
    task = UIApplication.shared.beginBackgroundTask {
      UIApplication.shared.endBackgroundTask(task)
    }
    let finish = {
      done()
      if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }
    if replyReady, let ch = replyChannel {
      ch.invokeMethod("reply", arguments: ["chat": chat, "text": text]) { _ in finish() }
    } else {
      queuedReplies.append((chat: chat, text: text, done: finish))
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier == "peerx.reply", let typed = response as? UNTextInputNotificationResponse {
      // Remote pushes name the chat in their thread; ones made by the app keep it in the payload.
      let content = response.notification.request.content
      var chat = content.threadIdentifier
      if chat == "messages" || chat.isEmpty,
         let payload = content.userInfo["payload"] as? String,
         let data = payload.data(using: .utf8),
         let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
         let id = json["conversationId"] as? String {
        chat = id
      }
      if !chat.isEmpty, !typed.userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        AppDelegate.sendReply(chat, typed.userText, completionHandler)
        return
      }
    }
    // A PeerZ push was tapped: tell the app where it leads.
    let info = response.notification.request.content.userInfo
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let kind = info["pzk"] as? String {
      let target = ["k": kind, "i": (info["pzi"] as? String) ?? "", "f": (info["pzf"] as? String) ?? ""]
      if AppDelegate.replyReady, let ch = AppDelegate.replyChannel {
        ch.invokeMethod("pzOpen", arguments: target)
      } else {
        AppDelegate.queuedTarget = target
      }
    }
    // A message (or "wants to connect") push was tapped: open that chat.
    // Notifications the app made itself carry a payload and are handled by
    // the plugin instead.
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier, info["pzk"] == nil, info["payload"] == nil {
      let content = response.notification.request.content
      var open: (method: String, arg: String)?
      switch info["msgType"] as? String {
      case "message":
        // The notification extension names the chat (a person or a group) in the thread.
        let thread = content.threadIdentifier
        let chat = (thread.isEmpty || thread.hasPrefix("peerz")) ? ((info["sender"] as? String) ?? "") : thread
        if !chat.isEmpty, (info["to"] as? String).map({ $0 != chat }) ?? true { open = ("chatOpen", chat) }
      case "add_request":
        open = ("requestsOpen", "")
      default:
        break
      }
      if let o = open {
        if AppDelegate.replyReady, let ch = AppDelegate.replyChannel {
          ch.invokeMethod(o.method, arguments: o.arg)
        } else {
          AppDelegate.queuedOpen = o
        }
      }
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  private func registerCallChannel() {
    // During a call: screen goes dark when held to the ear, and stays on otherwise.
    AppDelegate.watchRoutes()
    guard let registrar = engine.registrar(forPlugin: "PeerXCall") else { return }
    let channel = FlutterMethodChannel(name: "peerx/call", binaryMessenger: registrar.messenger())
    // A screenshot while a PeerZ snap is open is reported to the sender.
    NotificationCenter.default.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { _ in
      channel.invokeMethod("screenshot", arguments: nil)
    }
    // PeerX Cloud in the Files app (ios/CloudFiles): shown, hidden, refreshed.
    let filesChannel = FlutterMethodChannel(name: "peerx/cloudfiles", binaryMessenger: registrar.messenger())
    filesChannel.setMethodCallHandler { call, result in CloudFilesHost.handle(call.method, call.arguments, result) }
    AppDelegate.graceChannel = channel
    channel.setMethodCallHandler { call, result in
      let on = (call.arguments as? Bool) ?? false
      DispatchQueue.main.async {
        switch call.method {
        case "headset":
          result(AppDelegate.headsetAvailable())
          return
        case "secure":
          AppDelegate.setSecure(on)
          result(nil)
          return
        case "clearNotifications":
          // A chat was read: take its notifications off the screen.
          let thread = (call.arguments as? String) ?? ""
          let center = UNUserNotificationCenter.current()
          center.getDeliveredNotifications { list in
            let ids = list.filter {
              $0.request.content.threadIdentifier == thread ||
                (($0.request.content.userInfo["payload"] as? String)?.contains(thread) ?? false)
            }.map { $0.request.identifier }
            if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
          }
          result(nil)
          return
        case "buzz":
          AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
          result(nil)
          return
        case "setRoute":
          result(AppDelegate.setCallRoute((call.arguments as? String) ?? "phone"))
          return
        case "getRoute":
          result(AppDelegate.currentCallRoute())
          return
        case "proximity": UIDevice.current.isProximityMonitoringEnabled = on
        case "keepAwake": UIApplication.shared.isIdleTimerDisabled = on
        case "brightness":
          // PeerY: full brightness while showing codes, then back as it was.
          if on {
            if AppDelegate.savedBrightness == nil { AppDelegate.savedBrightness = UIScreen.main.brightness }
            UIScreen.main.brightness = 1.0
          } else if let b = AppDelegate.savedBrightness {
            UIScreen.main.brightness = b
            AppDelegate.savedBrightness = nil
          }
        case "audioPrepare":
          AppDelegate.prepareCallAudio()
          result(nil)
          return
        case "audioRepair":
          let state = AppDelegate.repairCallAudio()
          result(state)
          return
        case "audioStart":
          let state = AppDelegate.startCallAudio()
          result(state)
          return
        case "callkitAudio":
          // Whether CallKit has handed the audio over (answered on the system screen).
          result(AppDelegate.callkitAudioOn)
          return
        case "pdfThumb":
          // A small picture of a PDF's first page (PeerX Cloud previews).
          let args = call.arguments as? [String: Any]
          let path = args?["path"] as? String ?? ""
          let size = CGFloat(args?["size"] as? Int ?? 360)
          DispatchQueue.global(qos: .userInitiated).async {
            var out: FlutterStandardTypedData? = nil
            if let doc = CGPDFDocument(URL(fileURLWithPath: path) as CFURL), let page = doc.page(at: 1) {
              let box = page.getBoxRect(.mediaBox)
              if box.width > 0 && box.height > 0 {
                let scale = size / max(box.width, box.height)
                let w = box.width * scale, h = box.height * scale
                let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
                let img = r.image { ctx in
                  UIColor.white.setFill()
                  ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                  ctx.cgContext.translateBy(x: 0, y: h)
                  ctx.cgContext.scaleBy(x: scale, y: -scale)
                  ctx.cgContext.translateBy(x: -box.minX, y: -box.minY)
                  ctx.cgContext.drawPDFPage(page)
                }
                if let d = img.jpegData(compressionQuality: 0.7) { out = FlutterStandardTypedData(bytes: d) }
              }
            }
            DispatchQueue.main.async { result(out) }
          }
          return
        case "graceStart":
          // Leaving the app: a short window to keep the connection, so a quick
          // switch back is instant. Returns the seconds granted (0 if none).
          result(AppDelegate.startGrace())
          return
        case "graceEnd":
          AppDelegate.endGrace()
        default: break
        }
        result(nil)
      }
    }
  }

  // MARK: - A short stay in the background

  static var graceTask: UIBackgroundTaskIdentifier = .invalid

  /// Asks iOS for a little time in the background. The app closes its
  /// connection itself well before this runs out (never left looking open
  /// while frozen); if iOS ends it early, the connection closes now.
  static func startGrace() -> Int {
    endGrace()
    graceTask = UIApplication.shared.beginBackgroundTask(withName: "peerx-grace") {
      AppDelegate.graceExpiring()
    }
    if graceTask == .invalid { return 0 }
    let left = UIApplication.shared.backgroundTimeRemaining
    // backgroundTimeRemaining can be DBL_MAX (finite but too big for Int).
    guard left.isFinite, left > 0 else { return 30 }
    return Int(min(left, 30))
  }

  static func endGrace() {
    if graceTask != .invalid {
      UIApplication.shared.endBackgroundTask(graceTask)
      graceTask = .invalid
    }
  }

  static var graceChannel: FlutterMethodChannel?

  private static func graceExpiring() {
    // Out of time: tell the app to close now, then let iOS freeze it.
    graceChannel?.invokeMethod("graceOver", arguments: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { endGrace() }
  }

  // MARK: - Call pushes (PushKit)

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else { completion(); return }
    // iOS requires every call push to show a call right away, so this never
    // bails out: if the message can't be read, it rings with what it has.
    let info = payload.dictionaryPayload
    let sender = (info["sender"] as? String) ?? ""
    let cancel = (info["cancel"] as? Bool) ?? false
    // The relay passes the call's ID, so this screen and the call that
    // arrives in the app are the same call.
    var callId = (info["callId"] as? String).flatMap { UUID(uuidString: $0)?.uuidString.lowercased() } ?? UUID().uuidString
    var name = sender.isEmpty ? "PeerX" : String(sender.prefix(8)).uppercased()

    if let store = CallPushStore.load(), let contact = store.contacts[sender] {
      if let n = contact.name, !n.isEmpty { name = n }
      if info["callId"] == nil,
         let ct = info["ciphertext"] as? String,
         contact.pk != sender,
         let text = CallPushCrypto.decrypt(ciphertextB64: ct, privB64: store.priv, peerPubB64: contact.pk),
         let id = callIdOf(text) {
        callId = id
      }
    }

    // "Call me": a ring this phone set up for itself. The name was kept here
    // (never sent to the server).
    var fake = false
    if let raw = UserDefaults.standard.string(forKey: "flutter.fake_calls_v1"),
       let d = raw.data(using: .utf8),
       let all = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
       let entry = all[callId.lowercased()] as? [String: Any] {
      fake = true
      name = (entry["n"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "PeerX"
    }

    let data = flutter_callkit_incoming.Data(id: callId, nameCaller: name, handle: fake ? "Mobile" : "PeerX voice call", type: 0)
    data.appName = "PeerX"
    data.duration = 45000
    data.extra = fake ? ["sender": sender, "fake": "1"] : ["sender": sender]
    data.supportsVideo = false
    data.maximumCallGroups = 1
    data.maximumCallsPerCallGroup = 1
    data.includesCallsInRecents = UserDefaults.standard.bool(forKey: "pxCallsInRecents")
    // WebRTC sets the audio up itself (see onAccept). If the plugin does it
    // too, it changes the mode and sample rate under a running call and the
    // sound can drop out.
    data.configureAudioSession = false
    data.audioSessionActive = true
    guard let plugin = SwiftFlutterCallkitIncomingPlugin.sharedInstance else {
      completion()
      return
    }
    if cancel {
      // The caller hung up before this phone answered. iOS still wants a call
      // reported for every call push; reporting the same call again is
      // allowed, then it's ended.
      plugin.showCallkitIncoming(data, fromPushKit: true) {
        plugin.endCall(data)
        completion()
      }
      return
    }
    plugin.showCallkitIncoming(data, fromPushKit: true) { completion() }
  }

  // MARK: - CallKit (system call screen)

  /// Answered on the system screen: set the audio up for a voice call (the
  /// way WebRTC wants it) before CallKit switches it on.
  func onAccept(_ call: Call, _ action: CXAnswerCallAction) {
    // CallKit only hands the audio over if the app is set up for a voice call
    // when the answer is fulfilled.
    AppDelegate.setCallCategory()
    action.fulfill()
  }

  /// Play-and-record voice call audio (earpiece, echo cancelling).
  static func setCallCategory() {
    let s = AVAudioSession.sharedInstance()
    do {
      try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    } catch {
      do { try s.setCategory(.playAndRecord, options: [.allowBluetooth]) } catch {
      }
    }
  }

  /// Makes sure the call's audio is on. When CallKit didn't hand it over (a
  /// call made or answered inside the app), it's switched on through WebRTC's
  /// own session, so WebRTC knows it's active and starts the microphone.
  static func startCallAudio() -> String {
    if !callkitAudioOn {
      let rtc = RTCAudioSession.sharedInstance()
      rtc.lockForConfiguration()
      do {
        try rtc.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
      } catch {
      }
      if !rtc.isActive {
        try? rtc.setActive(true)
      }
      rtc.unlockForConfiguration()
    }
    return engineState()
  }

  /// Before an outgoing call starts: put the audio in voice-call mode, so when
  /// CallKit activates it the audio engine can start (the same setup the
  /// answering phone gets when you accept).
  static func prepareCallAudio() {
    let rtc = RTCAudioSession.sharedInstance()
    rtc.lockForConfiguration()
    do {
      try rtc.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    } catch {
    }
    rtc.unlockForConfiguration()
  }

  /// The audio engine didn't come up: switch it off and on again.
  static func repairCallAudio() -> String {
    if let adm = FlutterWebRTCPlugin.sharedSingleton()?.peerConnectionFactory?.audioDeviceModule {
      _ = adm.setMicrophoneMuted(false)
      if !adm.isRecording {
        // The mic isn't capturing: start it directly.
        let r = adm.initAndStartRecording()
      }
      if !adm.isEngineRunning {
        adm.setEngineAvailability(RTCAudioEngineAvailability(isInputAvailable: false, isOutputAvailable: false))
        adm.setEngineAvailability(RTCAudioEngineAvailability(isInputAvailable: true, isOutputAvailable: true))
      }
    }
    return engineState()
  }

  static func engineState() -> String {
    let adm = FlutterWebRTCPlugin.sharedSingleton()?.peerConnectionFactory?.audioDeviceModule
    return "engine=\(adm?.isEngineRunning ?? false) playing=\(adm?.isPlaying ?? false) recording=\(adm?.isRecording ?? false) recInit=\(adm?.isRecordingInitialized ?? false) micMuted=\(adm?.isMicrophoneMuted ?? false) callkit=\(callkitAudioOn) \(audioState())"
  }
  func onDecline(_ call: Call, _ action: CXEndCallAction) { action.fulfill() }
  func onEnd(_ call: Call, _ action: CXEndCallAction) {
    action.fulfill()
  }
  func onTimeOut(_ call: Call) {}
  func providerDidReset() {}

  /// CallKit now owns the audio: hand it to WebRTC and start sound.
  /// True between CallKit handing the audio over and taking it back. Sound
  /// for a call answered on the system screen can only start after this; the
  /// app waits for it before starting the call's audio.
  static var callkitAudioOn = false

  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    let rtc = RTCAudioSession.sharedInstance()
    rtc.audioSessionDidActivate(audioSession)
    AppDelegate.callkitAudioOn = true
  }

  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    let rtc = RTCAudioSession.sharedInstance()
    // Sound is switched off when the call ends (the app does it), not here: a
    // system call closed just before an in-app call would cut its sound.
    rtc.audioSessionDidDeactivate(audioSession)
    AppDelegate.callkitAudioOn = false
  }

  /// The call ID inside a decrypted call offer: "\u{1}peerx:call:{...}".
  private func callIdOf(_ text: String) -> String? {
    let prefix = "\u{1}peerx:call:"
    guard text.hasPrefix(prefix),
          let json = String(text.dropFirst(prefix.count)).data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
          (obj["a"] as? String) == "offer",
          let id = obj["i"] as? String, !id.isEmpty else { return nil }
    return id
  }

  // MARK: - Regular pushes

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Foundation.Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
  }
}

func audioState() -> String {
  let s = AVAudioSession.sharedInstance()
  let rtc = RTCAudioSession.sharedInstance()
  return "cat=\(s.category.rawValue) mode=\(s.mode.rawValue) rate=\(s.sampleRate) rtcActive=\(rtc.isActive) rtcEnabled=\(rtc.isAudioEnabled) inputs=\(s.currentRoute.inputs.count) outputs=\(s.currentRoute.outputs.map { $0.portType.rawValue })"
}

// MARK: - MessagingDelegate
extension AppDelegate: MessagingDelegate {
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
  }
}

// MARK: - Reading a call push
// Same snapshot and crypto as ios/NotificationService/NotificationService.swift
// (lib/core/identity/shared_push_store.dart writes the snapshot).

struct CallPushStore: Decodable {
  struct Contact: Decodable {
    let pk: String
    let name: String?
    let status: String
  }

  let priv: String
  let contacts: [String: Contact]

  static func load() -> CallPushStore? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "peerx_shared",
      kSecAttrAccount as String: "push_store",
      kSecAttrAccessGroup as String: "F8WG3W8WKS.com.mistyozai.peerx.shared",
      kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Foundation.Data else { return nil }
    return try? JSONDecoder().decode(CallPushStore.self, from: data)
  }
}

enum CallPushCrypto {
  static func decrypt(ciphertextB64: String, privB64: String, peerPubB64: String) -> String? {
    guard let privData = Foundation.Data(base64Encoded: privB64),
          let peerData = Foundation.Data(base64Encoded: peerPubB64),
          let blob = Foundation.Data(base64Encoded: ciphertextB64),
          blob.count > 28 else { return nil }
    do {
      let priv = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privData)
      let pub = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerData)
      let shared = try priv.sharedSecretFromKeyAgreement(with: pub)
      let key = shared.withUnsafeBytes { SymmetricKey(data: Foundation.Data($0)) }
      let nonce = try AES.GCM.Nonce(data: blob.prefix(12))
      let box = try AES.GCM.SealedBox(
        nonce: nonce,
        ciphertext: blob.dropFirst(12).dropLast(16),
        tag: blob.suffix(16)
      )
      return String(data: try AES.GCM.open(box, using: key), encoding: .utf8)
    } catch {
      return nil
    }
  }
}

// MARK: - Sticker cut-out

extension AppDelegate {
  /// Lifts the main subject out of a photo (iOS 17 and later) and returns the
  /// path of a transparent PNG, or nil if this phone can't do it.
  func registerCutoutChannel() {
    let channel = FlutterMethodChannel(name: "peerx/cutout", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "cutout", let path = call.arguments as? String else { result(FlutterMethodNotImplemented); return }
      DispatchQueue.global(qos: .userInitiated).async {
        let out = AppDelegate.cutOut(path: path)
        DispatchQueue.main.async { result(out) }
      }
    }
  }

  static func cutOut(path: String) -> String? {
    guard #available(iOS 17.0, *) else { return nil }
    guard let original = UIImage(contentsOfFile: path) else { return nil }
    // Draw it upright and no bigger than 1024 points, so the result is light.
    let longest = max(original.size.width, original.size.height)
    let scale = min(1, 1024 / max(longest, 1))
    let size = CGSize(width: original.size.width * scale, height: original.size.height * scale)
    let fmt = UIGraphicsImageRendererFormat.default()
    fmt.scale = 1
    let upright = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
    guard let cg = upright.cgImage else { return nil }
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do {
      try handler.perform([request])
      guard let obs = request.results?.first else { return nil }
      let buffer = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: true)
      let ci = CIImage(cvPixelBuffer: buffer)
      guard let out = CIContext().createCGImage(ci, from: ci.extent),
            let png = UIImage(cgImage: out).pngData() else { return nil }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("cutout-\(UUID().uuidString).png")
      try png.write(to: url)
      return url.path
    } catch {
      return nil
    }
  }
}

// MARK: - Call audio route (phone, speaker, headphones)

extension AppDelegate {
  /// Wired headphones stay plugged in even while the sound is sent to the
  /// speaker, and the system then stops listing them. This remembers them.
  static var wiredPlugged = false
  private static var watching = false

  static func watchRoutes() {
    if watching { return }
    watching = true
    let outs = AVAudioSession.sharedInstance().currentRoute.outputs
    wiredPlugged = outs.contains { $0.portType == .headphones }
    NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { n in
      guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
      if reason == .newDeviceAvailable {
        if AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .headphones }) { wiredPlugged = true }
      } else if reason == .oldDeviceUnavailable,
                let prev = n.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription,
                prev.outputs.contains(where: { $0.portType == .headphones }) {
        wiredPlugged = false
      }
    }
  }

  private static let headsetInputs: Set<AVAudioSession.Port> = [.bluetoothHFP, .headsetMic, .usbAudio, .bluetoothLE]

  /// Whether headphones or a Bluetooth headset are connected, even when the
  /// sound is on the speaker or the phone's own earpiece.
  static func headsetAvailable() -> Bool {
    let s = AVAudioSession.sharedInstance()
    let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
    if s.currentRoute.outputs.contains(where: { ports.contains($0.portType) }) { return true }
    if wiredPlugged { return true }
    return (s.availableInputs ?? []).contains { headsetInputs.contains($0.portType) }
  }

  /// "speaker", "phone" (the earpiece) or "headset", from where the sound goes now.
  static func currentCallRoute() -> String {
    let outs = AVAudioSession.sharedInstance().currentRoute.outputs
    if outs.contains(where: { $0.portType == .builtInSpeaker }) { return "speaker" }
    if outs.contains(where: { $0.portType == .builtInReceiver }) { return "phone" }
    return outs.isEmpty ? "" : "headset"
  }

  /// Sends the call sound to the speaker, the earpiece or the headset.
  @discardableResult
  static func setCallRoute(_ route: String) -> String {
    let rtc = RTCAudioSession.sharedInstance()
    let s = AVAudioSession.sharedInstance()
    rtc.lockForConfiguration()
    defer { rtc.unlockForConfiguration() }
    // So taps and system sounds still work while the microphone is on.
    try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
    do {
      switch route {
      case "speaker":
        try rtc.overrideOutputAudioPort(.speaker)
      case "headset":
        try rtc.overrideOutputAudioPort(.none)
        if let input = (s.availableInputs ?? []).first(where: { headsetInputs.contains($0.portType) }) {
          try? s.setPreferredInput(input)
        } else {
          try? s.setPreferredInput(nil)
        }
      default:
        // The earpiece. A connected Bluetooth headset is steered away from by
        // asking for the phone's own microphone.
        try rtc.overrideOutputAudioPort(.none)
        if let mic = (s.availableInputs ?? []).first(where: { $0.portType == .builtInMic }) {
          try? s.setPreferredInput(mic)
        }
      }
    } catch {
    }
    return currentCallRoute()
  }
}

// MARK: - Hiding the screen from screenshots

extension AppDelegate {
  private static var secureField: UITextField?

  /// A text field that hides its contents from screenshots and recordings.
  /// The whole window is placed inside it, so while it is on, captures of the
  /// app come out blank. (iOS has no direct switch for this.)
  static func setSecure(_ on: Bool) {
    guard let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow }) else { return }
    if secureField == nil {
      let field = UITextField()
      field.isUserInteractionEnabled = false
      field.isSecureTextEntry = false
      window.addSubview(field)
      // The field covers the whole window, so the window drawn inside it
      // stays exactly where it was.
      field.frame = window.bounds
      field.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.layer.superlayer?.addSublayer(field.layer)
      // The layer that hides itself from captures is the last one from iOS 17
      // on (the first one before). Using the wrong one shrinks the whole app
      // into a corner.
      if #available(iOS 17.0, *) {
        field.layer.sublayers?.last?.addSublayer(window.layer)
      } else {
        field.layer.sublayers?.first?.addSublayer(window.layer)
      }
      secureField = field
    }
    secureField?.isSecureTextEntry = on
  }
}

// MARK: - PeerZ face lenses (Apple Vision, on the phone)

extension AppDelegate {
  func registerFaceChannel() {
    let channel = FlutterMethodChannel(name: "peerx/face", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      DispatchQueue.global(qos: .userInitiated).async {
        var faces: [[String: Any]] = []
        if call.method == "file", let path = args["path"] as? String,
           let img = UIImage(contentsOfFile: path), let cg = img.cgImage {
          faces = AppDelegate.findFaces(VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:]))
        } else if call.method == "frame", let data = args["bytes"] as? FlutterStandardTypedData,
                  let w = args["w"] as? Int, let h = args["h"] as? Int, let bpr = args["bpr"] as? Int, w > 0, h > 0 {
          let rot = args["rot"] as? Int ?? 0
          var buffer: CVPixelBuffer?
          CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &buffer)
          if let pb = buffer {
            CVPixelBufferLockBaseAddress(pb, [])
            if let dst = CVPixelBufferGetBaseAddress(pb) {
              let dbpr = CVPixelBufferGetBytesPerRow(pb)
              data.data.withUnsafeBytes { raw in
                guard let src = raw.baseAddress else { return }
                for row in 0..<h where (row + 1) * bpr <= raw.count {
                  memcpy(dst + row * dbpr, src + row * bpr, min(bpr, dbpr))
                }
              }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let o: CGImagePropertyOrientation = rot == 90 ? .right : (rot == 180 ? .down : (rot == 270 ? .left : .up))
            faces = AppDelegate.findFaces(VNImageRequestHandler(cvPixelBuffer: pb, orientation: o, options: [:]))
          }
        }
        DispatchQueue.main.async { result(faces) }
      }
    }
  }

  /// Faces as 0..1 points with the top left as the start, like the app expects.
  static func findFaces(_ handler: VNImageRequestHandler) -> [[String: Any]] {
    let req = VNDetectFaceLandmarksRequest()
    do { try handler.perform([req]) } catch { return [] }
    return (req.results ?? []).map { f -> [String: Any] in
      let b = f.boundingBox
      func flip(_ x: CGFloat, _ y: CGFloat) -> [Double] { [Double(x), Double(1 - y)] }
      func inBox(_ p: CGPoint) -> [Double] { flip(b.minX + p.x * b.width, b.minY + p.y * b.height) }
      func center(_ r: VNFaceLandmarkRegion2D?) -> Any {
        guard let r = r, r.pointCount > 0 else { return NSNull() }
        let ps = r.normalizedPoints
        let cx = ps.reduce(0) { $0 + $1.x } / CGFloat(ps.count)
        let cy = ps.reduce(0) { $0 + $1.y } / CGFloat(ps.count)
        return inBox(CGPoint(x: cx, y: cy))
      }
      func lowest(_ r: VNFaceLandmarkRegion2D?) -> Any {
        guard let r = r, r.pointCount > 0, let p = r.normalizedPoints.min(by: { $0.y < $1.y }) else { return NSNull() }
        return inBox(p)
      }
      return [
        "box": [Double(b.minX), Double(1 - b.maxY), Double(b.maxX), Double(1 - b.minY)],
        "le": center(f.landmarks?.leftEye),
        "re": center(f.landmarks?.rightEye),
        "nose": lowest(f.landmarks?.nose),
        "mouth": lowest(f.landmarks?.outerLips),
      ]
    }
  }
}

/// The system's contact picker: the app gets only the one card the person
/// chooses, so no contacts permission is needed. Answers with a vCard.
final class ContactPicker: NSObject, CNContactPickerDelegate {
  static let shared = ContactPicker()
  private var result: FlutterResult?

  func pick(_ result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
      while let next = top?.presentedViewController { top = next }
      guard let host = top else { result(nil); return }
      self.result?(nil)
      self.result = result
      let picker = CNContactPickerViewController()
      picker.delegate = self
      host.present(picker, animated: true)
    }
  }

  func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    result?(nil)
    result = nil
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    let data = try? CNContactVCardSerialization.data(with: [contact])
    result?(data.flatMap { String(data: $0, encoding: .utf8) })
    result = nil
  }
}


// MARK: - Voice message transcripts

extension AppDelegate {
  /// Turns a voice message into text on this phone only. Apple's on-device
  /// recognizer is required: if the phone can't do it offline, it says so
  /// instead of sending the audio anywhere.
  func registerSpeechChannel() {
    let channel = FlutterMethodChannel(name: "peerx/speech", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "transcribe",
            let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else { result(FlutterMethodNotImplemented); return }
      let lang = args["lang"] as? String
      AppDelegate.askSpeech { ok in
        guard ok else { result(FlutterError(code: "denied", message: nil, details: nil)); return }
        AppDelegate.transcribe(path: path, lang: lang) { text, code in
          DispatchQueue.main.async {
            if let text = text { result(text) } else { result(FlutterError(code: code ?? "failed", message: nil, details: nil)) }
          }
        }
      }
    }
  }

  static func askSpeech(_ done: @escaping (Bool) -> Void) {
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: done(true)
    case .notDetermined:
      SFSpeechRecognizer.requestAuthorization { s in DispatchQueue.main.async { done(s == .authorized) } }
    default: done(false)
    }
  }

  static var speechTask: SFSpeechRecognitionTask?

  static func transcribe(path: String, lang: String?, done: @escaping (String?, String?) -> Void) {
    // The phone's language first, then the app's, then English.
    var recognizer: SFSpeechRecognizer?
    for id in [lang, Locale.current.identifier, "en-US"].compactMap({ $0 }) {
      if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.supportsOnDeviceRecognition {
        recognizer = r
        break
      }
    }
    guard let rec = recognizer, rec.isAvailable else { done(nil, "unavailable"); return }
    let request = SFSpeechURLRecognitionRequest(url: URL(fileURLWithPath: path))
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    if #available(iOS 16.0, *) { request.addsPunctuation = true }
    var finished = false
    speechTask = rec.recognitionTask(with: request) { res, err in
      if finished { return }
      if let res = res, res.isFinal {
        finished = true
        let text = res.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
        done(text.isEmpty ? nil : text, text.isEmpty ? "empty" : nil)
      } else if let err = err as NSError? {
        finished = true
        // 1110: no speech was heard.
        done(nil, err.code == 1110 ? "empty" : "failed")
      }
    }
  }
}


// MARK: - Location: "Always" and still map pictures

/// Asks iOS to upgrade location to "Always" and reports what it ends up as.
final class AlwaysAsker: NSObject, CLLocationManagerDelegate {
  static let shared = AlwaysAsker()
  private let manager = CLLocationManager()
  private var waiting: ((String) -> Void)?

  static func status(_ m: CLLocationManager) -> String {
    let s: CLAuthorizationStatus
    if #available(iOS 14.0, *) { s = m.authorizationStatus } else { s = CLLocationManager.authorizationStatus() }
    switch s {
    case .authorizedAlways: return "always"
    case .authorizedWhenInUse: return "whenInUse"
    case .notDetermined: return "notDetermined"
    default: return "denied"
    }
  }

  func ask(_ done: @escaping (String) -> Void) {
    manager.delegate = self
    let now = AlwaysAsker.status(manager)
    if now != "whenInUse" { done(now); return }
    waiting = done
    manager.requestAlwaysAuthorization()
    // iOS shows this question only once ever; after that nothing happens.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self = self, let w = self.waiting, UIApplication.shared.applicationState == .active else { return }
      self.waiting = nil
      w(AlwaysAsker.status(self.manager))
    }
  }

  func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
    let s = AlwaysAsker.status(m)
    if s == "whenInUse" { return }
    if let w = waiting { waiting = nil; w(s) }
  }
}

extension AppDelegate {
  static var placeChannel: FlutterMethodChannel?

  func registerPlaceChannel() {
    let channel = FlutterMethodChannel(name: "peerx/place", binaryMessenger: engine.binaryMessenger)
    AppDelegate.placeChannel = channel
    // Stop tapped on the Lock Screen while the app is running.
    NotificationCenter.default.addObserver(forName: Notification.Name("PXStopShare"), object: nil, queue: .main) { n in
      _ = PXStopRequests.take()
      AppDelegate.placeChannel?.invokeMethod("stop", arguments: ["id": (n.object as? String) ?? "all"])
    }
    // Sharing was on when PeerX closed: listen for big moves again.
    if UserDefaults.standard.bool(forKey: SigWatcher.key) { SigWatcher.shared.start() }
    channel.setMethodCallHandler { call, result in
      let a = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "keepAlive":
        if (a["on"] as? Bool) == true { SigWatcher.shared.start() } else { SigWatcher.shared.stop() }
        result(nil)
      case "takeStops":
        result(PXStopRequests.take())
      case "liveStart":
        if #available(iOS 16.2, *) {
          LiveActivities.start(kind: a["kind"] as? String ?? "share", id: a["id"] as? String ?? "", name: a["name"] as? String ?? "", untilMs: (a["until"] as? NSNumber)?.doubleValue ?? 0)
        }
        result(nil)
      case "liveUpdate":
        if #available(iOS 16.2, *) {
          LiveActivities.update(id: a["id"] as? String ?? "", atMs: (a["at"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970 * 1000)
        }
        result(nil)
      case "liveEnd":
        if #available(iOS 16.2, *) { LiveActivities.end(id: a["id"] as? String ?? "") }
        result(nil)
      case "askAlways":
        AlwaysAsker.shared.ask { s in DispatchQueue.main.async { result(s) } }
      case "snapshot":
        guard let a = call.arguments as? [String: Any],
              let lat = a["lat"] as? Double, let lon = a["lon"] as? Double,
              let w = a["w"] as? Double, let h = a["h"] as? Double else { result(nil); return }
        let span = a["span"] as? Double ?? 0.006
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon), span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        o.size = CGSize(width: w, height: h)
        o.scale = a["scale"] as? Double ?? 3
        o.traitCollection = UITraitCollection(userInterfaceStyle: (a["dark"] as? Bool ?? false) ? .dark : .light)
        MKMapSnapshotter(options: o).start(with: .global(qos: .userInitiated)) { snap, _ in
          let png = snap?.image.pngData()
          DispatchQueue.main.async { result(png.map { FlutterStandardTypedData(bytes: $0) }) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}


/// Lock Screen and Dynamic Island for live location.
@available(iOS 16.2, *)
enum LiveActivities {
  static func start(kind: String, id: String, name: String, untilMs: Double) {
    guard !id.isEmpty, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    if Activity<PeerXLiveAttributes>.activities.contains(where: { $0.attributes.shareId == id }) { return }
    let until: Date? = untilMs > 0 ? Date(timeIntervalSince1970: untilMs / 1000) : nil
    let attrs = PeerXLiveAttributes(kind: kind, name: name, shareId: id, until: until)
    let content = ActivityContent(state: PeerXLiveAttributes.ContentState(updatedAt: Date()), staleDate: until)
    _ = try? Activity.request(attributes: attrs, content: content, pushType: nil)
  }

  static func update(id: String, atMs: Double) {
    for a in Activity<PeerXLiveAttributes>.activities where a.attributes.shareId == id {
      let content = ActivityContent(state: PeerXLiveAttributes.ContentState(updatedAt: Date(timeIntervalSince1970: atMs / 1000)), staleDate: a.attributes.until)
      Task { await a.update(content) }
    }
  }

  static func end(id: String) {
    for a in Activity<PeerXLiveAttributes>.activities where a.attributes.shareId == id {
      Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
  }
}

/// While live location is shared: iOS wakes PeerX after a big move (about
/// 500 m) even if it was swiped away, so a fresh spot can be sent.
final class SigWatcher: NSObject, CLLocationManagerDelegate {
  static let shared = SigWatcher()
  static let key = "pxKeepAlive"
  private let manager = CLLocationManager()
  private var task: UIBackgroundTaskIdentifier = .invalid

  func start() {
    UserDefaults.standard.set(true, forKey: SigWatcher.key)
    manager.delegate = self
    guard CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
    manager.startMonitoringSignificantLocationChanges()
  }

  func stop() {
    UserDefaults.standard.set(false, forKey: SigWatcher.key)
    manager.stopMonitoringSignificantLocationChanges()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    // Some time to connect and send, then back to sleep.
    if task == .invalid {
      task = UIApplication.shared.beginBackgroundTask(withName: "pxLiveLocation") { [weak self] in self?.finish() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.finish() }
    }
    // The app may still be starting up; give it a moment to listen.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
      AppDelegate.placeChannel?.invokeMethod("woke", arguments: nil)
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

  private func finish() {
    if task != .invalid {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
}

// MARK: - PeerX Cloud in the Files app

/// Adds PeerX Cloud to Files (once the app has shared the account key with
/// the extension), takes it away on logging out, and tells Files to look
/// again after the app changed something.
enum CloudFilesHost {
  static func handle(_ method: String, _ args: Any?, _ result: @escaping FlutterResult) {
    guard #available(iOS 16.0, *) else { result(nil); return }
    // The name Files shows; with "Show storage in Files" on it carries the
    // space used. Adding the same domain again with a new name renames it.
    let name = ((args as? [String: Any])?["name"] as? String) ?? "PeerX Cloud"
    let domain = NSFileProviderDomain(identifier: NSFileProviderDomainIdentifier("peerx-cloud"), displayName: name)
    switch method {
    case "show":
      NSFileProviderManager.getDomainsWithCompletionHandler { domains, _ in
        let existing = domains.first { $0.identifier == domain.identifier }
        func done() {
          NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
          DispatchQueue.main.async { result(nil) }
        }
        if let e = existing, e.displayName == name { done(); return }
        NSFileProviderManager.add(domain) { _ in
          guard existing != nil else { done(); return }
          // Already there under another name: check the new name took.
          NSFileProviderManager.getDomainsWithCompletionHandler { after, _ in
            if after.first(where: { $0.identifier == domain.identifier })?.displayName == name { done(); return }
            NSFileProviderManager.remove(domain) { _ in
              NSFileProviderManager.add(domain) { _ in done() }
            }
          }
        }
      }
    case "hide":
      NSFileProviderManager.remove(domain) { _ in DispatchQueue.main.async { result(nil) } }
    case "changed":
      NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}


// MARK: - PeerX Shield (DNS tunnel, or Apple's encrypted DNS setting)

extension AppDelegate {
  static let shieldBundle = "com.mistyozai.peerx.Shield"

  func registerShieldChannel() {
    let channel = FlutterMethodChannel(name: "peerx/shield", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "privateStart": self.shieldStart(args, result)
      case "privateStop": self.shieldStop(result)
      case "pause": self.shieldMessage(["pause": args["until"] ?? 0], result)
      case "lightSet": self.lightSet(args["url"] as? String ?? "", result)
      case "lightRemove": self.lightRemove(result)
      case "stats": self.shieldStats(result)
      case "permState":
        self.shieldManager { m in DispatchQueue.main.async { result(m != nil) } }
      case "permAsk": self.shieldAsk(result)
      case "vpnStart": self.vpnStart(args, result)
      case "vpnSet": self.shieldMessage(args, result)
      case "allowSet": self.shieldMessage(["allow": args["allow"] ?? []], result)
      case "vpnStop": self.shieldStop(result)
      case "vpnInfo": self.vpnInfo(result)
      case "vpnKeygen":
        let k = Curve25519.KeyAgreement.PrivateKey()
        result(["priv": k.rawRepresentation.base64EncodedString(), "pub": k.publicKey.rawRepresentation.base64EncodedString()])
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func shieldManager(_ done: @escaping (NETunnelProviderManager?) -> Void) {
    NETunnelProviderManager.loadAllFromPreferences { list, _ in
      done(list?.first { ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == AppDelegate.shieldBundle })
    }
  }

  private func shieldStart(_ cfg: [String: Any], _ result: @escaping FlutterResult) {
    shieldManager { existing in
      let m = existing ?? NETunnelProviderManager()
      let p = NETunnelProviderProtocol()
      p.providerBundleIdentifier = AppDelegate.shieldBundle
      p.serverAddress = "PeerX"
      p.providerConfiguration = cfg
      m.protocolConfiguration = p
      m.localizedDescription = "PeerX Shield"
      m.isEnabled = true
      // Stays on across restarts and network changes.
      m.onDemandRules = [NEOnDemandRuleConnect()]
      m.isOnDemandEnabled = true
      m.saveToPreferences { err in
        if let err = err as NSError? {
          DispatchQueue.main.async {
            result(FlutterError(code: err.domain == NEVPNErrorDomain && err.code == NEVPNError.configurationReadWriteFailed.rawValue ? "denied" : "failed", message: "Shield needs permission to start", details: nil))
          }
          return
        }
        m.loadFromPreferences { _ in
          let session = m.connection as? NETunnelProviderSession
          let running = m.connection.status == .connected || m.connection.status == .connecting
          if running && AppDelegate.tunnelMode != "vpn" {
            // Already running Shield: hand it the new session.
            if let data = try? JSONSerialization.data(withJSONObject: cfg) { try? session?.sendProviderMessage(data) }
            DispatchQueue.main.async { result(true) }
          } else {
            AppDelegate.tunnelMode = "shield"
            self.restart(m) { DispatchQueue.main.async { result(true) } }
          }
        }
      }
    }
  }

  static var tunnelMode: String {
    get { UserDefaults.standard.string(forKey: "px_tunnel_mode") ?? "" }
    set { UserDefaults.standard.set(newValue, forKey: "px_tunnel_mode") }
  }

  /// Stops the tunnel if it's running, then starts it with its new settings.
  private func restart(_ m: NETunnelProviderManager, _ done: @escaping () -> Void) {
    let start = {
      try? (m.connection as? NETunnelProviderSession)?.startVPNTunnel()
      done()
    }
    if m.connection.status == .disconnected || m.connection.status == .invalid { start(); return }
    var token: NSObjectProtocol?
    var finished = false
    let finish = {
      if finished { return }
      finished = true
      if let t = token { NotificationCenter.default.removeObserver(t) }
      start()
    }
    token = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: m.connection, queue: .main) { _ in
      if m.connection.status == .disconnected { finish() }
    }
    m.connection.stopVPNTunnel()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { finish() }
  }

  /// The PeerX VPN: the same tunnel, in its VPN mode, to one VPN server.
  private func vpnStart(_ cfg: [String: Any], _ result: @escaping FlutterResult) {
    UserDefaults(suiteName: AppDelegate.shareGroup)?.removeObject(forKey: "vpn_off")
    shieldManager { existing in
      let m = existing ?? NETunnelProviderManager()
      let p = NETunnelProviderProtocol()
      p.providerBundleIdentifier = AppDelegate.shieldBundle
      p.serverAddress = "PeerX"
      var c = cfg
      c["mode"] = "vpn"
      p.providerConfiguration = c
      m.protocolConfiguration = p
      m.localizedDescription = "PeerX"
      m.isEnabled = true
      m.onDemandRules = [NEOnDemandRuleConnect()]
      m.isOnDemandEnabled = true
      m.saveToPreferences { err in
        if let err = err as NSError? {
          DispatchQueue.main.async {
            result(FlutterError(code: err.domain == NEVPNErrorDomain && err.code == NEVPNError.configurationReadWriteFailed.rawValue ? "denied" : "failed", message: "The VPN needs permission to start", details: nil))
          }
          return
        }
        m.loadFromPreferences { _ in
          AppDelegate.tunnelMode = "vpn"
          self.restart(m) { DispatchQueue.main.async { result(true) } }
        }
      }
    }
  }

  private func vpnInfo(_ result: @escaping FlutterResult) {
    let g = UserDefaults(suiteName: AppDelegate.shareGroup)
    shieldManager { m in
      let st = m?.connection.status ?? .invalid
      let mode = ((m?.protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["mode"] as? String) ?? ""
      var info: [String: Any] = [:]
      if let d = g?.data(forKey: "vpn_info"), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { info = j }
      DispatchQueue.main.async {
        result([
          "mode": mode,
          "status": st == .connected ? "on" : (st == .connecting || st == .reasserting ? "connecting" : "off"),
          "off": g?.string(forKey: "vpn_off") as Any,
          "info": info,
        ])
      }
    }
  }

  /// Asks iOS once for the VPN permission (Shield stays off until turned on).
  private func shieldAsk(_ result: @escaping FlutterResult) {
    shieldManager { existing in
      if existing != nil { DispatchQueue.main.async { result(true) }; return }
      let m = NETunnelProviderManager()
      let p = NETunnelProviderProtocol()
      p.providerBundleIdentifier = AppDelegate.shieldBundle
      p.serverAddress = "PeerX"
      m.protocolConfiguration = p
      m.localizedDescription = "PeerX Shield"
      m.isEnabled = false
      m.isOnDemandEnabled = false
      m.saveToPreferences { err in DispatchQueue.main.async { result(err == nil) } }
    }
  }

  private func shieldStop(_ result: @escaping FlutterResult) {
    shieldManager { m in
      guard let m = m else { DispatchQueue.main.async { result(true) }; return }
      // Stopped, but kept: removing it would make iOS ask for permission
      // (and the passcode) again the next time Shield is turned on.
      m.isOnDemandEnabled = false
      m.saveToPreferences { _ in
        m.connection.stopVPNTunnel()
        DispatchQueue.main.async { result(true) }
      }
    }
  }

  private func shieldMessage(_ msg: [String: Any], _ result: @escaping FlutterResult) {
    shieldManager { m in
      if let m = m, let s = m.connection as? NETunnelProviderSession, let data = try? JSONSerialization.data(withJSONObject: msg) {
        try? s.sendProviderMessage(data)
      }
      DispatchQueue.main.async { result(true) }
    }
  }

  private func lightSet(_ url: String, _ result: @escaping FlutterResult) {
    guard let u = URL(string: url) else { result(FlutterError(code: "failed", message: "Bad address", details: nil)); return }
    let mgr = NEDNSSettingsManager.shared()
    mgr.loadFromPreferences { _ in
      let doh = NEDNSOverHTTPSSettings(servers: [])
      doh.serverURL = u
      mgr.dnsSettings = doh
      mgr.localizedDescription = "PeerX Shield"
      mgr.saveToPreferences { err in
        DispatchQueue.main.async {
          if err != nil { result(FlutterError(code: "failed", message: "Couldn't set PeerX Shield's DNS", details: nil)) } else { result(true) }
        }
      }
    }
  }

  private func lightRemove(_ result: @escaping FlutterResult) {
    let mgr = NEDNSSettingsManager.shared()
    mgr.loadFromPreferences { _ in
      if mgr.dnsSettings == nil { DispatchQueue.main.async { result(true) }; return }
      mgr.removeFromPreferences { _ in DispatchQueue.main.async { result(true) } }
    }
  }

  private func shieldStats(_ result: @escaping FlutterResult) {
    let g = UserDefaults(suiteName: AppDelegate.shareGroup)
    NEDNSSettingsManager.shared().loadFromPreferences { _ in
      let light = NEDNSSettingsManager.shared().isEnabled
      self.shieldManager { m in
        let status = m?.connection.status ?? .invalid
        DispatchQueue.main.async {
          result([
            "day": g?.string(forKey: "shield_day") ?? "",
            "blocked": g?.integer(forKey: "shield_blocked") ?? 0,
            "running": status == .connected,
            "lightEnabled": light,
          ])
        }
      }
    }
  }
}


// MARK: - Links into the app (peerx://web?c=… from a computer sign-in page)

extension AppDelegate {
  static var linksChannel: FlutterMethodChannel?
  static var pendingLink: String?

  static func gotLink(_ url: String) {
    pendingLink = url
    linksChannel?.invokeMethod("link", arguments: nil)
  }

  func registerLinksChannel() {
    let channel = FlutterMethodChannel(name: "peerx/links", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "take" {
        result(AppDelegate.pendingLink)
        AppDelegate.pendingLink = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    AppDelegate.linksChannel = channel
  }
}


// MARK: - AutoFill: which logins PeerX has (names only), so the keyboard can suggest them

extension AppDelegate {
  func registerAutofillChannel() {
    let channel = FlutterMethodChannel(name: "peerx/autofill", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "identities" else { result(FlutterMethodNotImplemented); return }
      let list = (call.arguments as? [[String: Any]]) ?? []
      let ids: [ASPasswordCredentialIdentity] = list.compactMap { x in
        guard let host = x["host"] as? String, !host.isEmpty, let user = x["user"] as? String, !user.isEmpty else { return nil }
        return ASPasswordCredentialIdentity(serviceIdentifier: ASCredentialServiceIdentifier(identifier: host, type: .domain), user: user, recordIdentifier: x["id"] as? String)
      }
      ASCredentialIdentityStore.shared.getState { state in
        guard state.isEnabled else { DispatchQueue.main.async { result(false) }; return }
        ASCredentialIdentityStore.shared.replaceCredentialIdentities(with: ids) { _, _ in DispatchQueue.main.async { result(true) } }
      }
    }
  }
}
