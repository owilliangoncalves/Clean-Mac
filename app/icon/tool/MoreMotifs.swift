// Demais motivos dos ícones internos (ver GlyphArt.swift para as peças e o motor de hachura).
import AppKit

func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

func circle(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}

func ringPath(_ c: CGPoint, outer: CGFloat, inner: CGFloat) -> NSBezierPath {
    let p = circle(c, outer)
    p.append(circle(c, inner))
    p.windingRule = .evenOdd
    return p
}

func inkSparkle(_ c: CGPoint, _ r: CGFloat) {
    let k: CGFloat = 0.2
    let pts = [P(c.x, c.y + r), P(c.x + r * k, c.y + r * k), P(c.x + r, c.y), P(c.x + r * k, c.y - r * k),
               P(c.x, c.y - r), P(c.x - r * k, c.y - r * k), P(c.x - r, c.y), P(c.x - r * k, c.y + r * k)]
    ink.setFill()
    poly(pts).fill()
}

func arcArrow(center c: CGPoint, radius r: CGFloat, from a: CGFloat, to b: CGFloat, width: CGFloat) {
    let path = NSBezierPath()
    path.appendArc(withCenter: c, radius: r, startAngle: a, endAngle: b, clockwise: false)
    path.lineWidth = width
    path.lineCapStyle = .round
    ink.setStroke()
    path.stroke()
    let e = b * .pi / 180
    let n = P(cos(e), sin(e)), t = P(-sin(e), cos(e))
    let base = P(c.x + r * n.x, c.y + r * n.y)
    poly([P(base.x + t.x * 0.06, base.y + t.y * 0.06), P(base.x + n.x * 0.05, base.y + n.y * 0.05),
          P(base.x - n.x * 0.05, base.y - n.y * 0.05)]).fill()
}

func rightShade(_ rect: CGRect, _ rng: inout RNG, angle: CGFloat = 1.3, spacing: CGFloat = 0.017, width: CGFloat = 0.005) -> () -> Void {
    var r = rng
    let region = poly([P(rect.midX + rect.width * 0.1, rect.minY), P(rect.maxX, rect.minY), P(rect.maxX, rect.maxY), P(rect.midX + rect.width * 0.1, rect.maxY)])
    return { hatch(region, angle: angle, spacing: spacing, width: width, &r) }
}

// MARK: - Limpeza

func motifLogs(_ rng: inout RNG) {
    withTransform(rotate: -6) {
        let page = poly([P(0.27, 0.16), P(0.73, 0.16), P(0.73, 0.66), P(0.57, 0.84), P(0.27, 0.84)])
        var r1 = rng
        engrave(page) {
            hatch(poly([P(0.64, 0.16), P(0.73, 0.16), P(0.73, 0.66), P(0.64, 0.66)]), angle: 1.3, spacing: 0.018, width: 0.005, &r1)
            let lens: [CGFloat] = [0.3, 0.36, 0.2, 0.34, 0.28, 0.16]
            for i in 0..<6 {
                let y = 0.6 - CGFloat(i) * 0.07
                line(P(0.33, y), P(0.33 + lens[i], y), width: 0.014, belly: 0.25)
            }
        }
        var r2 = rng
        let fold = poly([P(0.57, 0.84), P(0.57, 0.66), P(0.73, 0.66)])
        engrave(fold) { hatch(fold, angle: 0.8, spacing: 0.014, width: 0.005, &r2) }
    }
}

func motifAIJunk(_ rng: inout RNG) {
    var r1 = rng
    let tail = poly([P(0.3, 0.36), P(0.25, 0.17), P(0.48, 0.36)])
    engrave(tail)
    let bubble = rounded(CGRect(x: 0.15, y: 0.32, width: 0.7, height: 0.48), 0.11)
    engrave(bubble) { hatch(poly([P(0.55, 0.32), P(0.85, 0.32), P(0.85, 0.8), P(0.55, 0.8)]), angle: 1.25, spacing: 0.018, width: 0.005, &r1) }
    inkSparkle(P(0.43, 0.56), 0.15)
    inkSparkle(P(0.66, 0.66), 0.07)
    inkSparkle(P(0.67, 0.46), 0.045)
}

func motifShield(_ rng: inout RNG) {
    let s = NSBezierPath()
    s.move(to: P(0.5, 0.87)); s.line(to: P(0.8, 0.76)); s.line(to: P(0.8, 0.5))
    s.curve(to: P(0.5, 0.13), controlPoint1: P(0.8, 0.3), controlPoint2: P(0.64, 0.2))
    s.curve(to: P(0.2, 0.5), controlPoint1: P(0.36, 0.2), controlPoint2: P(0.2, 0.3))
    s.line(to: P(0.2, 0.76)); s.close()
    var r1 = rng, r2 = rng
    engrave(s, width: 0.016) {
        hatch(poly([P(0.5, 0.9), P(0.85, 0.9), P(0.85, 0.1), P(0.5, 0.1)]), angle: 1.3, spacing: 0.017, width: 0.0055, &r1)
        hatch(poly([P(0.62, 0.9), P(0.85, 0.9), P(0.85, 0.1), P(0.62, 0.1)]), angle: -1.1, spacing: 0.034, width: 0.004, &r2)
    }
    line(P(0.33, 0.5), P(0.46, 0.35), width: 0.075, belly: 0.3)
    line(P(0.46, 0.35), P(0.68, 0.65), width: 0.075, belly: 0.3)
}

func chainLink(_ c: CGPoint, angle: CGFloat, _ rng: inout RNG) {
    withTransform(rotate: angle, around: c) {
        let outer = rounded(CGRect(x: c.x - 0.16, y: c.y - 0.085, width: 0.32, height: 0.17), 0.085)
        outer.append(rounded(CGRect(x: c.x - 0.09, y: c.y - 0.03, width: 0.18, height: 0.06), 0.03))
        outer.windingRule = .evenOdd
        var r = rng
        engrave(outer) { hatch(poly([P(c.x - 0.2, c.y - 0.1), P(c.x + 0.2, c.y - 0.1), P(c.x + 0.2, c.y - 0.02), P(c.x - 0.2, c.y - 0.02)]), angle: 0.1, spacing: 0.014, width: 0.005, &r) }
    }
}

func motifBrokenLink(_ rng: inout RNG) {
    chainLink(P(0.345, 0.615), angle: -35, &rng)
    chainLink(P(0.655, 0.385), angle: -35, &rng)
    // Rachadura entre os elos e fagulhas.
    line(P(0.47, 0.58), P(0.52, 0.5), width: 0.016, belly: 0.3)
    line(P(0.52, 0.5), P(0.48, 0.44), width: 0.016, belly: 0.3)
    line(P(0.48, 0.44), P(0.53, 0.38), width: 0.016, belly: 0.3)
    var d = RNG(state: 11)
    for _ in 0..<14 { dot(P(d.range(0.4, 0.6), d.range(0.34, 0.66)), r: d.range(0.004, 0.01)) }
}

func motifGear(_ rng: inout RNG) {
    let c = P(0.5, 0.5), n = 8, pitch = 2 * CGFloat.pi / CGFloat(n)
    var pts: [CGPoint] = []
    for i in 0..<n {
        let a = CGFloat(i) * pitch
        for (off, r) in [(-0.5, 0.27), (-0.27, 0.27), (-0.17, 0.36), (0.17, 0.36), (0.27, 0.27)] as [(CGFloat, CGFloat)] {
            pts.append(P(c.x + r * cos(a + off * pitch), c.y + r * sin(a + off * pitch)))
        }
    }
    let gear = poly(pts)
    gear.append(circle(c, 0.11))
    gear.windingRule = .evenOdd
    var r1 = rng, r2 = rng
    engrave(gear, width: 0.016) {
        hatch(poly([P(0.5, 0.9), P(0.9, 0.9), P(0.9, 0.1), P(0.5, 0.1)]), angle: 1.2, spacing: 0.017, width: 0.0055, &r1)
        hatch(poly([P(0.65, 0.9), P(0.9, 0.9), P(0.9, 0.1), P(0.65, 0.1)]), angle: -1.0, spacing: 0.034, width: 0.004, &r2)
    }
}

func motifWeight(_ rng: inout RNG) {
    var r1 = rng
    let body = poly([P(0.37, 0.62), P(0.63, 0.62), P(0.82, 0.2), P(0.18, 0.2)])
    engrave(body, width: 0.016) {
        hatch(poly([P(0.5, 0.65), P(0.9, 0.65), P(0.9, 0.18), P(0.5, 0.18)]), angle: 1.15, spacing: 0.016, width: 0.0055, &r1)
    }
    let handle = rounded(CGRect(x: 0.4, y: 0.6, width: 0.2, height: 0.2), 0.08)
    handle.append(rounded(CGRect(x: 0.45, y: 0.66, width: 0.1, height: 0.09), 0.04))
    handle.windingRule = .evenOdd
    engrave(handle, width: 0.014)
    line(P(0.27, 0.34), P(0.73, 0.34), width: 0.012, belly: 0.3)    // faixa de peso
}

func motifPhoneBackup(_ rng: inout RNG) {
    var r1 = rng
    let phone = rounded(CGRect(x: 0.36, y: 0.2, width: 0.28, height: 0.6), 0.05)
    engrave(phone, width: 0.016) {
        let screen = rounded(CGRect(x: 0.39, y: 0.25, width: 0.22, height: 0.48), 0.025)
        hatch(screen, angle: 1.2, spacing: 0.022, width: 0.0045, &r1)
        stroke(screen, 0.008)
    }
    ink.setFill(); rounded(CGRect(x: 0.46, y: 0.755, width: 0.08, height: 0.02), 0.01).fill()
    arcArrow(center: P(0.5, 0.5), radius: 0.36, from: 15, to: 100, width: 0.035)
    arcArrow(center: P(0.5, 0.5), radius: 0.36, from: 195, to: 280, width: 0.035)
}

func motifGlobe(_ rng: inout RNG) {
    let c = P(0.5, 0.5), r: CGFloat = 0.34
    var r1 = rng, r2 = rng
    let globe = circle(c, r)
    engrave(globe, width: 0.018) {
        hatch(poly([P(0.55, 0.9), P(0.9, 0.9), P(0.9, 0.1), P(0.55, 0.1)]), angle: 1.25, spacing: 0.017, width: 0.0055, &r1)
        hatch(poly([P(0.7, 0.9), P(0.9, 0.9), P(0.9, 0.1), P(0.7, 0.1)]), angle: -1.0, spacing: 0.032, width: 0.004, &r2)
        for rx in [0.13, 0.25] as [CGFloat] {
            let m = NSBezierPath(ovalIn: CGRect(x: c.x - rx, y: c.y - r, width: 2 * rx, height: 2 * r))
            m.lineWidth = 0.009; ink.setStroke(); m.stroke()
        }
        line(P(c.x - r, c.y), P(c.x + r, c.y), width: 0.01, belly: 0.3)
        line(P(c.x - 0.3, c.y + 0.16), P(c.x + 0.3, c.y + 0.16), width: 0.008, bend: -0.02, belly: 0.3)
        line(P(c.x - 0.3, c.y - 0.16), P(c.x + 0.3, c.y - 0.16), width: 0.008, bend: 0.02, belly: 0.3)
    }
}

func motifLayers(_ rng: inout RNG) {
    var r1 = rng, r2 = rng, r3 = rng
    let back = rounded(CGRect(x: 0.17, y: 0.34, width: 0.46, height: 0.46), 0.05)
    engrave(back, width: 0.016) {
        hatch(back, angle: 0.8, spacing: 0.012, width: 0.0055, &r1)
        hatch(back, angle: -0.8, spacing: 0.024, width: 0.004, &r2)
    }
    let front = rounded(CGRect(x: 0.37, y: 0.18, width: 0.46, height: 0.46), 0.05)
    engrave(front, width: 0.016) {
        hatch(poly([P(0.6, 0.64), P(0.83, 0.64), P(0.83, 0.18), P(0.6, 0.18)]), angle: 1.25, spacing: 0.018, width: 0.005, &r3)
        for i in 0..<3 { line(P(0.43, 0.54 - CGFloat(i) * 0.1), P(0.43 + 0.22 - CGFloat(i) * 0.04, 0.54 - CGFloat(i) * 0.1), width: 0.014, belly: 0.25) }
    }
}

func motifLeftovers(_ rng: inout RNG) {
    withTransform(rotate: -7) {
        var r1 = rng
        let tab = poly([P(0.2, 0.7), P(0.2, 0.76), P(0.4, 0.76), P(0.46, 0.7)])
        engrave(tab)
        let body = rounded(CGRect(x: 0.2, y: 0.32, width: 0.6, height: 0.4), 0.035)
        engrave(body, width: 0.016) {
            hatch(poly([P(0.58, 0.32), P(0.8, 0.32), P(0.8, 0.72), P(0.58, 0.72)]), angle: 1.25, spacing: 0.017, width: 0.0055, &r1)
        }
    }
    var d = RNG(state: 5)
    for _ in 0..<46 { dot(P(d.range(0.18, 0.74), d.range(0.1, 0.3) - d.next() * 0.05), r: d.range(0.004, 0.012)) }
}

// MARK: - Manutenção

func motifNetwork(_ rng: inout RNG) {
    let hub = P(0.5, 0.52), nodes = [P(0.5, 0.82), P(0.2, 0.28), P(0.8, 0.28)]
    for n in nodes { line(hub, n, width: 0.022, belly: 0.25) }
    var r = rng
    for n in nodes {
        let node = circle(n, 0.085)
        engrave(node, width: 0.014) { hatch(poly([P(n.x, n.y - 0.1), P(n.x + 0.1, n.y - 0.1), P(n.x + 0.1, n.y + 0.1), P(n.x, n.y + 0.1)]), angle: 1.2, spacing: 0.014, width: 0.005, &r) }
    }
    let center = circle(hub, 0.125)
    engrave(center, width: 0.016) { hatch(circle(hub, 0.125), angle: 0.8, spacing: 0.016, width: 0.0055, &r) }
    paper.setFill(); circle(hub, 0.05).fill()
    stroke(circle(hub, 0.05), 0.01)
}

func motifMagnifier(_ rng: inout RNG) {
    let c = P(0.43, 0.57)
    withTransform(rotate: -45, around: c) {
        engrave(rounded(CGRect(x: c.x + 0.24, y: c.y - 0.045, width: 0.34, height: 0.09), 0.045), width: 0.015)
    }
    var r1 = rng
    let glass = circle(c, 0.2)
    engrave(glass, width: 0.012) {
        hatch(glass, angle: 0.8, spacing: 0.034, width: 0.0035, &r1)
        line(P(c.x - 0.12, c.y + 0.08), P(c.x - 0.04, c.y + 0.15), width: 0.016, bend: 0.01, color: paper, belly: 0.3)
    }
    let ring = ringPath(c, outer: 0.27, inner: 0.2)
    var r2 = rng
    engrave(ring, width: 0.016) { hatch(circle(c, 0.28), angle: 1.1, spacing: 0.02, width: 0.005, &r2) }
    sparkle(center: P(0.78, 0.78), r: 0.07)
}

func motifCalendar(_ rng: inout RNG) {
    var r1 = rng
    let page = rounded(CGRect(x: 0.19, y: 0.18, width: 0.62, height: 0.6), 0.05)
    engrave(page, width: 0.016)
    let header = poly([P(0.19, 0.62), P(0.81, 0.62), P(0.81, 0.73), P(0.19, 0.73)])
    ink.setFill(); header.fill()
    for x in [0.32, 0.6] as [CGFloat] { engrave(rounded(CGRect(x: x, y: 0.7, width: 0.07, height: 0.15), 0.025), width: 0.012) }
    for row in 0..<3 {
        for col in 0..<3 {
            let cell = rounded(CGRect(x: 0.27 + CGFloat(col) * 0.17, y: 0.46 - CGFloat(row) * 0.13, width: 0.12, height: 0.09), 0.015)
            if row == 1 && col == 1 { ink.setFill(); cell.fill() } else { engrave(cell, width: 0.008) }
        }
    }
    hatch(poly([P(0.7, 0.2), P(0.8, 0.2), P(0.8, 0.6), P(0.7, 0.6)]), angle: 1.2, spacing: 0.02, width: 0.004, &r1)
    stroke(page, 0.016)
}

func motifLock(_ rng: inout RNG) {
    var r1 = rng
    let shackle = rounded(CGRect(x: 0.33, y: 0.44, width: 0.34, height: 0.38), 0.17)
    shackle.append(rounded(CGRect(x: 0.405, y: 0.44, width: 0.19, height: 0.29), 0.095))
    shackle.windingRule = .evenOdd
    engrave(shackle, width: 0.016)
    let body = rounded(CGRect(x: 0.24, y: 0.18, width: 0.52, height: 0.37), 0.05)
    engrave(body, width: 0.016) { hatch(poly([P(0.52, 0.18), P(0.76, 0.18), P(0.76, 0.55), P(0.52, 0.55)]), angle: 1.25, spacing: 0.017, width: 0.0055, &r1) }
    ink.setFill()
    circle(P(0.5, 0.4), 0.045).fill()
    poly([P(0.475, 0.39), P(0.525, 0.39), P(0.535, 0.27), P(0.465, 0.27)]).fill()
}

func motifDrive(_ rng: inout RNG) {
    var r1 = rng, r2 = rng
    // Disco rígido visto de cima: caixa de alumínio, prato com cubo e braço de leitura.
    let drive = rounded(CGRect(x: 0.15, y: 0.2, width: 0.7, height: 0.6), 0.055)
    engrave(drive, width: 0.016) {
        hatch(poly([P(0.62, 0.2), P(0.85, 0.2), P(0.85, 0.8), P(0.62, 0.8)]), angle: 1.25, spacing: 0.017, width: 0.0055, &r1)
    }
    let platter = circle(P(0.44, 0.5), 0.23)
    engrave(platter, width: 0.014) {
        hatch(poly([P(0.44, 0.75), P(0.7, 0.75), P(0.7, 0.25), P(0.44, 0.25)]), angle: 0.9, spacing: 0.02, width: 0.0042, &r2)
        stroke(circle(P(0.44, 0.5), 0.13), 0.008)
    }
    ink.setFill(); circle(P(0.44, 0.5), 0.035).fill()
    // Braço de leitura saindo do pivô no canto superior direito.
    circle(P(0.74, 0.68), 0.03).fill()
    line(P(0.74, 0.68), P(0.5, 0.52), width: 0.03, belly: 0.3)
    circle(P(0.78, 0.27), 0.018).fill()                      // LED
    sparkle(center: P(0.8, 0.84), r: 0.075)
}

func motifRAM(_ rng: inout RNG) {
    var r1 = rng
    let stick = rounded(CGRect(x: 0.09, y: 0.33, width: 0.82, height: 0.36), 0.02)
    engrave(stick, width: 0.016)
    for i in 0..<4 {
        let chip = rounded(CGRect(x: 0.17 + CGFloat(i) * 0.19, y: 0.41, width: 0.14, height: 0.2), 0.012)
        ink.setFill(); chip.fill()
        hatch(chip, angle: 0.7, spacing: 0.024, width: 0.0035, color: paper.withAlphaComponent(0.5), &r1)
    }
    for i in 0..<12 {
        engrave(rounded(CGRect(x: 0.12 + CGFloat(i) * 0.067, y: 0.23, width: 0.04, height: 0.1), 0.006), width: 0.009)
    }
    sparkle(center: P(0.8, 0.82), r: 0.075)
}

func motifWand(_ rng: inout RNG) {
    var r1 = rng
    withTransform(translate: P(-0.04, -0.04), rotate: 45) {
        let wand = rounded(CGRect(x: 0.2, y: 0.46, width: 0.6, height: 0.085), 0.04)
        engrave(wand, width: 0.015) {
            hatch(poly([P(0.2, 0.46), P(0.8, 0.46), P(0.8, 0.49), P(0.2, 0.49)]), angle: 0.0, spacing: 0.012, width: 0.005, &r1)
        }
        ink.setFill()
        rounded(CGRect(x: 0.2, y: 0.46, width: 0.14, height: 0.085), 0.04).fill()
        rounded(CGRect(x: 0.68, y: 0.46, width: 0.06, height: 0.085), 0.02).fill()
    }
    sparkle(center: P(0.74, 0.74), r: 0.16)
    sparkle(center: P(0.3, 0.76), r: 0.06)
    sparkle(center: P(0.8, 0.34), r: 0.05)
}

// MARK: - Origens de modelos

func motifTerminal(_ rng: inout RNG) {
    var r1 = rng
    let win = rounded(CGRect(x: 0.13, y: 0.22, width: 0.74, height: 0.58), 0.05)
    engrave(win, width: 0.016) {
        hatch(poly([P(0.13, 0.7), P(0.87, 0.7), P(0.87, 0.8), P(0.13, 0.8)]), angle: 0.6, spacing: 0.013, width: 0.005, &r1)
    }
    ink.setFill()
    for i in 0..<3 { circle(P(0.2 + CGFloat(i) * 0.06, 0.75), 0.017).fill() }
    rounded(CGRect(x: 0.18, y: 0.27, width: 0.64, height: 0.4), 0.025).fill()
    line(P(0.27, 0.58), P(0.37, 0.5), width: 0.035, color: paper, belly: 0.3)
    line(P(0.37, 0.5), P(0.27, 0.42), width: 0.035, color: paper, belly: 0.3)
    line(P(0.43, 0.4), P(0.56, 0.4), width: 0.035, color: paper, belly: 0.3)
}

func motifMonitor(_ rng: inout RNG) {
    var r1 = rng
    let base = rounded(CGRect(x: 0.34, y: 0.16, width: 0.32, height: 0.05), 0.02)
    engrave(base, width: 0.014)
    engrave(poly([P(0.44, 0.34), P(0.56, 0.34), P(0.58, 0.21), P(0.42, 0.21)]), width: 0.014)
    let screen = rounded(CGRect(x: 0.13, y: 0.32, width: 0.74, height: 0.48), 0.04)
    engrave(screen, width: 0.016) { hatch(poly([P(0.7, 0.32), P(0.87, 0.32), P(0.87, 0.8), P(0.7, 0.8)]), angle: 1.2, spacing: 0.02, width: 0.004, &r1) }
    ink.setFill(); rounded(CGRect(x: 0.18, y: 0.37, width: 0.64, height: 0.38), 0.025).fill()
    sparkle(center: P(0.5, 0.56), r: 0.14)
}

func motifFace(_ rng: inout RNG) {
    var r1 = rng, r2 = rng
    let c = P(0.5, 0.5)
    engrave(circle(c, 0.34), width: 0.018) {
        hatch(poly([P(0.58, 0.9), P(0.9, 0.9), P(0.9, 0.1), P(0.58, 0.1)]), angle: 1.2, spacing: 0.018, width: 0.0055, &r1)
        hatch(poly([P(0.1, 0.34), P(0.9, 0.34), P(0.9, 0.1), P(0.1, 0.1)]), angle: 0.2, spacing: 0.03, width: 0.004, &r2)
    }
    ink.setFill()
    NSBezierPath(ovalIn: CGRect(x: 0.36, y: 0.52, width: 0.07, height: 0.11)).fill()
    NSBezierPath(ovalIn: CGRect(x: 0.57, y: 0.52, width: 0.07, height: 0.11)).fill()
    line(P(0.34, 0.42), P(0.66, 0.42), width: 0.03, bend: -0.14, belly: 0.4)
    var d = RNG(state: 3)
    for _ in 0..<10 { dot(P(d.range(0.3, 0.38), d.range(0.4, 0.5)), r: d.range(0.003, 0.006)); dot(P(d.range(0.62, 0.7), d.range(0.4, 0.5)), r: d.range(0.003, 0.006)) }
}

// MARK: - Gerais

func motifBroom(_ rng: inout RNG) {
    var d = RNG(state: 9)
    for _ in 0..<40 { dot(P(d.range(0.08, 0.3), d.range(0.12, 0.4)), r: d.range(0.004, 0.011)) }
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: 0.56, yBy: 0.5)
    t.rotate(byDegrees: -36)
    t.scale(by: 0.78)
    t.translateX(by: 0, yBy: 0.2)
    t.concat()
    var r = RNG(state: 20261205)
    drawBroom(&r)
    NSGraphicsContext.restoreGraphicsState()
    sparkle(center: P(0.25, 0.8), r: 0.08)
}

func motifApps(_ rng: inout RNG) {
    var r = rng
    let cells: [(CGPoint, CGFloat)] = [(P(0.18, 0.54), 0.6), (P(0.54, 0.54), 1.2), (P(0.18, 0.18), -0.7), (P(0.54, 0.18), 0.0)]
    for (i, cell) in cells.enumerated() {
        let rect = CGRect(x: cell.0.x, y: cell.0.y, width: 0.28, height: 0.28)
        let tile = rounded(rect, 0.06)
        engrave(tile, width: 0.016) {
            hatch(tile, angle: cell.1, spacing: i == 0 ? 0.014 : 0.022, width: i == 0 ? 0.006 : 0.0045, &r)
        }
    }
    inkSparkle(P(0.68, 0.32), 0.07)
}

// MARK: - Barra lateral

/// Resumo: gráfico de pizza (usado x livre), com a fatia livre deslocada.
func motifPie(_ rng: inout RNG) {
    let c = P(0.5, 0.48), r: CGFloat = 0.33
    func wedge(_ a: CGFloat, _ b: CGFloat, offset: CGFloat) -> NSBezierPath {
        let mid = (a + b) / 2 * .pi / 180
        let o = P(c.x + cos(mid) * offset, c.y + sin(mid) * offset)
        let path = NSBezierPath()
        path.move(to: o)
        path.appendArc(withCenter: o, radius: r, startAngle: a, endAngle: b, clockwise: false)
        path.close()
        return path
    }
    var r1 = rng, r2 = rng, r3 = rng
    let used = wedge(20, 290, offset: 0)
    engrave(used, width: 0.018) {
        hatch(used, angle: 0.9, spacing: 0.015, width: 0.0058, &r1)
        hatch(used, angle: -0.6, spacing: 0.03, width: 0.0042, &r2)
    }
    let free = wedge(290, 380, offset: 0.05)
    engrave(free, width: 0.018) { hatch(free, angle: 1.3, spacing: 0.032, width: 0.0035, &r3) }
    sparkle(center: P(0.78, 0.8), r: 0.075)
}

/// Manutenção: chave de boca e chave de fenda cruzadas.
func motifTools(_ rng: inout RNG) {
    var r1 = rng, r2 = rng, r3 = rng
    let c = P(0.5, 0.5)
    withTransform(rotate: -40) {
        let handle = rounded(CGRect(x: c.x - 0.065, y: c.y - 0.36, width: 0.13, height: 0.26), 0.05)
        engrave(handle, width: 0.016) {
            for i in 0..<4 { line(P(c.x - 0.04 + CGFloat(i) * 0.027, c.y - 0.34), P(c.x - 0.04 + CGFloat(i) * 0.027, c.y - 0.12), width: 0.007, belly: 0.2) }
        }
        let shaft = rounded(CGRect(x: c.x - 0.018, y: c.y - 0.12, width: 0.036, height: 0.42), 0.008)
        engrave(shaft, width: 0.012) { hatch(poly([P(c.x, c.y - 0.12), P(c.x + 0.03, c.y - 0.12), P(c.x + 0.03, c.y + 0.3), P(c.x, c.y + 0.3)]), angle: 1.4, spacing: 0.012, width: 0.0045, &r1) }
        engrave(poly([P(c.x - 0.034, c.y + 0.3), P(c.x + 0.034, c.y + 0.3), P(c.x + 0.012, c.y + 0.37), P(c.x - 0.012, c.y + 0.37)]), width: 0.012)
    }
    withTransform(rotate: 40) {
        let shaft = rounded(CGRect(x: c.x - 0.05, y: c.y - 0.34, width: 0.1, height: 0.5), 0.045)
        engrave(shaft, width: 0.016) { hatch(poly([P(c.x, c.y - 0.34), P(c.x + 0.06, c.y - 0.34), P(c.x + 0.06, c.y + 0.16), P(c.x, c.y + 0.16)]), angle: 1.3, spacing: 0.015, width: 0.0055, &r2) }
        let head = circle(P(c.x, c.y + 0.23), 0.14)
        engrave(head, width: 0.016) { hatch(poly([P(c.x, c.y + 0.1), P(c.x + 0.16, c.y + 0.1), P(c.x + 0.16, c.y + 0.4), P(c.x, c.y + 0.4)]), angle: 1.2, spacing: 0.016, width: 0.0055, &r3) }
        // Boca da chave: recorta o vão com a cor da placa e refaz o contorno.
        glyphBackdrop.setFill()
        CGRect(x: c.x - 0.05, y: c.y + 0.27, width: 0.1, height: 0.2).fill()
        let mouth = NSBezierPath()
        mouth.move(to: P(c.x - 0.05, c.y + 0.4)); mouth.line(to: P(c.x - 0.05, c.y + 0.27))
        mouth.line(to: P(c.x + 0.05, c.y + 0.27)); mouth.line(to: P(c.x + 0.05, c.y + 0.4))
        stroke(mouth, 0.016)
    }
}

// MARK: - Detritos

/// Detritos de apps: uma pá de lixo com resíduos, o que se varre sem perder nada.
func motifDebris(_ rng: inout RNG) {
    var r1 = rng, r2 = rng
    // Cabo, atrás da pá.
    withTransform(rotate: 0) {
        let handle = NSBezierPath()
        handle.move(to: P(0.70, 0.46)); handle.line(to: P(0.84, 0.84))
        handle.lineWidth = 0.06; handle.lineCapStyle = .round
        ink.setStroke(); handle.stroke()
        let inner = NSBezierPath()
        inner.move(to: P(0.70, 0.46)); inner.line(to: P(0.84, 0.84))
        inner.lineWidth = 0.036; inner.lineCapStyle = .round
        paper.setStroke(); inner.stroke()
    }
    // Parede de trás e fundo da pá.
    let back = poly([P(0.60, 0.22), P(0.76, 0.46), P(0.76, 0.60), P(0.60, 0.36)])
    engrave(back, width: 0.016) { hatch(back, angle: 1.0, spacing: 0.013, width: 0.0055, &r1) }
    let pan = poly([P(0.10, 0.30), P(0.60, 0.22), P(0.76, 0.46), P(0.22, 0.56)])
    engrave(pan, width: 0.016) {
        hatch(poly([P(0.45, 0.2), P(0.8, 0.2), P(0.8, 0.6), P(0.45, 0.6)]), angle: 1.2, spacing: 0.018, width: 0.0055, &r2)
    }
    // Resíduos em cima da pá: folhinhas e pontos.
    for (x, y, a) in [(0.30, 0.50, 0.5), (0.45, 0.52, -0.4), (0.38, 0.57, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
        withTransform(rotate: a * 57.3, around: P(x, y)) {
            engrave(poly([P(x - 0.05, y), P(x, y + 0.025), P(x + 0.05, y), P(x, y - 0.025)]), width: 0.01)
        }
    }
    var d = RNG(state: 21)
    for _ in 0..<26 { dot(P(d.range(0.16, 0.66), d.range(0.50, 0.66)), r: d.range(0.004, 0.011)) }
    sparkle(center: P(0.28, 0.80), r: 0.075)
}
