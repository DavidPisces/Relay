import SwiftUI

/// The Lock Screen card borrows the About poster: the Relay mark melted into a
/// warm, defocused backdrop, the wordmark in sans (DESIGN_LANGUAGE.md §2.1 —
/// proper names never take the serif), the status and count as the headline,
/// and the batch's own progress as the floor of the card.
///
/// Tokens mirror `lib/app/app_theme.dart` (`AppColors`); Live Activities get no
/// Flutter context, so the values are repeated here and must stay in sync.
enum RelayTheme {
  // ARGB values copied from `AppColors`; `test/live_activity_tokens_test.dart`
  // fails when the two drift apart (DESIGN_LANGUAGE.md §7.6.7).
  static let canvas = Color(argb: 0xFF151311)
  static let raised = Color(argb: 0xFF1F1C19)
  static let raised2 = Color(argb: 0xFF2A2622)
  static let paper = Color(argb: 0xFFF3EEE8)
  static let ink2 = Color(argb: 0xBDF3EEE8)
  static let ink3 = Color(argb: 0x8FF3EEE8)
  static let ink4 = Color(argb: 0x57F3EEE8)
  static let line = Color(argb: 0x14F3EEE8)
  static let line2 = Color(argb: 0x24F3EEE8)

  /// Status hues appear only on dots, bars and short words.
  static let live = Color(argb: 0xFF7FD1A0)
  static let warn = Color(argb: 0xFFF2B95C)
  static let danger = Color(argb: 0xFFFF7B6E)

  /// The warm corner of the poster's radial gradient (`Color(0xFF403329)`).
  static let warm = Color(argb: 0xFF403329)

  /// The About poster tints its defocused icon with `0xD9BBA4`.
  static let glow = Color(argb: 0xFFD9BBA4)
}

/// One type scale for the card: sans everywhere, tabular figures for counts.
enum RelayType {
  static let wordmark = Font.system(size: 12.5, weight: .semibold)
  static let status = Font.system(size: 16, weight: .semibold)
  static let count = Font.system(size: 11.5, weight: .medium)
  /// The count beside the status word: the card's primary number.
  static let countStrong = Font.system(size: 15, weight: .semibold)
  static let meta = Font.system(size: 11, weight: .regular)
  static let metaStrong = Font.system(size: 11.5, weight: .semibold)
  static let islandStatus = Font.system(size: 14, weight: .semibold)
}

// MARK: - Backdrop

/// The poster background: canvas, a warm radial bloom top-right, and the Relay
/// mark thrown out of focus over it so the icon fuses into the card instead of
/// sitting on top as a badge.
struct RelayPosterBackdrop: View {
  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let height = geometry.size.height
      // The About poster's proportions, shrunk to a card: the defocused icon
      // is pre-blurred (`RelayDefocus`), so the widget never pays for a
      // Gaussian filter on every progress update.
      let glow = height * 2.05

      ZStack {
        RelayTheme.canvas

        RadialGradient(
          colors: [RelayTheme.warm, RelayTheme.canvas],
          center: UnitPoint(x: 0.98, y: -0.18),
          startRadius: 0,
          endRadius: max(width, height) * 0.95
        )

        Image("RelayDefocus")
          .resizable()
          .renderingMode(.template)
          .foregroundStyle(RelayTheme.glow)
          .frame(width: glow, height: glow)
          .mask(
            RadialGradient(
              colors: [.black, .black.opacity(0.55), .clear],
              center: UnitPoint(x: 0.72, y: 0.30),
              startRadius: 0,
              endRadius: glow * 0.46
            )
          )
          .opacity(0.34)
          .blendMode(.screen)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
          .offset(x: glow * 0.23, y: -glow * 0.27)

        // The poster's vertical fade: canvas at the very top, the icon in a
        // band, then dark enough for the footer to stay readable.
        LinearGradient(
          stops: [
            .init(color: RelayTheme.canvas, location: 0),
            .init(color: RelayTheme.canvas.opacity(0), location: 0.14),
            .init(color: RelayTheme.canvas.opacity(0.08), location: 0.42),
            .init(color: RelayTheme.canvas.opacity(0.46), location: 0.72),
            .init(color: RelayTheme.canvas, location: 0.96),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      }
    }
    .clipped()
  }
}

// MARK: - Mark

/// The sharp mark, on a canvas plate: the About poster's icon tile at the size
/// a Live Activity can afford.
struct RelayMarkTile: View {
  var size: CGFloat = 18
  var corner: CGFloat = 5

  var body: some View {
    RoundedRectangle(cornerRadius: corner, style: .continuous)
      // One step brighter than the card instead of an outline (§4).
      .fill(RelayTheme.raised2)
      .frame(width: size, height: size)
      .overlay(
        Image("RelayMark")
          .resizable()
          .renderingMode(.template)
          .foregroundStyle(RelayTheme.paper)
          .aspectRatio(contentMode: .fit)
          .padding(size * 0.16)
      )
      .accessibilityHidden(true)
  }
}

// MARK: - Progress

struct RelayProgressBar: View {
  var fraction: Double
  var tint: Color
  var height: CGFloat = 3

  private var clamped: Double {
    fraction.isFinite ? min(max(fraction, 0), 1) : 0
  }

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule().fill(RelayTheme.line2)
        Capsule()
          .fill(tint)
          .frame(width: geometry.size.width * clamped)
      }
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }
}

// MARK: - Formatting

enum RelayFormat {
  /// Same thresholds as `formatSpeed` in `lib/core/format.dart`.
  static func speed(_ bytesPerSecond: Double) -> String {
    guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return "0 B/s" }
    if bytesPerSecond < 1024 {
      return "\(Int(bytesPerSecond.rounded())) B/s"
    }
    let kilobytes = bytesPerSecond / 1024
    if kilobytes < 1024 {
      return String(format: "%.1f KB/s", kilobytes)
    }
    return String(format: "%.1f MB/s", kilobytes / 1024)
  }
}

extension Color {
  /// `0xAARRGGBB`, the same notation as Flutter's `Color(...)`.
  init(argb: UInt32) {
    self.init(
      .sRGB,
      red: Double((argb >> 16) & 0xFF) / 255,
      green: Double((argb >> 8) & 0xFF) / 255,
      blue: Double(argb & 0xFF) / 255,
      opacity: Double((argb >> 24) & 0xFF) / 255
    )
  }
}

// MARK: - Shared pieces

/// The §7.6.1 outcome of a finished batch.
enum RelayOutcome {
  case success
  case failed
  case stopped
}

/// Everything the card derives from one state, in the §7.6.1 table. `stale`
/// comes from `ActivityViewContext.isStale` (iOS 16.2+): the system never
/// dims a card on its own, so a card whose app went silent says so here.
struct RelayPresentation {
  let state: PhotoSyncActivityAttributes.ContentState
  let stale: Bool

  var progress: Double { Double(min(max(state.percent, 0), 100)) / 100 }

  var outcome: RelayOutcome? {
    guard state.phase == .finished else { return nil }
    if state.failed > 0 { return .failed }
    if state.canceled > 0 || state.completed < state.total { return .stopped }
    return .success
  }

  private var outcomeTint: Color? {
    switch outcome {
    case .success: return RelayTheme.live
    case .failed: return RelayTheme.danger
    case .stopped: return RelayTheme.ink3
    case nil: return nil
    }
  }

  var dotTint: Color {
    if stale { return RelayTheme.ink4 }
    if let outcomeTint { return outcomeTint }
    return state.phase == .waiting ? RelayTheme.warn : RelayTheme.paper
  }

  var barTint: Color {
    if stale { return RelayTheme.ink4 }
    return outcomeTint ?? RelayTheme.paper
  }

  /// The status word; the manager already writes the §7.6.1 word, this only
  /// guards older payloads that still carry a long sentence.
  var statusWord: String {
    if !state.status.isEmpty, state.status.count <= 4 { return state.status }
    switch state.phase {
    case .preparing: return "准备中"
    case .syncing: return "同步中"
    case .waiting: return "等待相机"
    case .saving: return "保存中"
    case .finished:
      switch outcome {
      case .failed: return "未完成"
      case .stopped: return "已停止"
      default: return "已完成"
      }
    }
  }

  /// The line under the headline: the photo in flight while running, what to
  /// do next once the batch is over. `nil` collapses the line (§7.5).
  var detailLine: String? {
    switch state.phase {
    case .finished:
      switch outcome {
      case .failed: return "打开 Relay 重试未完成的照片"
      case .stopped: return "打开 Relay 继续同步"
      default: return "已保存到「照片」"
      }
    default:
      return state.photoName.isEmpty ? nil : state.photoName
    }
  }

  /// "12 / 48"
  var countLabel: String { "\(state.completed) / \(state.total)" }

  /// "总进度 62%"
  var progressLabel: String { "总进度 \(state.percent)%" }

  var isFinished: Bool { state.phase == .finished }

  /// The footer's left label. Once the batch is over the headline already says
  /// how many photos landed, so "总进度 100%" only restates it; the line
  /// collapses instead (§7.5).
  var footerProgressLabel: String? { isFinished ? nil : progressLabel }

  /// The footer's right label. A clean finish already reads "已完成 · 12 / 12"
  /// with "已保存到「照片」" under it, so "全部完成" is the same sentence twice.
  /// Failures and stops keep their count — that is the only place it appears.
  var footerResultLabel: String? {
    if isFinished, outcome == .success { return nil }
    return footerTrailing
  }

  /// Right side of the footer, per §7.6.1.
  var footerTrailing: String {
    if stale { return "已暂停更新" }
    switch state.phase {
    case .preparing, .waiting: return "—"
    case .syncing:
      return state.bytesPerSecond > 0 ? RelayFormat.speed(state.bytesPerSecond) : "—"
    case .saving: return "写入相册"
    case .finished:
      switch outcome {
      case .failed: return "\(state.failed) 张失败"
      case .stopped: return "\(max(state.total - state.completed, 0)) 张未同步"
      default: return "全部完成"
      }
    }
  }

  var footerTrailingTint: Color {
    if stale { return RelayTheme.ink3 }
    switch outcome {
    case .failed: return RelayTheme.danger
    case .stopped: return RelayTheme.ink3
    default: return RelayTheme.ink2
    }
  }

  /// Percent on the island; finished states take the outcome colour.
  var percentTint: Color {
    if stale { return RelayTheme.ink4 }
    return outcomeTint ?? RelayTheme.paper
  }

  var accessibilitySummary: String {
    [
      statusWord,
      "\(state.completed) 张已完成，共 \(state.total) 张",
      progressLabel,
      state.phase == .syncing && state.bytesPerSecond > 0
        ? RelayFormat.speed(state.bytesPerSecond) : nil,
      outcome == .failed ? "\(state.failed) 张失败" : nil,
      outcome == .stopped ? "\(max(state.total - state.completed, 0)) 张未同步" : nil,
      stale ? "已暂停更新" : nil,
    ]
    .compactMap { $0 }
    .joined(separator: "，")
  }
}

/// The finished-state glyph used where the island has no room for words:
/// `✓` / `!N` / `‖` (§7.6.4).
struct RelayOutcomeGlyph: View {
  let presentation: RelayPresentation
  var size: CGFloat = 12

  var body: some View {
    let tint = presentation.percentTint
    switch presentation.outcome {
    case .failed:
      HStack(spacing: 1) {
        Image(systemName: "exclamationmark")
          .font(.system(size: size * 0.9, weight: .bold))
        Text("\(presentation.state.failed)")
          .font(.system(size: size, weight: .semibold))
          .monospacedDigit()
      }
      .foregroundStyle(tint)
    case .stopped:
      Image(systemName: "pause")
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(tint)
    default:
      Image(systemName: "checkmark")
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(tint)
    }
  }
}
