import AppKit
import SwiftUI

/// Soft, light file-manager look. Every colour has a dark-mode twin.
enum Theme {
    static let canvas = dynamic(light: 0xECEEF2, dark: 0x1B1D21)
    static let panel = dynamic(light: 0xFFFFFF, dark: 0x24272C)
    static let ink = dynamic(light: 0x1D2129, dark: 0xF1F2F4)
    static let muted = dynamic(light: 0x8B909A, dark: 0x9095A0)
    static let faint = dynamic(light: 0xB4B8C0, dark: 0x60646C)
    static let hairline = dynamic(light: 0xEEF0F4, dark: 0x30333A)
    static let rowHover = dynamic(light: 0xF6F7F9, dark: 0x2B2E34)
    static let chip = dynamic(light: 0xF2F3F6, dark: 0x30333A)
    static let pill = dynamic(light: 0xFFFFFF, dark: 0x2E3137)
    static let accent = Color(hex: 0x3E7BF0)
    static let folderTop = Color(hex: 0x8EC0FF)
    static let folderBottom = Color(hex: 0x4F8FF5)
    static let good = Color(hex: 0x2FA866)
    static let warn = Color(hex: 0xE08A1E)
    static let bad = Color(hex: 0xE5484D)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }

    /// A stable, soft gradient per manufacturer, used for its initial badge.
    static func badge(for name: String) -> LinearGradient {
        var hash: UInt32 = 2166136261
        for b in name.utf8 { hash = (hash ^ UInt32(b)) &* 16777619 }
        let hue = Double(hash % 360) / 360
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 1.0),
                                       Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.88)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

/// Glossy folder drawn from shapes, so it scales cleanly at any size.
struct FolderGlyph: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: size * 0.09)
                .fill(Theme.folderBottom.opacity(0.85))
                .frame(width: size * 0.42, height: size * 0.2)
                .offset(y: -size * 0.07)
            RoundedRectangle(cornerRadius: size * 0.1)
                .fill(Theme.folderBottom.opacity(0.75))
                .frame(width: size, height: size * 0.72)
            RoundedRectangle(cornerRadius: size * 0.04)
                .fill(.white.opacity(0.92))
                .frame(width: size * 0.8, height: size * 0.5)
                .offset(x: size * 0.1, y: size * 0.04)
            RoundedRectangle(cornerRadius: size * 0.1)
                .fill(LinearGradient(colors: [Theme.folderTop, Theme.folderBottom], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.1)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                )
                .frame(width: size, height: size * 0.6)
                .offset(y: size * 0.14)
                .shadow(color: Theme.folderBottom.opacity(0.35), radius: size * 0.08, y: size * 0.05)
        }
        .frame(width: size, height: size * 0.76, alignment: .topLeading)
        .padding(.top, size * 0.07)
        .accessibilityHidden(true)
    }
}

/// Circle with the manufacturer's initial, like an avatar.
struct MakerBadge: View {
    let name: String
    var size: CGFloat = 22

    var body: some View {
        Circle()
            .fill(Theme.badge(for: name))
            .frame(width: size, height: size)
            .overlay(Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white))
            .accessibilityHidden(true)
    }
}

/// Square checkbox matching the reference: filled dark when on.
struct CheckBox: View {
    enum State { case off, on, mixed }
    let state: State
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 5)
                .fill(state == .off ? Color.clear : Theme.ink)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(state == .off ? Theme.faint : .clear, lineWidth: 1.2))
                .overlay {
                    if state != .off {
                        Image(systemName: state == .on ? "checkmark" : "minus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.panel)
                    }
                }
                .frame(width: 17, height: 17)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state == .on ? "Selected" : "Not selected")
    }
}

/// Quiet button used in the panel's top bars.
struct SoftButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(prominent ? Color.white : Theme.ink)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(prominent ? Theme.accent : Theme.chip)
                    .opacity(configuration.isPressed ? 0.75 : 1)
            )
    }
}
