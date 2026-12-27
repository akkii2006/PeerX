import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PeerXLiveBundle: WidgetBundle {
  var body: some Widget {
    PeerXLiveWidget()
  }
}

struct PeerXLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PeerXLiveAttributes.self) { ctx in
      LockScreenView(ctx: ctx)
        .activityBackgroundTint(Color.black.opacity(0.8))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { ctx in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Pin().padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(title(ctx.attributes)).font(.headline).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            Sub(ctx: ctx)
            Spacer()
            StopButton(ctx: ctx)
          }
        }
      } compactLeading: {
        Image(systemName: "location.fill").foregroundColor(.green)
      } compactTrailing: {
        Trailing(ctx: ctx)
      } minimal: {
        Image(systemName: "location.fill").foregroundColor(.green)
      }
      .keylineTint(.green)
    }
  }
}

private func title(_ a: PeerXLiveAttributes) -> String {
  a.kind == "share" ? "Sharing location with \(a.name)" : "\(a.name) is sharing their location"
}

private struct Pin: View {
  var body: some View {
    ZStack {
      Circle().fill(Color.green).frame(width: 36, height: 36)
      Image(systemName: "location.fill").foregroundColor(.white).font(.system(size: 16, weight: .bold))
    }
  }
}

private struct Sub: View {
  let ctx: ActivityViewContext<PeerXLiveAttributes>
  var body: some View {
    if ctx.attributes.kind == "view" {
      HStack(spacing: 3) {
        Text("Updated")
        Text(ctx.state.updatedAt, style: .relative)
        Text("ago")
      }
      .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
    } else if let until = ctx.attributes.until, until > Date() {
      HStack(spacing: 3) {
        Text("Ends in")
        Text(timerInterval: Date()...until, countsDown: true).monospacedDigit()
      }
      .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
    } else {
      Text("Until you stop").font(.subheadline).foregroundColor(.secondary)
    }
  }
}

private struct Trailing: View {
  let ctx: ActivityViewContext<PeerXLiveAttributes>
  var body: some View {
    if let until = ctx.attributes.until, until > Date() {
      Text(timerInterval: Date()...until, countsDown: true)
        .monospacedDigit().frame(maxWidth: 52).foregroundColor(.green)
    } else {
      Text("Live").foregroundColor(.green)
    }
  }
}

private struct StopButton: View {
  let ctx: ActivityViewContext<PeerXLiveAttributes>
  var body: some View {
    if ctx.attributes.kind == "share" {
      if #available(iOS 17.0, *) {
        Button(intent: StopSharingIntent(shareId: ctx.attributes.shareId)) {
          Text("Stop").font(.subheadline.weight(.semibold)).padding(.horizontal, 6)
        }
        .tint(.red)
      }
    }
  }
}

private struct LockScreenView: View {
  let ctx: ActivityViewContext<PeerXLiveAttributes>
  var body: some View {
    HStack(spacing: 12) {
      Pin()
      VStack(alignment: .leading, spacing: 2) {
        Text(title(ctx.attributes)).font(.headline).foregroundColor(.white).lineLimit(1)
        Sub(ctx: ctx)
      }
      Spacer(minLength: 4)
      StopButton(ctx: ctx)
    }
    .padding(16)
  }
}
