import Combine
import SwiftUI

extension Color {
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static let danger = Color(hex: "#FF453A")
    static let warning = Color(hex: "#FF9F0A")
}

enum WeightUnit: String, CaseIterable, Identifiable {
    case kg, lbs

    var id: String { rawValue }
    private var perKilogram: Double { self == .kg ? 1 : 2.20462262 }

    func fromKg(_ kg: Double) -> Double { kg * perKilogram }
    func toKg(_ value: Double) -> Double { value / perKilogram }

    /// Formats a value already expressed in this unit, dropping trailing zeros.
    func format(_ value: Double) -> String {
        let scale: Double = self == .kg ? 100 : 10
        let rounded = (value * scale).rounded() / scale
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    func label(_ kg: Double) -> String { "\(format(fromKg(kg))) \(rawValue)" }
    func volumeLabel(_ kg: Double) -> String { "\(Int(fromKg(kg).rounded()).formatted()) \(rawValue)" }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case obsidian, daylight, linen, mint, lavender, sky

    var id: String { rawValue }

    var name: String {
        switch self {
        case .obsidian: "Obsidian Neon"
        case .daylight: "Clean Daylight"
        case .linen: "Warm Linen"
        case .mint: "Mint Studio"
        case .lavender: "Lavender Mist"
        case .sky: "Sky Breeze"
        }
    }

    var isDark: Bool { self == .obsidian }

    var palette: ThemePalette {
        switch self {
        case .obsidian:
            ThemePalette("#000000", "#1C1C1E", "#2C2C2E", "#FFFFFF", "#8E8E93", "#30D158", "#0A84FF", onAccent: .black)
        case .daylight:
            ThemePalette("#F2F4F7", "#FFFFFF", "#E5E7EB", "#0F172A", "#64748B", "#007AFF", "#34C759")
        case .linen:
            ThemePalette("#FAF7F2", "#FFFFFF", "#F3EFE8", "#292524", "#78716C", "#C2410C", "#D97706", radius: 18)
        case .mint:
            ThemePalette("#F2F9F6", "#FFFFFF", "#E6F4EE", "#0F2E24", "#4D6B60", "#059669", "#0D9488")
        case .lavender:
            ThemePalette("#F7F5FC", "#FFFFFF", "#EDE9FE", "#1E1B4B", "#6366F1", "#6D28D9", "#4F46E5", radius: 20)
        case .sky:
            ThemePalette("#F0F7FF", "#FFFFFF", "#E0F2FE", "#0F172A", "#475569", "#0284C7", "#0EA5E9")
        }
    }
}

struct ThemePalette {
    let bg, card, elevated, text, secondary, accent, accent2, onAccent: Color
    let radius: CGFloat

    init(_ bg: String, _ card: String, _ elevated: String, _ text: String, _ secondary: String,
         _ accent: String, _ accent2: String, onAccent: Color = .white, radius: CGFloat = 16) {
        self.bg = Color(hex: bg)
        self.card = Color(hex: card)
        self.elevated = Color(hex: elevated)
        self.text = Color(hex: text)
        self.secondary = Color(hex: secondary)
        self.accent = Color(hex: accent)
        self.accent2 = Color(hex: accent2)
        self.onAccent = onAccent
        self.radius = radius
    }
}

/// The selected theme plus the user's training preferences.
final class ThemeManager: ObservableObject {
    @AppStorage("theme") var current: AppTheme = .daylight
    @AppStorage("weightUnit") var unit: WeightUnit = .kg
    @AppStorage("restSeconds") var restSeconds = 90
    @AppStorage("haptics") var haptics = true
    @AppStorage("healthKit") var healthKit = false

    static let restOptions = [60, 90, 120, 180]

    private var palette: ThemePalette { current.palette }

    var bg: Color { palette.bg }
    var card: Color { palette.card }
    var elevated: Color { palette.elevated }
    var text: Color { palette.text }
    var secondary: Color { palette.secondary }
    var accent: Color { palette.accent }
    var accent2: Color { palette.accent2 }
    var onAccent: Color { palette.onAccent }
    var radius: CGFloat { palette.radius }
    var border: Color { palette.text.opacity(current.isDark ? 0.12 : 0.10) }
    var colorScheme: ColorScheme { current.isDark ? .dark : .light }
    var brandGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
