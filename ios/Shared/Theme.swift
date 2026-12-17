import SwiftUI
import UIKit

/// docs/design.md の色。iOS の標準の色に合わせ、ライト・ダークは端末の設定に従う。
/// 強調は藍色（indigo）1色だけ: いま読んでいる語・いまの段階・進み具合。
enum Theme {
    static let night = Color(UIColor.systemBackground)        // 地
    static let dial = Color(UIColor.systemIndigo)             // 強調: いま読んでいる語・いまの段階・進み具合
    static let lamp = Color(UIColor.label)                    // 文字・読み終えた語
    static let haze = Color(UIColor.secondaryLabel)           // まだの語・補足
    static let alarm = Color(UIColor.systemRed)               // 削除・エラー
    static let rule = Color(UIColor.tertiarySystemFill)       // 線・まだの進み具合
    static let onDial = Color.white
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// 書体: iOS 標準の SF（日本語はヒラギノ）。横に広い字幅は使わない
extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight)
    }
}

/// 進み具合の細い線（聞いたところまで強調色）
struct ProgressRule: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.rule)
                Rectangle().fill(Theme.dial).frame(width: g.size.width * max(0, min(1, value)))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// 再生ボタンのまわりの輪が、そのエピソードの進み具合（メーターの針の代わり）
struct GaugeButton: View {
    var progress: Double
    var playing = false
    var size: CGFloat = 46
    var label = "Play"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().stroke(Theme.rule, lineWidth: 3)
                Circle().trim(from: 0, to: min(1, progress))
                    .stroke(Theme.dial, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(progress > 0 ? 1 : 0)
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundStyle(Theme.dial)
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: playing ? 0 : size * 0.03)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(playing ? "Pause" : label)
    }
}
