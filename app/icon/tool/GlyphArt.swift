// Ícones internos em gravura: uma placa de cor chapada com um objeto em nanquim e hachura.
// Tudo é desenhado em coordenadas de 0 a 1 sobre a placa, então serve para qualquer tamanho.
import AppKit

struct GlyphSpec {
    let name: String
    let color: NSColor
    let draw: (inout RNG) -> Void
}

/// Cor da placa em desenho: permite recortar um vão pintando com a cor do fundo.
nonisolated(unsafe) var glyphBackdrop: NSColor = .clear

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(red: r, green: g, blue: b, alpha: 1) }

// MARK: - Peças de gravura

func poly(_ pts: [CGPoint]) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: pts[0])
    pts.dropFirst().forEach { path.line(to: $0) }
    path.close()
    return path
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
}

func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

/// Hachura paralela dentro de `path`: o espaçamento e a espessura definem o tom.
func hatch(_ path: NSBezierPath, angle: CGFloat, spacing: CGFloat, width: CGFloat, color: NSColor = ink, _ rng: inout RNG) {
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let b = path.bounds
    let c = CGPoint(x: b.midX, y: b.midY)
    let r = hypot(b.width, b.height) / 2 + 0.02
    let d = CGPoint(x: cos(angle), y: sin(angle)), n = CGPoint(x: -sin(angle), y: cos(angle))
    var t = -r
    while t <= r {
        let o = CGPoint(x: c.x + n.x * t, y: c.y + n.y * t)
        line(CGPoint(x: o.x - d.x * r, y: o.y - d.y * r), CGPoint(x: o.x + d.x * r, y: o.y + d.y * r),
             width: width * rng.range(0.85, 1.15), color: color, belly: 0.05)
        t += spacing * rng.range(0.88, 1.12)
    }
    NSGraphicsContext.restoreGraphicsState()
}

func fillPaper(_ path: NSBezierPath) { paper.setFill(); path.fill() }

func stroke(_ path: NSBezierPath, _ width: CGFloat = 0.014) {
    ink.setStroke()
    path.lineWidth = width
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    path.stroke()
}

/// Papel + contorno; a hachura entra por cima, antes do contorno final.
func engrave(_ path: NSBezierPath, width: CGFloat = 0.014, shade: (() -> Void)? = nil) {
    fillPaper(path)
    if let shade {                                    // a sombra nunca passa do contorno do objeto
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        shade()
        NSGraphicsContext.restoreGraphicsState()
    }
    stroke(path, width)
}

func withTransform(translate: CGPoint = .zero, rotate degrees: CGFloat = 0, around c: CGPoint = CGPoint(x: 0.5, y: 0.5),
                   _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: c.x + translate.x, yBy: c.y + translate.y)
    t.rotate(byDegrees: degrees)
    t.translateX(by: -c.x, yBy: -c.y)
    t.concat()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

// MARK: - Motivos

/// Cache: caixa de papelão em perspectiva isométrica, com fita.
func motifBox(_ rng: inout RNG) {
    let cx: CGFloat = 0.5, cy: CGFloat = 0.5, s: CGFloat = 0.285, k = s * 0.866
    let A = CGPoint(x: cx, y: cy + s), B = CGPoint(x: cx + k, y: cy + s / 2), C = CGPoint(x: cx + k, y: cy - s / 2)
    let D = CGPoint(x: cx, y: cy - s), E = CGPoint(x: cx - k, y: cy - s / 2), F = CGPoint(x: cx - k, y: cy + s / 2)
    let O = CGPoint(x: cx, y: cy)
    let top = poly([A, B, O, F]), left = poly([F, O, D, E]), right = poly([O, B, C, D])

    var r1 = rng, r2 = rng, r3 = rng
    engrave(left) { hatch(left, angle: .pi / 2, spacing: 0.024, width: 0.0055, &r1) }
    engrave(right) {
        hatch(right, angle: .pi / 2, spacing: 0.015, width: 0.0065, &r2)
        hatch(right, angle: .pi / 2.6, spacing: 0.03, width: 0.004, &r3)
    }
    engrave(top)
    // Fita larga cruzando o tampo, com hachura própria.
    let g = CGPoint(x: (F.x - A.x) * 0.15, y: (F.y - A.y) * 0.15)
    let m1 = mid(F, A), m2 = mid(B, O)
    let tape = poly([CGPoint(x: m1.x + g.x, y: m1.y + g.y), CGPoint(x: m2.x + g.x, y: m2.y + g.y),
                     CGPoint(x: m2.x - g.x, y: m2.y - g.y), CGPoint(x: m1.x - g.x, y: m1.y - g.y)])
    var r4 = rng
    engrave(tape, width: 0.01) { hatch(tape, angle: 0.5, spacing: 0.016, width: 0.0045, &r4) }
    stroke(top)
    stroke(poly([F, O, D, E]))
    stroke(poly([O, B, C, D]))
}

/// Lixeira: cesto de tela com tampa e alça.
func motifTrash(_ rng: inout RNG) {
    withTransform(rotate: -7) {
        let body = poly([CGPoint(x: 0.32, y: 0.64), CGPoint(x: 0.68, y: 0.64), CGPoint(x: 0.63, y: 0.2), CGPoint(x: 0.37, y: 0.2)])
        var r1 = rng, r2 = rng
        let right = poly([CGPoint(x: 0.53, y: 0.64), CGPoint(x: 0.68, y: 0.64), CGPoint(x: 0.63, y: 0.2), CGPoint(x: 0.5, y: 0.2)])
        engrave(body) {
            hatch(right, angle: 1.35, spacing: 0.016, width: 0.0055, &r1)
            hatch(right, angle: -1.2, spacing: 0.034, width: 0.0035, &r2)
            for i in 0..<5 {                              // nervuras
                let f = CGFloat(i) / 4
                line(CGPoint(x: 0.35 + 0.30 * f, y: 0.6), CGPoint(x: 0.395 + 0.21 * f, y: 0.24),
                     width: 0.0075, bend: 0.002, belly: 0.4)
            }
        }
        let handle = rounded(CGRect(x: 0.42, y: 0.74, width: 0.16, height: 0.06), 0.025)
        engrave(handle, width: 0.012)
        let lid = rounded(CGRect(x: 0.26, y: 0.64, width: 0.48, height: 0.095), 0.03)
        var r3 = rng
        engrave(lid) { hatch(lid, angle: 1.1, spacing: 0.02, width: 0.004, &r3) }
    }
}

/// Mail: envelope com aba, dobras e lacre.
func motifMail(_ rng: inout RNG) {
    withTransform(rotate: -9) {
        let body = rounded(CGRect(x: 0.19, y: 0.29, width: 0.62, height: 0.42), 0.02)
        var r1 = rng, r2 = rng
        let shadow = poly([CGPoint(x: 0.19, y: 0.71), CGPoint(x: 0.5, y: 0.47), CGPoint(x: 0.81, y: 0.71),
                           CGPoint(x: 0.81, y: 0.62), CGPoint(x: 0.5, y: 0.385), CGPoint(x: 0.19, y: 0.62)])
        engrave(body) {
            hatch(shadow, angle: 0.0, spacing: 0.013, width: 0.0045, &r1)
            line(CGPoint(x: 0.2, y: 0.3), CGPoint(x: 0.46, y: 0.49), width: 0.008, belly: 0.4)
            line(CGPoint(x: 0.8, y: 0.3), CGPoint(x: 0.54, y: 0.49), width: 0.008, belly: 0.4)
            let bottom = poly([CGPoint(x: 0.19, y: 0.29), CGPoint(x: 0.81, y: 0.29), CGPoint(x: 0.81, y: 0.34), CGPoint(x: 0.19, y: 0.34)])
            hatch(bottom, angle: 0.0, spacing: 0.02, width: 0.004, &r2)
        }
        let flap = poly([CGPoint(x: 0.19, y: 0.71), CGPoint(x: 0.81, y: 0.71), CGPoint(x: 0.5, y: 0.465)])
        engrave(flap)
        // Lacre.
        let seal = NSBezierPath(ovalIn: CGRect(x: 0.455, y: 0.43, width: 0.09, height: 0.09))
        ink.setFill(); seal.fill()
        paper.setFill()
        NSBezierPath(ovalIn: CGRect(x: 0.482, y: 0.457, width: 0.036, height: 0.036)).fill()
    }
}

/// Downloads: seta entrando numa bandeja.
func motifDownload(_ rng: inout RNG) {
    var r1 = rng, r2 = rng, r3 = rng, r4 = rng
    let opening = poly([CGPoint(x: 0.17, y: 0.34), CGPoint(x: 0.83, y: 0.34), CGPoint(x: 0.78, y: 0.26), CGPoint(x: 0.22, y: 0.26)])
    let front = poly([CGPoint(x: 0.22, y: 0.26), CGPoint(x: 0.78, y: 0.26), CGPoint(x: 0.73, y: 0.13), CGPoint(x: 0.27, y: 0.13)])
    engrave(front) { hatch(front, angle: .pi / 2, spacing: 0.022, width: 0.005, &r1) }
    engrave(opening) {
        hatch(opening, angle: 0.15, spacing: 0.011, width: 0.0065, &r2)
        hatch(opening, angle: -0.5, spacing: 0.02, width: 0.0045, &r3)
    }
    let arrow = poly([CGPoint(x: 0.425, y: 0.83), CGPoint(x: 0.575, y: 0.83), CGPoint(x: 0.575, y: 0.56), CGPoint(x: 0.71, y: 0.56),
                      CGPoint(x: 0.5, y: 0.285), CGPoint(x: 0.29, y: 0.56), CGPoint(x: 0.425, y: 0.56)])
    let rightHalf = poly([CGPoint(x: 0.5, y: 0.86), CGPoint(x: 0.76, y: 0.86), CGPoint(x: 0.76, y: 0.25), CGPoint(x: 0.5, y: 0.25)])
    engrave(arrow) {
        NSGraphicsContext.saveGraphicsState()
        arrow.addClip()
        hatch(rightHalf, angle: 1.2, spacing: 0.017, width: 0.0055, &r4)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Xcode: martelo com cabo de madeira e cabeça de aço.
func motifHammer(_ rng: inout RNG) {
    withTransform(translate: CGPoint(x: 0.015, y: -0.02), rotate: -38) {
        let c = CGPoint(x: 0.5, y: 0.5)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x, y: c.y + y) }
        var r1 = rng, r2 = rng, r3 = rng
        let handle = rounded(CGRect(x: c.x - 0.055, y: c.y - 0.42, width: 0.11, height: 0.6), 0.045)
        engrave(handle) {
            for i in 0..<5 {
                let x = c.x - 0.035 + CGFloat(i) * 0.017
                line(CGPoint(x: x, y: c.y - 0.4), CGPoint(x: x + 0.002, y: c.y + 0.15), width: 0.005, belly: 0.2)
            }
            let grip = poly([p(-0.06, -0.42), p(0.06, -0.42), p(0.06, -0.24), p(-0.06, -0.24)])
            hatch(grip, angle: 0.8, spacing: 0.016, width: 0.006, &r1)
        }
        let head = poly([p(-0.27, 0.15), p(0.22, 0.15), p(0.24, 0.34), p(-0.04, 0.34), p(-0.2, 0.27), p(-0.27, 0.29)])
        engrave(head, width: 0.016) {
            hatch(head, angle: 0.0, spacing: 0.014, width: 0.006, &r2)
            hatch(head, angle: .pi / 3, spacing: 0.026, width: 0.004, &r3)
            fillPaper(poly([p(-0.2, 0.30), p(0.17, 0.30), p(0.17, 0.322), p(-0.16, 0.322)]))   // reflexo
        }
    }
    sparkle(center: CGPoint(x: 0.8, y: 0.78), r: 0.08)
}

/// Modelos de IA: chip com pinos e uma faísca sobre o núcleo hachurado.
func motifChip(_ rng: inout RNG) {
    var r1 = rng, r2 = rng
    for i in 0..<4 {                                       // pinos nos quatro lados
        let t = 0.335 + CGFloat(i) * 0.11
        for (rect) in [CGRect(x: t, y: 0.17, width: 0.04, height: 0.1), CGRect(x: t, y: 0.73, width: 0.04, height: 0.1),
                       CGRect(x: 0.17, y: t, width: 0.1, height: 0.04), CGRect(x: 0.73, y: t, width: 0.1, height: 0.04)] {
            engrave(rounded(rect, 0.012), width: 0.01)
        }
    }
    let body = rounded(CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), 0.055)
    engrave(body)
    let die = rounded(CGRect(x: 0.33, y: 0.33, width: 0.34, height: 0.34), 0.03)
    ink.setFill(); die.fill()
    NSGraphicsContext.saveGraphicsState()
    die.addClip()
    hatch(die, angle: 0.7, spacing: 0.024, width: 0.0042, color: paper.withAlphaComponent(0.55), &r1)   // fios claros sobre o escuro
    hatch(die, angle: -0.7, spacing: 0.048, width: 0.003, color: paper.withAlphaComponent(0.35), &r2)
    NSGraphicsContext.restoreGraphicsState()
    sparkle(center: CGPoint(x: 0.5, y: 0.5), r: 0.115)
}

let glyphSpecs: [GlyphSpec] = [
    // Limpeza
    GlyphSpec(name: "cache", color: rgb(0.18, 0.42, 0.98), draw: motifBox),
    GlyphSpec(name: "logs", color: rgb(0.50, 0.53, 0.60), draw: motifLogs),
    GlyphSpec(name: "ai", color: rgb(0.62, 0.35, 0.95), draw: motifAIJunk),
    GlyphSpec(name: "debris", color: rgb(0.80, 0.62, 0.38), draw: motifDebris),
    GlyphSpec(name: "xcode", color: rgb(0.10, 0.68, 0.82), draw: motifHammer),
    GlyphSpec(name: "mail", color: rgb(0.37, 0.35, 0.90), draw: motifMail),
    GlyphSpec(name: "downloads", color: rgb(1.0, 0.62, 0.05), draw: motifDownload),
    GlyphSpec(name: "trash", color: rgb(0.90, 0.29, 0.25), draw: motifTrash),
    GlyphSpec(name: "quarantine", color: rgb(0.20, 0.72, 0.40), draw: motifShield),
    GlyphSpec(name: "broken", color: rgb(0.95, 0.35, 0.60), draw: motifBrokenLink),
    GlyphSpec(name: "system", color: rgb(0.18, 0.66, 0.70), draw: motifGear),
    // Revisar
    GlyphSpec(name: "large", color: rgb(0.62, 0.42, 0.28), draw: motifWeight),
    GlyphSpec(name: "backups", color: rgb(0.28, 0.78, 0.68), draw: motifPhoneBackup),
    GlyphSpec(name: "languages", color: rgb(0.96, 0.72, 0.10), draw: motifGlobe),
    GlyphSpec(name: "binaries", color: rgb(0.44, 0.47, 0.54), draw: motifLayers),
    GlyphSpec(name: "leftovers", color: rgb(0.95, 0.50, 0.25), draw: motifLeftovers),
    // Manutenção
    GlyphSpec(name: "dns", color: rgb(0.15, 0.55, 0.95), draw: motifNetwork),
    GlyphSpec(name: "spotlight", color: rgb(0.45, 0.35, 0.90), draw: motifMagnifier),
    GlyphSpec(name: "periodic", color: rgb(0.95, 0.45, 0.20), draw: motifCalendar),
    GlyphSpec(name: "permissions", color: rgb(0.40, 0.43, 0.52), draw: motifLock),
    GlyphSpec(name: "purgeable", color: rgb(0.30, 0.60, 0.78), draw: motifDrive),
    GlyphSpec(name: "ram", color: rgb(0.25, 0.70, 0.45), draw: motifRAM),
    GlyphSpec(name: "weekly", color: rgb(0.85, 0.35, 0.75), draw: motifWand),
    // Modelos de IA
    GlyphSpec(name: "models", color: rgb(0.62, 0.35, 0.95), draw: motifChip),
    GlyphSpec(name: "ollama", color: rgb(0.27, 0.30, 0.38), draw: motifTerminal),
    GlyphSpec(name: "lmstudio", color: rgb(0.40, 0.45, 0.95), draw: motifMonitor),
    GlyphSpec(name: "huggingface", color: rgb(0.98, 0.78, 0.15), draw: motifFace),
    // Barra lateral
    GlyphSpec(name: "overview", color: rgb(0.22, 0.50, 0.95), draw: motifPie),
    GlyphSpec(name: "maintenance", color: rgb(0.42, 0.56, 0.76), draw: motifTools),
    // Gerais
    GlyphSpec(name: "broom", color: rgb(0.18, 0.42, 0.98), draw: motifBroom),
    GlyphSpec(name: "apps", color: rgb(0.37, 0.35, 0.90), draw: motifApps),
]

// MARK: - Placa

func renderGlyph(_ spec: GlyphSpec, px: Int, seed: UInt64 = 42) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let size = CGFloat(px)
    let tile = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: size, height: size), xRadius: size * 0.225, yRadius: size * 0.225)
    glyphBackdrop = spec.color
    spec.color.setFill()
    tile.fill()
    tile.addClip()
    let t = NSAffineTransform()
    t.scale(by: size)
    t.concat()
    var rng = RNG(state: seed)
    spec.draw(&rng)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// Folha de contato em grade: cada ícone em 176 px, e abaixo em 76 px (cartão de 38 pt @2x) e 38 px.
func glyphSheet(_ specs: [GlyphSpec]) -> NSBitmapImageRep {
    let cols = 7, cellW = 196, cellH = 176 + 10 + 76 + 22
    let rows = (specs.count + cols - 1) / cols
    let width = cols * cellW + 20, height = rows * cellH + 20
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.96, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
    func draw(_ spec: GlyphSpec, px: Int, at p: CGPoint) {
        let img = NSImage(size: NSSize(width: px, height: px)); img.addRepresentation(renderGlyph(spec, px: px))
        img.draw(in: NSRect(x: p.x, y: p.y, width: CGFloat(px), height: CGFloat(px)))
    }
    for (i, spec) in specs.enumerated() {
        let col = i % cols, row = i / cols
        let x = CGFloat(10 + col * cellW), top = CGFloat(height - 10 - row * cellH)
        draw(spec, px: 176, at: CGPoint(x: x, y: top - 176))
        draw(spec, px: 76, at: CGPoint(x: x, y: top - 176 - 10 - 76))
        draw(spec, px: 38, at: CGPoint(x: x + 96, y: top - 176 - 10 - 76))
        let label = NSAttributedString(string: spec.name, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.darkGray])
        label.draw(at: CGPoint(x: x + 96, y: top - 176 - 10 - 76 + 50))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
