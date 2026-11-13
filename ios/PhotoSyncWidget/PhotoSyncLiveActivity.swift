import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen / Dynamic Island presentation for the camera photo sync.
struct PhotoSyncLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PhotoSyncActivityAttributes.self) { context in
      LockScreenSyncView(state: context.state)
        .activityBackgroundTint(Color(red: 0.98, green: 0.985, blue: 1.0))
        .activitySystemActionForegroundColor(.black)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: "camera.fill")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(context.state.percent)%")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.accentColor)
            .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.status)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 6) {
            ProgressView(value: Double(context.state.percent), total: 100)
              .progressViewStyle(.linear)
              .tint(Color.accentColor)
            HStack {
              Text("\(context.state.completed)/\(context.state.total) 张")
              Spacer()
              if context.state.failed > 0 {
                Text("失败 \(context.state.failed) 张")
              } else {
                Text("Relay")
              }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
          }
          .padding(.horizontal, 4)
          .padding(.bottom, 4)
        }
      } compactLeading: {
        Image(systemName: "camera.fill")
          .foregroundStyle(Color.accentColor)
      } compactTrailing: {
        Text("\(context.state.percent)%")
          .font(.system(size: 12, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(Color.accentColor)
      } minimal: {
        Image(systemName: "arrow.down.circle.fill")
          .foregroundStyle(Color.accentColor)
      }
      .keylineTint(Color.accentColor)
    }
  }
}

private struct LockScreenSyncView: View {
  let state: PhotoSyncActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 7) {
        Image(systemName: "camera.fill")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(Color.accentColor)
        Text("Relay")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(.secondary)
        Spacer()
        Text("\(state.percent)%")
          .font(.system(size: 14, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(Color.accentColor)
      }

      Text(state.status)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.primary)

      ProgressView(value: Double(state.percent), total: 100)
        .progressViewStyle(.linear)
        .tint(Color.accentColor)

      HStack(spacing: 10) {
        Text("\(state.completed)/\(state.total) 张")
        if state.failed > 0 {
          Text("失败 \(state.failed) 张")
        } else {
          Text("正在保存到照片")
        }
        Spacer()
      }
      .font(.system(size: 12))
      .foregroundStyle(.secondary)
    }
    .padding(16)
  }
}
