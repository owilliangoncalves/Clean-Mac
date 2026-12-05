import AppKit

/// Vassoura simplificada para a barra de menus. É uma imagem de modelo (template): o macOS a
/// pinta de preto ou branco conforme a barra, então só importa a forma e a transparência.
enum MenuBarGlyph {
    static let side: CGFloat = 18

    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Coordenadas locais com o eixo da vassoura na vertical (cabo para cima); depois é girada.
    static func draw() {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: side / 2 + 0.2, yBy: side / 2 - 0.6)
        t.rotate(byDegrees: -36)
        t.concat()
        NSColor.black.setFill()
        NSColor.black.setStroke()

        // Cabo.
        let handle = NSBezierPath(roundedRect: NSRect(x: -0.55, y: 2.6, width: 1.1, height: 7.4), xRadius: 0.55, yRadius: 0.55)
        handle.fill()

        // Amarra.
        NSBezierPath(roundedRect: NSRect(x: -1.9, y: 1.5, width: 3.8, height: 1.35), xRadius: 0.4, yRadius: 0.4).fill()

        // Palha em leque, com frestas vazadas para ler como fios.
        let bristles = NSBezierPath()
        bristles.move(to: CGPoint(x: -1.55, y: 1.2))
        bristles.line(to: CGPoint(x: 1.55, y: 1.2))
        bristles.line(to: CGPoint(x: 3.5, y: -5.6))
        bristles.line(to: CGPoint(x: 1.6, y: -5.1))
        bristles.line(to: CGPoint(x: 0.4, y: -5.8))
        bristles.line(to: CGPoint(x: -0.9, y: -5.1))
        bristles.line(to: CGPoint(x: -2.3, y: -5.8))
        bristles.line(to: CGPoint(x: -3.5, y: -5.2))
        bristles.close()
        bristles.fill()

        NSGraphicsContext.current?.compositingOperation = .clear
        for x in [-0.95, 0.0, 0.95] as [CGFloat] {
            let gap = NSBezierPath()
            gap.move(to: CGPoint(x: x * 0.5, y: 0.2))
            gap.line(to: CGPoint(x: x * 2.5, y: -4.9))
            gap.lineWidth = 0.35
            gap.lineCapStyle = .round
            gap.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        // Faísca no canto superior esquerdo.
        let c = CGPoint(x: 3.6, y: 14.4), r: CGFloat = 2.3, k: CGFloat = 0.22
        let spark = NSBezierPath()
        spark.move(to: CGPoint(x: c.x, y: c.y + r))
        spark.line(to: CGPoint(x: c.x + r * k, y: c.y + r * k))
        spark.line(to: CGPoint(x: c.x + r, y: c.y))
        spark.line(to: CGPoint(x: c.x + r * k, y: c.y - r * k))
        spark.line(to: CGPoint(x: c.x, y: c.y - r))
        spark.line(to: CGPoint(x: c.x - r * k, y: c.y - r * k))
        spark.line(to: CGPoint(x: c.x - r, y: c.y))
        spark.line(to: CGPoint(x: c.x - r * k, y: c.y + r * k))
        spark.close()
        NSColor.black.setFill()
        spark.fill()
    }
}
