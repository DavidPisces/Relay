import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen / Dynamic Island presentation for the camera photo sync.
///
/// The composition follows the About poster: a warm, defocused backdrop with
/// the Relay mark melted into it, the wordmark set in sans, the status and
/// count as the headline, the photo in flight named by its file name, and the
/// batch's own progress at the floor. Every colour and word comes from
/// `RelayPresentation`, which implements the DESIGN_LANGUAGE.md §7.6.1 table.
struct PhotoSyncLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PhotoSyncActivityAttributes.self) { context in
      LockScreenSyncCard(presentation: Self.presentation(context))
        .activityBackgroundTint(RelayTheme.canvas)
        .activitySystemActionForegroundColor(RelayTheme.paper)
    } dynamicIsland: { context in
      let presentation = Self.presentation(context)
      let state = presentation.state
      let island = DynamicIsland {
        // Nothing lives beside the TrueDepth camera: the system masks those two
        // slots on its own terms, and a percentage or a status word there comes
        // back blurred or half cut off. Every value — status, photo name, count,
        // percentage and speed — is stacked below the camera (§7.6.4).
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            IslandHeadline(presentation: presentation)
            if let detail = presentation.detailLine {
              Text(detail)
                .font(RelayType.meta)
                .foregroundStyle(RelayTheme.ink2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            RelayProgressBar(
              fraction: presentation.progress,
              tint: presentation.barTint,
              height: 3
            )
            // Same floor as the Lock Screen: "总进度 62%" on the left, the live
            // speed or the batch result on the right.
            SyncFooter(presentation: presentation)
          }
          .padding(.horizontal, 4)
          .padding(.top, 2)
        }
      } compactLeading: {
        RelayMarkTile(size: 15, corner: 4)
      } compactTrailing: {
        if presentation.outcome != nil {
          RelayOutcomeGlyph(presentation: presentation, size: 12)
        } else {
          Text("\(state.percent)%")
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(presentation.percentTint)
            .lineLimit(1)
        }
      } minimal: {
        if presentation.outcome != nil {
          RelayOutcomeGlyph(presentation: presentation, size: 11)
        } else {
          RelayMarkTile(size: 13, corner: 4)
        }
      }
      .keylineTint(RelayTheme.paper.opacity(0.22))
      // Pull the expanded content away from the island's rounded corners.
      if #available(iOS 17.0, *) {
        return island.contentMargins(.horizontal, 14, for: .expanded)
      }
      return island
    }
  }

  /// `isStale` only exists from iOS 16.2; earlier systems never mark a card
  /// stale, which is also what they did before this check existed.
  private static func presentation(
    _ context: ActivityViewContext<PhotoSyncActivityAttributes>
  ) -> RelayPresentation {
    var stale = false
    if #available(iOS 16.2, *) {
      stale = context.isStale
    }
    return RelayPresentation(state: context.state, stale: stale)
  }
}

/// Below the camera: dot + status word on the left, count on the right.
private struct IslandHeadline: View {
  let presentation: RelayPresentation

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(presentation.dotTint)
        .frame(width: 6, height: 6)
      Text(presentation.statusWord)
        .font(RelayType.islandStatus)
        .foregroundStyle(RelayTheme.paper)
        .lineLimit(1)
      Spacer(minLength: 6)
      Text(presentation.countLabel)
        .font(RelayType.metaStrong)
        .monospacedDigit()
        .foregroundStyle(RelayTheme.ink2)
        .lineLimit(1)
    }
  }
}

/// "总进度 62%" on the left, the §7.6.1 trailing word on the right. On a
/// finished batch the left label and, on success, the right one collapse: the
/// headline and the line above already carry that information (§7.5).
private struct SyncFooter: View {
  let presentation: RelayPresentation

  var body: some View {
    let left = presentation.footerProgressLabel
    let right = presentation.footerResultLabel
    if left != nil || right != nil {
      HStack(spacing: 8) {
        if let left {
          Text(left)
            .font(RelayType.meta)
            .monospacedDigit()
            .foregroundStyle(RelayTheme.ink2)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        if let right {
          Text(right)
            .font(RelayType.metaStrong)
            .monospacedDigit()
            .foregroundStyle(presentation.footerTrailingTint)
            .lineLimit(1)
        }
      }
    }
  }
}

/// The expanded Lock Screen card.
private struct LockScreenSyncCard: View {
  let presentation: RelayPresentation

  var body: some View {
    ZStack {
      RelayPosterBackdrop()

      VStack(alignment: .leading, spacing: 0) {
        header
          .padding(.bottom, 12)

        headline
          .padding(.bottom, presentation.detailLine == nil ? 12 : 4)

        // Optional line: collapses instead of holding placeholder copy (§7.5).
        if let detail = presentation.detailLine {
          Text(detail)
            .font(RelayType.meta)
            .foregroundStyle(RelayTheme.ink2)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.leading, 13)
            .padding(.bottom, 12)
        }

        RelayProgressBar(fraction: presentation.progress, tint: presentation.barTint)
          .padding(.bottom, 8)

        SyncFooter(presentation: presentation)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(presentation.accessibilitySummary)
  }

  private var header: some View {
    HStack(spacing: 7) {
      RelayMarkTile()
      // A proper name never takes the serif (DESIGN_LANGUAGE.md §2.1).
      Text("Relay")
        .font(RelayType.wordmark)
        .tracking(0.6)
        .foregroundStyle(RelayTheme.paper)
      Spacer(minLength: 0)
    }
  }

  /// "● 同步中 · 12 / 48": the status word and the count, the card's headline.
  private var headline: some View {
    HStack(spacing: 7) {
      Circle()
        .fill(presentation.dotTint)
        .frame(width: 6, height: 6)
      (Text(presentation.statusWord)
        .font(RelayType.status)
        .foregroundColor(RelayTheme.paper)
        + Text("  ·  ")
        .font(RelayType.count)
        .foregroundColor(RelayTheme.ink2)
        + Text(presentation.countLabel)
        .font(RelayType.countStrong)
        .foregroundColor(RelayTheme.ink2))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }
  }
}
