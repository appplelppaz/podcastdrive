import SwiftUI
import UIKit

/// docs/design.md の色。夜の車のメーターの琥珀色の照明: 深い藍色の地に、いま読んでいる語だけが琥珀色に灯る。
enum Theme {
    static let night = dynamic(dark: 0x0D1830, light: 0xEEF2F7)   // 地
    static let dial = dynamic(dark: 0xF5A524, light: 0x9A5800)    // 琥珀: いま読んでいる語・主な操作・進み具合
    static let lamp = dynamic(dark: 0xF4ECDF, light: 0x13213B)    // 文字・読み終えた語
    static let haze = dynamic(dark: 0x8291AB, light: 0x56637A)    // まだの語・補足
    static let alarm = dynamic(dark: 0xFF8A70, light: 0xB3361F)   // 削除・エラー
    static let rule = dynamic(dark: 0x22324F, light: 0xD5DCE7)
    static let onDial = dynamic(dark: 0x0D1830, light: 0xFFFFFF)

    private static func dynamic(dark: UInt32, light: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .light ? UIColor(hex: light) : UIColor(hex: dark) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// 書体: 題名・数字は横に広い SF（メーターの文字盤）、読む文は標準の幅（読みやすさ）
extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.expanded)
    }
}

/// 進み具合の細い線（聞いたところまで琥珀色）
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
