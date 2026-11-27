import CCCore
import SwiftUI

/// Colors of the approved screen B (picked from the reference image; repair/fee added in the same style).
enum Theme {
    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    static let bgTop = hex(0x1b1d21)
    static let bgBottom = hex(0x16181b)
    static let ink = hex(0xfefefe)
    static let inkSub = hex(0xe9e8ea)
    static let inkSubSub = hex(0xc8cdd2)
    static let rule = hex(0x4b4a4b)
    static let rowRule = hex(0x49494a)
    static let towerGap = hex(0x050607)
    static let askLine = hex(0xfcea3c)
    static let askBg = hex(0x1f1f1c)

    struct Tint {
        var swatch: Color
        var ink: Color
        var head: Color
        var pillBg: Color
        var pillInk: Color
    }

    static func tint(_ l: LineLabel) -> Tint {
        switch l {
        case .onSchedule: Tint(swatch: hex(0x4bc95a), ink: hex(0x8ef795), head: hex(0x89f691), pillBg: hex(0x254b30), pillInk: hex(0xb0f8a4))
        case .addOn: Tint(swatch: hex(0xb2b0b3), ink: hex(0xe3e2e3), head: hex(0xe0dee0), pillBg: hex(0x464748), pillInk: hex(0xfafafa))
        case .repairOrFee: Tint(swatch: hex(0x6aa8f5), ink: hex(0xa9cdfb), head: hex(0xa3c9fb), pillBg: hex(0x203a5a), pillInk: hex(0xc4ddfc))
        case .unknown: Tint(swatch: hex(0xfddf47), ink: hex(0xfdf26f), head: hex(0xfcf055), pillBg: hex(0x575023), pillInk: hex(0xfaf165))
        }
    }

    static var background: some View {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

struct Rule: View {
    var color: Color = Theme.rule
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}

struct Pill: View {
    let label: LineLabel
    var text: String? = nil
    var body: some View {
        let t = Theme.tint(label)
        Text(text ?? GroupText.pill(label))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(t.pillInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(t.pillBg))
            .lineLimit(1)
            .fixedSize()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.askLine
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 11).fill(Theme.askBg))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(tint, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
