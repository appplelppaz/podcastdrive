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

/// 琥珀色の丸いボタン（主な操作）
struct DialButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .padding(.horizontal, 22)
            .frame(minHeight: 46)
            .background(Theme.dial, in: Capsule())
            .foregroundStyle(Theme.onDial)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .foregroundStyle(Theme.lamp)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
