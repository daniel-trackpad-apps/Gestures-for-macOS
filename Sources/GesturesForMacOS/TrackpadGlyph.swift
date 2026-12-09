import SwiftUI

/// A small drawing of a trackpad showing the gesture: how many fingers, and which way they move.
/// Always drawn left-to-right, because "left" on the trackpad is the physical left side in every language.
struct TrackpadGlyph: View {
    let gesture: Gesture?
    var width: CGFloat = 40

    var body: some View {
        let h = width * 0.76
        ZStack {
            if let g = gesture, g.kind == "custom" {
                pad
                Image(systemName: "scribble")
                    .font(.system(size: width * 0.42, weight: .semibold))
                    .foregroundStyle(GesturePalette.color("custom"))
            } else {
                Canvas { ctx, size in draw(&ctx, size) }
            }
        }
        .frame(width: width, height: h)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private var pad: some View {
        RoundedRectangle(cornerRadius: width * 0.14, style: .continuous)
            .strokeBorder(.secondary.opacity(0.6), lineWidth: 1)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
        let r = size.width * 0.14
        ctx.stroke(Path(roundedRect: rect, cornerRadius: r, style: .continuous),
                   with: .color(.secondary.opacity(0.6)), lineWidth: 1)

        guard let g = gesture else { return }
        let ink = GraphicsContext.Shading.color(GesturePalette.color(g.kind))
        let w = size.width, h = size.height
        let c = CGPoint(x: w / 2, y: h / 2)
        let dot = w * 0.075
        let line = max(1.2, w * 0.042)

        func column(_ n: Int, at center: CGPoint) {
            let count = max(1, min(n, 4))
            let step = h * (count > 3 ? 0.17 : 0.2)
            let total = step * CGFloat(count - 1)
            for i in 0..<count {
                let p = CGPoint(x: center.x, y: center.y - total / 2 + step * CGFloat(i))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)), with: ink)
            }
        }
        func dots(_ n: Int, at center: CGPoint, spread: CGFloat = w * 0.17) {
            let count = max(1, min(n, 4))
            let total = spread * CGFloat(count - 1)
            for i in 0..<count {
                let x = center.x - total / 2 + spread * CGFloat(i)
                // A slight arc, like fingertips
                let lift = (count > 2 && (i == 0 || i == count - 1)) ? h * 0.06 : 0
                let p = CGPoint(x: x, y: center.y + lift)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)), with: ink)
            }
        }
        func arrow(from a: CGPoint, to b: CGPoint) {
            var p = Path()
            p.move(to: a); p.addLine(to: b)
            let ang = atan2(b.y - a.y, b.x - a.x)
            let head = w * 0.1
            p.move(to: CGPoint(x: b.x - head * cos(ang - .pi / 5), y: b.y - head * sin(ang - .pi / 5)))
            p.addLine(to: b)
            p.addLine(to: CGPoint(x: b.x - head * cos(ang + .pi / 5), y: b.y - head * sin(ang + .pi / 5)))
            ctx.stroke(p, with: ink, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        }

        switch g.kind {
        case "swipe":
            let len = w * 0.26
            switch g.direction {
            case "left":
                column(g.fingers, at: CGPoint(x: c.x + w * 0.2, y: c.y))
                arrow(from: CGPoint(x: c.x + w * 0.02, y: c.y), to: CGPoint(x: c.x + w * 0.02 - len, y: c.y))
            case "right":
                column(g.fingers, at: CGPoint(x: c.x - w * 0.2, y: c.y))
                arrow(from: CGPoint(x: c.x - w * 0.02, y: c.y), to: CGPoint(x: c.x - w * 0.02 + len, y: c.y))
            case "up":
                dots(g.fingers, at: CGPoint(x: c.x, y: c.y + h * 0.18))
                arrow(from: CGPoint(x: c.x, y: c.y + h * 0.02), to: CGPoint(x: c.x, y: h * 0.14))
            default:
                dots(g.fingers, at: CGPoint(x: c.x, y: c.y - h * 0.2))
                arrow(from: CGPoint(x: c.x, y: c.y - h * 0.02), to: CGPoint(x: c.x, y: h * 0.86))
            }
        case "pinch":
            // Two fingertips on a diagonal, moving toward each other (in) or apart (out)
            let far = CGSize(width: w * 0.3, height: h * 0.27)
            let near = CGSize(width: w * 0.08, height: h * 0.07)
            for s: CGFloat in [-1, 1] {
                let outer = CGPoint(x: c.x + s * far.width, y: c.y + s * far.height)
                let inner = CGPoint(x: c.x + s * near.width, y: c.y + s * near.height)
                let finger = g.direction == "in" ? outer : inner
                ctx.fill(Path(ellipseIn: CGRect(x: finger.x - dot, y: finger.y - dot, width: dot * 2, height: dot * 2)), with: ink)
                if g.direction == "in" {
                    arrow(from: CGPoint(x: outer.x - s * w * 0.08, y: outer.y - s * h * 0.07), to: CGPoint(x: c.x + s * w * 0.05, y: c.y + s * h * 0.045))
                } else {
                    arrow(from: CGPoint(x: inner.x + s * w * 0.08, y: inner.y + s * h * 0.07), to: CGPoint(x: outer.x, y: outer.y))
                }
            }
        case "rotate":
            dots(g.fingers, at: c, spread: w * 0.12)
            var arc = Path()
            let cw = g.direction == "cw"
            arc.addArc(center: c, radius: h * 0.34, startAngle: .degrees(cw ? 200 : 340), endAngle: .degrees(cw ? 320 : 220), clockwise: !cw)
            ctx.stroke(arc, with: ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
            let endAng = cw ? 320.0 : 220.0
            let end = CGPoint(x: c.x + h * 0.34 * cos(endAng * .pi / 180), y: c.y + h * 0.34 * sin(endAng * .pi / 180))
            let tangent = (endAng + (cw ? 90 : -90)) * .pi / 180
            arrow(from: CGPoint(x: end.x - cos(tangent) * 0.5, y: end.y - sin(tangent) * 0.5), to: end)
        case "tap":
            dots(g.fingers, at: c)
            let ring = Path(roundedRect: CGRect(x: c.x - w * 0.34, y: c.y - h * 0.26, width: w * 0.68, height: h * 0.52),
                            cornerRadius: h * 0.26)
            ctx.stroke(ring, with: ink, style: StrokeStyle(lineWidth: 0.9))
        case "hold":
            dots(g.fingers, at: c)
            let ring = Path(roundedRect: CGRect(x: c.x - w * 0.36, y: c.y - h * 0.3, width: w * 0.72, height: h * 0.6),
                            cornerRadius: h * 0.3)
            ctx.stroke(ring, with: ink, style: StrokeStyle(lineWidth: 0.9, dash: [2, 2]))
        case "edge":
            let inset = w * 0.1
            var bar = Path()
            switch g.direction {
            case "left":
                bar.move(to: CGPoint(x: inset, y: h * 0.25)); bar.addLine(to: CGPoint(x: inset, y: h * 0.75))
                arrow(from: CGPoint(x: inset + w * 0.1, y: c.y), to: CGPoint(x: c.x + w * 0.12, y: c.y))
            case "right":
                bar.move(to: CGPoint(x: w - inset, y: h * 0.25)); bar.addLine(to: CGPoint(x: w - inset, y: h * 0.75))
                arrow(from: CGPoint(x: w - inset - w * 0.1, y: c.y), to: CGPoint(x: c.x - w * 0.12, y: c.y))
            case "top":
                bar.move(to: CGPoint(x: w * 0.25, y: inset)); bar.addLine(to: CGPoint(x: w * 0.75, y: inset))
                arrow(from: CGPoint(x: c.x, y: inset + h * 0.12), to: CGPoint(x: c.x, y: h * 0.72))
            default:
                bar.move(to: CGPoint(x: w * 0.25, y: h - inset)); bar.addLine(to: CGPoint(x: w * 0.75, y: h - inset))
                arrow(from: CGPoint(x: c.x, y: h - inset - h * 0.12), to: CGPoint(x: c.x, y: h * 0.28))
            }
            ctx.stroke(bar, with: ink, style: StrokeStyle(lineWidth: line * 1.4, lineCap: .round))
        case "corner":
            let m = w * 0.17
            let p: CGPoint
            switch g.direction {
            case "tl": p = CGPoint(x: m, y: m * 0.8)
            case "tr": p = CGPoint(x: w - m, y: m * 0.8)
            case "bl": p = CGPoint(x: m, y: h - m * 0.8)
            default:   p = CGPoint(x: w - m, y: h - m * 0.8)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot * 1.2, y: p.y - dot * 1.2, width: dot * 2.4, height: dot * 2.4)), with: ink)
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - dot * 2.3, y: p.y - dot * 2.3, width: dot * 4.6, height: dot * 4.6)),
                       with: ink, style: StrokeStyle(lineWidth: 0.8))
        case "slide":
            let inset = w * 0.1
            let d = g.direction
            let a: CGPoint, b: CGPoint
            switch d {
            case "rup":    a = CGPoint(x: w - inset, y: h * 0.78); b = CGPoint(x: w - inset, y: h * 0.22)
            case "rdown":  a = CGPoint(x: w - inset, y: h * 0.22); b = CGPoint(x: w - inset, y: h * 0.78)
            case "lup":    a = CGPoint(x: inset, y: h * 0.78); b = CGPoint(x: inset, y: h * 0.22)
            case "ldown":  a = CGPoint(x: inset, y: h * 0.22); b = CGPoint(x: inset, y: h * 0.78)
            case "tleft":  a = CGPoint(x: w * 0.78, y: inset); b = CGPoint(x: w * 0.22, y: inset)
            case "tright": a = CGPoint(x: w * 0.22, y: inset); b = CGPoint(x: w * 0.78, y: inset)
            case "bleft":  a = CGPoint(x: w * 0.78, y: h - inset); b = CGPoint(x: w * 0.22, y: h - inset)
            default:       a = CGPoint(x: w * 0.22, y: h - inset); b = CGPoint(x: w * 0.78, y: h - inset)
            }
            arrow(from: a, to: b)
        default:
            dots(g.fingers, at: c)
        }
    }
}

extension View {
    /// A quiet tile: light background, accent outline when selected. Lighter than a glass card,
    /// so a grid of many options does not look heavy.
    func softTile(selected: Bool, radius: CGFloat = 10) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(selected ? AnyShapeStyle(Color.appTint.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.55)), in: shape)
            .overlay(shape.strokeBorder(selected ? Color.appTint.opacity(0.8) : .clear, lineWidth: 1.2))
            .contentShape(shape)
    }
}

extension View {
    /// A white box like the groups in System Settings, for a section of a form.
    func formBox(radius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
    }
}
