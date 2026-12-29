import Combine
import SwiftUI
import UIKit

// MARK: - Toast

final class ToastCenter: ObservableObject {
    @Published private(set) var message: String?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String) {
        dismissTask?.cancel()
        withAnimation(.snappy) { message = text }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { self?.message = nil }
        }
    }
}

struct ToastOverlay: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var toast: ToastCenter

    var body: some View {
        if let message = toast.message {
            Text(message)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(theme.card, in: Capsule())
                .overlay(Capsule().stroke(theme.border))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .padding(.horizontal, 20)
                .padding(.bottom, 70)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap(_ enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success(_ enabled: Bool) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Formatting

func clockText(_ seconds: Int) -> String {
    let total = max(0, seconds)
    let hours = total / 3600
    let tail = String(format: "%02d:%02d", (total % 3600) / 60, total % 60)
    return hours > 0 ? "\(hours):\(tail)" : tail
}

// MARK: - Shared styles

private struct CardStyle: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(theme.card, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.border))
    }
}

private struct FieldStyle: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager

    func body(content: Content) -> some View {
        content
            .font(.system(size: 15))
            .foregroundStyle(theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(theme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(theme.border))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardStyle(padding: padding)) }
    func fieldStyle() -> some View { modifier(FieldStyle()) }
}

struct PrimaryButtonStyle: ButtonStyle {
    @EnvironmentObject private var theme: ThemeManager
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(theme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// Small filled button used in headers, cards and toolbars.
struct PillButtonStyle: ButtonStyle {
    let foreground: Color
    let background: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(foreground)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(background, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct SectionLabel: View {
    @EnvironmentObject private var theme: ThemeManager
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .kerning(0.6)
            .foregroundStyle(theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

struct ScreenHeader<Trailing: View>: View {
    @EnvironmentObject private var theme: ThemeManager
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondary)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct FilterChips: View {
    @EnvironmentObject private var theme: ThemeManager
    let options: [String]
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    let selected = option == selection
                    Button(option) { selection = option }
                        .buttonStyle(PillButtonStyle(
                            foreground: selected ? theme.onAccent : theme.secondary,
                            background: selected ? theme.accent : theme.elevated
                        ))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Numeric field that commits on every keystroke, so buttons never read stale values.
struct NumberField: View {
    @Binding var value: Double
    let format: (Double) -> String
    @State private var text = ""

    private var parsed: Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        TextField("0", text: $text)
            .multilineTextAlignment(.center)
            .onAppear { text = format(value) }
            .onChange(of: text) {
                if abs(parsed - value) > 0.06 || text == format(parsed) { value = max(0, parsed) }
            }
            .onChange(of: value) {
                if abs(parsed - value) > 0.06 { text = format(value) }
            }
    }
}
