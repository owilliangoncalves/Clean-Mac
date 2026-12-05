// Desenha o ícone do CleanMac: uma vassoura em gravura (nanquim e hachura sobre papel creme)
// num fundo de cor chapada.
//   swift make-icon.swift <camada.png>   camada de arte (tela cheia, sem fundo) do pacote AppIcon.icon
// O fundo azul chapado está em AppIcon.icon/icon.json; o macOS aplica máscara, margem e sombra.
import AppKit

// MARK: - Paleta

let paper = NSColor(red: 0.965, green: 0.925, blue: 0.835, alpha: 1)
let ink = NSColor(red: 0.075, green: 0.07, blue: 0.08, alpha: 1)

// MARK: - Aleatório determinístico (o ícone sai igual a cada execução)

struct RNG {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) & 0xFFFFFF) / CGFloat(0x1000000)
    }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * next() }
}

// MARK: - Traços de gravura

/// Traço que afina nas duas pontas, como o buril: curva de Bézier quadrática com espessura variável.
func taper(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, width w: CGFloat, color: NSColor = ink, belly: CGFloat = 0.6) {
    let n = 18
    func point(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * p0.x + 2 * u * t * c.x + t * t * p1.x, y: u * u * p0.y + 2 * u * t * c.y + t * t * p1.y)
    }
    var left: [CGPoint] = [], right: [CGPoint] = []
    for i in 0...n {
        let t = CGFloat(i) / CGFloat(n)
        let a = point(max(0, t - 0.01)), b = point(min(1, t + 0.01))
        let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let len = max(hypot(d.x, d.y), 1e-6)
        let nrm = CGPoint(x: -d.y / len, y: d.x / len)
        let half = w / 2 * (0.12 + 0.88 * pow(sin(.pi * t), belly))
        let p = point(t)
        left.append(CGPoint(x: p.x + nrm.x * half, y: p.y + nrm.y * half))
        right.append(CGPoint(x: p.x - nrm.x * half, y: p.y - nrm.y * half))
    }
    let path = NSBezierPath()
    path.move(to: left[0])
    left.dropFirst().forEach { path.line(to: $0) }
    right.reversed().forEach { path.line(to: $0) }
    path.close()
    color.setFill()
    path.fill()
}

func line(_ a: CGPoint, _ b: CGPoint, width: CGFloat, bend: CGFloat = 0, color: NSColor = ink) {
    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
    let len = max(hypot(d.x, d.y), 1e-6)
    let c = CGPoint(x: mid.x - d.y / len * bend, y: mid.y + d.x / len * bend)
    taper(a, c, b, width: width, color: color)
}

func dot(_ c: CGPoint, r: CGFloat) {
    ink.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
}

func sparkle(center c: CGPoint, r: CGFloat) {
    let path = NSBezierPath()
    let k: CGFloat = 0.2
    let pts: [CGPoint] = [
        CGPoint(x: 0, y: r), CGPoint(x: r * k, y: r * k), CGPoint(x: r, y: 0), CGPoint(x: r * k, y: -r * k),
        CGPoint(x: 0, y: -r), CGPoint(x: -r * k, y: -r * k), CGPoint(x: -r, y: 0), CGPoint(x: -r * k, y: r * k),
    ]
    path.move(to: CGPoint(x: c.x + pts[0].x, y: c.y + pts[0].y))
    for p in pts.dropFirst() { path.line(to: CGPoint(x: c.x + p.x, y: c.y + p.y)) }
    path.close()
    paper.setFill(); path.fill()
    if r > 0.06 * 1000 / 20 {                          // hachura diagonal na metade de baixo à direita
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        var k = r * 0.12
        while k < r * 1.6 {
            line(CGPoint(x: c.x + k / 2 - r, y: c.y - k / 2 - r), CGPoint(x: c.x + k / 2 + r, y: c.y - k / 2 + r),
                 width: r * 0.045)
            k += r * 0.17
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    ink.setStroke(); path.lineWidth = r * 0.12; path.lineJoinStyle = .round; path.stroke()
}

// MARK: - A vassoura (coordenadas locais: eixo vertical, unidade = largura do ícone)

func drawBroom(_ rng: inout RNG) {
    let tipY: CGFloat = -0.50, topY: CGFloat = 0.03
    let binding: CGFloat = 0.115, handleEnd: CGFloat = 1.05

    // Cabo.
    let handle = NSBezierPath(rect: NSRect(x: -0.03, y: binding, width: 0.06, height: handleEnd - binding))
    paper.setFill(); handle.fill()
    for i in 0..<5 {                                   // sombreado: fios ao longo do cabo, mais densos à direita
        let x = 0.003 + CGFloat(i) * 0.0066
        line(CGPoint(x: x, y: binding + 0.01), CGPoint(x: x + rng.range(-0.002, 0.002), y: handleEnd - 0.02),
             width: 0.0042, color: ink)
    }
    for _ in 0..<26 {                                  // veios da madeira
        let x = rng.range(-0.024, -0.002), y = rng.range(binding + 0.03, handleEnd - 0.05)
        line(CGPoint(x: x, y: y), CGPoint(x: x + rng.range(-0.002, 0.002), y: y + rng.range(0.02, 0.06)), width: 0.0028)
    }
    ink.setStroke(); handle.lineWidth = 0.0085; handle.stroke()

    // Palha: contorno, fio a fio e contra-hachura.
    let bristles = NSBezierPath()
    bristles.move(to: CGPoint(x: -0.075, y: topY))
    bristles.curve(to: CGPoint(x: -0.215, y: tipY), controlPoint1: CGPoint(x: -0.095, y: -0.18), controlPoint2: CGPoint(x: -0.225, y: -0.3))
    let steps = 16
    for i in 1..<steps {                               // ponta em arco, com franja curta e irregular
        let t = CGFloat(i) / CGFloat(steps)
        let arc = -0.03 * sin(.pi * t)
        let fringe: CGFloat = (i % 2 == 0 ? 0.014 : -0.004) + rng.range(-0.006, 0.006)
        bristles.line(to: CGPoint(x: -0.215 + 0.43 * t, y: tipY + arc + fringe))
    }
    bristles.line(to: CGPoint(x: 0.215, y: tipY))
    bristles.curve(to: CGPoint(x: 0.075, y: topY), controlPoint1: CGPoint(x: 0.225, y: -0.3), controlPoint2: CGPoint(x: 0.095, y: -0.18))
    bristles.close()
    paper.setFill(); bristles.fill()

    NSGraphicsContext.saveGraphicsState()
    bristles.addClip()
    for i in 0..<58 {                                  // fios longos, abrindo em leque
        let f = CGFloat(i) / 57
        let x0 = -0.072 + 0.144 * f
        let x1 = x0 * 3.0 + rng.range(-0.012, 0.012)
        let y1 = tipY - 0.01 + rng.range(-0.02, 0.05)
        line(CGPoint(x: x0, y: topY), CGPoint(x: x1, y: y1), width: rng.range(0.0036, 0.0062), bend: rng.range(-0.008, 0.008))
    }
    for _ in 0..<34 {                                  // sombra junto à amarra, só no lado direito
        let x0 = rng.range(0.0, 0.072)
        let len = rng.range(0.05, 0.2)
        line(CGPoint(x: x0, y: topY), CGPoint(x: x0 * 2.3, y: topY - len), width: rng.range(0.003, 0.0052))
    }
    for k in 0..<7 {                                   // contorno sombreado da borda direita
        let off = CGFloat(k) * 0.011
        line(CGPoint(x: 0.07 - off * 0.3, y: topY - 0.02), CGPoint(x: 0.205 - off, y: tipY + 0.06), width: 0.0042, bend: 0.004)
    }
    for k in 1...6 {                                   // fiadas de palha: arcos de lado a lado
        let y = topY - CGFloat(k) * 0.075
        let half = 0.078 + CGFloat(k) * 0.02
        line(CGPoint(x: -half, y: y), CGPoint(x: half, y: y + 0.004), width: 0.0045, bend: -0.012)
    }
    NSGraphicsContext.restoreGraphicsState()
    ink.setStroke(); bristles.lineWidth = 0.0095; bristles.lineJoinStyle = .round; bristles.stroke()

    // Amarra: faixa com contra-hachura diagonal.
    let band = NSBezierPath(rect: NSRect(x: -0.088, y: topY, width: 0.176, height: binding - topY + 0.005))
    paper.setFill(); band.fill()
    NSGraphicsContext.saveGraphicsState()
    band.addClip()
    var x: CGFloat = -0.2
    while x < 0.2 {
        line(CGPoint(x: x, y: topY - 0.01), CGPoint(x: x + 0.1, y: binding + 0.02), width: 0.0052)
        line(CGPoint(x: x + 0.1, y: topY - 0.01), CGPoint(x: x, y: binding + 0.02), width: 0.0034)
        x += 0.016
    }
    NSGraphicsContext.restoreGraphicsState()
    ink.setStroke(); band.lineWidth = 0.0095; band.stroke()
}

// MARK: - Arte (poeira, vassoura e faíscas), independente do fundo

func drawArt(body: NSRect) {
    let W = body.width

    // Poeira em pontilhado: vai por baixo, então só aparece fora da palha.
    var dust = RNG(state: 7)
    for _ in 0..<85 {
        let a = dust.range(0, .pi * 2), r = pow(dust.next(), 0.55) * 0.2
        let c = CGPoint(x: body.minX + W * 0.2 + cos(a) * r * W * 1.1, y: body.minY + W * 0.3 + sin(a) * r * W * 0.9)
        dot(c, r: W * dust.range(0.003, 0.0095))
    }

    NSGraphicsContext.saveGraphicsState()          // isola a rotação da vassoura das faíscas
    let t = NSAffineTransform()
    t.translateX(by: body.midX + W * 0.07, yBy: body.midY + W * 0.045)
    t.rotate(byDegrees: -36)                        // cabo para o alto à direita; o cabo sangra pela borda
    t.scale(by: W * 1.12)
    t.concat()
    var rng = RNG(state: 20261205)
    NSGraphicsContext.saveGraphicsState()
    let shift = NSAffineTransform(); shift.translateX(by: 0, yBy: 0.05); shift.concat()
    drawBroom(&rng)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    sparkle(center: CGPoint(x: body.minX + W * 0.25, y: body.maxY - W * 0.2), r: W * 0.085)
    sparkle(center: CGPoint(x: body.minX + W * 0.41, y: body.maxY - W * 0.1), r: W * 0.04)
    NSGraphicsContext.restoreGraphicsState()
}

// MARK: - Ícone

/// Camada para o Icon Composer: só a arte, tela cheia e sem fundo; o macOS aplica máscara e margem.
func renderLayer(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    // 90% da tela: a ponta da palha aparece inteira; o cabo ainda sangra pela borda.
    let inset = CGFloat(px) * 0.05
    drawArt(body: NSRect(x: inset, y: inset, width: CGFloat(px) - 2 * inset, height: CGFloat(px) - 2 * inset))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write(Data("uso: swift make-icon.swift <camada.png>\n".utf8))
    exit(1)
}
try renderLayer(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
