import ActivityKit
import AppIntents
import Foundation

/// A live location on the Lock Screen and in the Dynamic Island. Used by the
/// app (which starts and updates it) and by the widget (which draws it).
@available(iOS 16.1, *)
struct PeerXLiveAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    var updatedAt: Date
  }
  /// "share": mine, with Stop. "view": someone sharing with me.
  var kind: String
  var name: String
  var shareId: String
  /// When it ends; nil means until stopped.
  var until: Date?
}

/// Stops asked for from the Lock Screen, for the app to act on.
enum PXStopRequests {
  static let key = "pxStops"
  static func add(_ id: String) {
    var l = UserDefaults.standard.stringArray(forKey: key) ?? []
    l.append(id)
    UserDefaults.standard.set(l, forKey: key)
  }
  static func take() -> [String] {
    let l = UserDefaults.standard.stringArray(forKey: key) ?? []
    UserDefaults.standard.removeObject(forKey: key)
    return l
  }
}

/// The Stop button. Runs inside the app (iOS starts it in the background if
/// it was closed), which then ends the share and updates the card.
@available(iOS 17.0, *)
struct StopSharingIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop sharing location"
  static var isDiscoverable: Bool = false

  @Parameter(title: "Share")
  var shareId: String

  init() {}
  init(shareId: String) { self.shareId = shareId }

  func perform() async throws -> some IntentResult {
    PXStopRequests.add(shareId)
    await MainActor.run {
      NotificationCenter.default.post(name: Notification.Name("PXStopShare"), object: shareId)
    }
    for a in Activity<PeerXLiveAttributes>.activities where a.attributes.shareId == shareId {
      await a.end(nil, dismissalPolicy: .immediate)
    }
    return .result()
  }
}
