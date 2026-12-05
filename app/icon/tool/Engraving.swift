// Primitivas de gravura compartilhadas pelo ícone do app e pelos ícones internos:
// traço que afina nas pontas, pontilhado, faísca e uma paleta de nanquim sobre papel creme.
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

func line(_ a: CGPoint, _ b: CGPoint, width: CGFloat, bend: CGFloat = 0, color: NSColor = ink, belly: CGFloat = 0.6) {
    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
    let len = max(hypot(d.x, d.y), 1e-6)
    let c = CGPoint(x: mid.x - d.y / len * bend, y: mid.y + d.x / len * bend)
    taper(a, c, b, width: width, color: color, belly: belly)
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
