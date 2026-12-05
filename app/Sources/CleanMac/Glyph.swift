import SwiftUI
import AppKit

/// Ícones internos em gravura (gerados por app/icon/make-glyphs.sh). Cada um existe em vários
/// tamanhos em pixels; escolhe-se o menor que ainda cobre o tamanho pedido na escala da tela.
enum Glyph {
    static let pixelSizes = [64, 128, 256]
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]

    /// No app empacotado: Contents/Resources/Glyphs. Em desenvolvimento: app/icon/glyphs ao lado dos fontes.
    static var directory: URL? {
        let fm = FileManager.default
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Glyphs"), fm.fileExists(atPath: bundled.path) {
            return bundled
        }
        let dev = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("icon/glyphs")
        return fm.fileExists(atPath: dev.path) ? dev : nil
    }

    static func pixelSize(points: CGFloat, scale: CGFloat) -> Int {
        let target = points * scale
        return pixelSizes.first { CGFloat($0) >= target } ?? pixelSizes[pixelSizes.count - 1]
    }

    static func fileName(_ name: String, pixels: Int) -> String { "\(name)-\(pixels).png" }

    static func exists(_ name: String) -> Bool {
        guard let dir = directory else { return false }
        return pixelSizes.allSatisfy { FileManager.default.fileExists(atPath: dir.appendingPathComponent(fileName(name, pixels: $0)).path) }
    }

    static func image(_ name: String, points: CGFloat, scale: CGFloat) -> NSImage? {
        let file = fileName(name, pixels: pixelSize(points: points, scale: scale))
        if let hit = cache[file] { return hit }
        guard let url = directory?.appendingPathComponent(file), let image = NSImage(contentsOf: url) else { return nil }
        cache[file] = image
        return image
    }
}

/// Placa em gravura; se o arquivo faltar, cai num quadrado colorido com um símbolo do sistema.
struct GlyphTile: View {
    let name: String
    var size: CGFloat = 38
    var fallbackSymbol: String = "questionmark"
    var fallbackColor: Color = .accentColor
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let image = Glyph.image(name, points: size, scale: scale) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol).font(.system(size: size * 0.45)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(fallbackColor.gradient, in: RoundedRectangle(cornerRadius: size * 0.225))
        }
    }
}
