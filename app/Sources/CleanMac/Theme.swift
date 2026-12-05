import SwiftUI
import AppKit

/// Identidade visual do app: uma chapa de gravura. Base fria e quieta e um único verdigris para o que é
/// seguro e para a ação principal. A tipografia é a do sistema, com SF Rounded nos números.
/// Todas as cores acompanham o modo claro/escuro do sistema.
enum Theme {
    static func color(dark: UInt32, light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    static let ground = color(dark: 0x12171A, light: 0xF4F6F3)
    static let surface = color(dark: 0x1A2024, light: 0xFFFFFF)
    static let rule = color(dark: 0x2A3339, light: 0xDADFDA)
    static let ink = color(dark: 0xE8ECE8, light: 0x14191C)
    static let muted = color(dark: 0x93A0A6, light: 0x5B676D)
    /// Verdigris: a ação principal e tudo o que é seguro.
    static let accent = color(dark: 0x5BBFA3, light: 0x1F7A63)
    /// Texto sobre o verdigris.
    static let onAccent = color(dark: 0x0C1411, light: 0xFFFFFF)
    static let amber = color(dark: 0xE0B050, light: 0x9A6A10)
    static let red = color(dark: 0xE5736A, light: 0xB3392F)

    /// Escala de espaço (grade de 4 pt).
    enum Space {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32
    }

    enum Radius {
        static let control: CGFloat = 6
        static let container: CGFloat = 10
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Font {
    /// Números: SF Rounded com algarismos de largura fixa, mais firme quanto maior.
    static func plate(_ size: CGFloat, weight: Font.Weight? = nil) -> Font {
        .system(size: size, weight: weight ?? (size >= 28 ? .semibold : .medium), design: .rounded).monospacedDigit()
    }

    /// Títulos de tela: a fonte do sistema.
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
}

/// Filete: separa linhas de uma lista, no lugar de cartões.
struct Rule: View {
    var body: some View { Rectangle().fill(Theme.rule).frame(height: 1) }
}

// MARK: - Botões

/// Ação principal da tela: verdigris cheio.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 18).padding(.vertical, 7)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.78 : 1),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .opacity(enabled ? 1 : 0.4)
    }
}

/// Ação secundária: só o contorno.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(configuration.isPressed ? Theme.rule : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.rule, lineWidth: 1))
            .opacity(enabled ? 1 : 0.4)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var primary: PrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { .init() } }

// MARK: - A chapa do disco

/// O espaço em disco como uma chapa gravada: o usado é hachurado, o livre fica em branco.
/// A hachura se desenha uma única vez, quando a tela aparece.
struct DiskPlate: View {
    let free: Int64
    let total: Int64
    var height: CGFloat = 44
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var used: Double { total > 0 ? min(max(Double(total - free) / Double(total), 0), 1) : 0 }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surface)
                Hatching()
                    .stroke(Theme.ink.opacity(0.55), lineWidth: 1)
                    .mask(alignment: .leading) { Rectangle().frame(width: width * shown) }
                Rectangle().fill(Theme.ink.opacity(0.8)).frame(width: 1.5)
                    .offset(x: width * shown - 1)
                    .opacity(shown > 0.005 ? 1 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.rule, lineWidth: 1))
        }
        .frame(height: height)
        .onAppear { reveal() }
        .onChange(of: used) { reveal() }
        .accessibilityElement()
        .accessibilityLabel("Disco")
        .accessibilityValue("\(Int(used * 100)) por cento ocupado")
    }

    private func reveal() {
        if reduceMotion { shown = used } else { withAnimation(.easeOut(duration: 0.9)) { shown = used } }
    }
}

/// Traços diagonais a cada 5 pt.
struct Hatching: Shape {
    var spacing: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += spacing
        }
        return p
    }
}

/// Selo de risco: texto na cor do risco, sem fundo preenchido.
struct RiskTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 1))
    }
}
