import SwiftUI

/// Each kind of gesture has its own color, so the screen is easy to scan.
enum GesturePalette {
    static func colors(_ kind: String?) -> (Color, Color) {
        switch kind {
        case "swipe":  return (Color(red: 1.00, green: 0.62, blue: 0.20), Color(red: 0.98, green: 0.40, blue: 0.22))
        case "pinch":  return (Color(red: 0.70, green: 0.45, blue: 1.00), Color(red: 0.50, green: 0.30, blue: 0.92))
        case "rotate": return (Color(red: 0.20, green: 0.82, blue: 0.78), Color(red: 0.05, green: 0.62, blue: 0.66))
        case "tap", "hold": return (Color(red: 1.00, green: 0.45, blue: 0.62), Color(red: 0.90, green: 0.25, blue: 0.50))
        case "edge", "corner", "slide": return (Color(red: 0.45, green: 0.85, blue: 0.40), Color(red: 0.20, green: 0.66, blue: 0.36))
        case "custom": return (Color(red: 0.98, green: 0.78, blue: 0.20), Color(red: 0.95, green: 0.55, blue: 0.10))
        default: return (Color.gray, Color.gray.opacity(0.8))
        }
    }

    static func color(_ kind: String?) -> Color { colors(kind).1 }

    static func gradient(_ kind: String?) -> LinearGradient {
        let c = colors(kind)
        return LinearGradient(colors: [c.0, c.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A trackpad where the fingers really move, looping: sliding, pinching, rotating, tapping.
/// Always drawn left-to-right, because "left" on the trackpad is the physical left in every language.
struct AnimatedTrackpad: View {
    let gesture: Gesture?
    var animate = true
    var ink: Color = Theme.current.ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if animate && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                    Canvas { ctx, size in draw(&ctx, size, time: tl.date.timeIntervalSinceReferenceDate) }
                }
            } else {
                Canvas { ctx, size in draw(&ctx, size, time: nil) }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, time: Double?) {
        let w = size.width, h = size.height
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        let pad = Path(roundedRect: rect, cornerRadius: min(w, h) * 0.16, style: .continuous)
        ctx.fill(pad, with: .color(ink.opacity(0.05)))
        ctx.stroke(pad, with: .color(ink.opacity(0.5)), lineWidth: 1.3)

        guard let g = gesture else { return }
        let period = 1.8
        // Still image: show the gesture half way, so the direction is clear
        let p = time.map { ($0.truncatingRemainder(dividingBy: period)) / period } ?? 0.55
        func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
        let m = time == nil ? 0.6 : ease((p - 0.12) / 0.55)
        let alpha = time == nil ? 1 : (p < 0.08 ? p / 0.08 : (p > 0.82 ? max(0, (1 - p) / 0.18) : 1))
        let c = CGPoint(x: w / 2, y: h / 2)
        let r = min(w, h) * 0.075
        let white = GraphicsContext.Shading.color(ink.opacity(alpha))

        func finger(_ pt: CGPoint, scale: CGFloat = 1) {
            let rr = r * scale
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: rr * 2, height: rr * 2)), with: white)
        }
        func trail(_ a: CGPoint, _ b: CGPoint) {
            var path = Path(); path.move(to: a); path.addLine(to: b)
            ctx.stroke(path, with: .color(ink.opacity(0.25 * alpha)), style: StrokeStyle(lineWidth: r * 1.2, lineCap: .round))
        }
        func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        func ripple(_ at: CGPoint, start: Double) {
            let t = (p - start) / 0.4
            guard time != nil, t > 0, t < 1 else { return }
            let rr = r * (1.5 + 3 * t)
            ctx.stroke(Path(ellipseIn: CGRect(x: at.x - rr, y: at.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(ink.opacity(0.7 * (1 - t))), lineWidth: 2)
        }
        let n = max(1, min(g.fingers, 4))

        switch g.kind {
        case "swipe":
            let d: CGPoint
            switch g.direction {
            case "left": d = CGPoint(x: -1, y: 0)
            case "right": d = CGPoint(x: 1, y: 0)
            case "up": d = CGPoint(x: 0, y: -1)
            default: d = CGPoint(x: 0, y: 1)
            }
            let span = (d.x != 0 ? w : h) * 0.26
            let gap = r * 2.7
            for i in 0..<n {
                let off = (CGFloat(i) - CGFloat(n - 1) / 2) * gap
                // Fingers side by side, across the direction of movement
                let base = CGPoint(x: c.x + d.y * off, y: c.y + d.x * off)
                let a = CGPoint(x: base.x - d.x * span, y: base.y - d.y * span)
                let b = CGPoint(x: base.x + d.x * span, y: base.y + d.y * span)
                let now = lerp(a, b, m)
                trail(a, now)
                finger(now)
            }
        case "pinch":
            let far = min(w, h) * 0.34, near = min(w, h) * 0.1
            let t = g.direction == "in" ? m : 1 - m
            let radius = far + (near - far) * t
            let count = max(2, n)
            for i in 0..<count {
                let ang = -Double.pi / 4 + Double(i) * 2 * Double.pi / Double(count)
                let dir = CGPoint(x: cos(ang), y: sin(ang))
                let start = g.direction == "in" ? far : near
                let a = CGPoint(x: c.x + dir.x * start, y: c.y + dir.y * start)
                let now = CGPoint(x: c.x + dir.x * radius, y: c.y + dir.y * radius)
                trail(a, now)
                finger(now)
            }
        case "rotate":
            let radius = min(w, h) * 0.26
            let sweep = (g.direction == "cw" ? 1.0 : -1.0) * .pi / 2 * m
            let count = max(2, n)
            for i in 0..<count {
                let a0 = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(count)
                var arc = Path()
                arc.addArc(center: c, radius: radius, startAngle: .radians(a0), endAngle: .radians(a0 + sweep), clockwise: sweep < 0)
                ctx.stroke(arc, with: .color(ink.opacity(0.25 * alpha)), style: StrokeStyle(lineWidth: r * 1.2, lineCap: .round))
                finger(CGPoint(x: c.x + radius * cos(a0 + sweep), y: c.y + radius * sin(a0 + sweep)))
            }
        case "tap", "hold":
            let gap = r * 2.8
            let press = g.kind == "tap" ? (p > 0.25 && p < 0.4 ? 0.8 : 1) : 1
            for i in 0..<n {
                let pt = CGPoint(x: c.x + (CGFloat(i) - CGFloat(n - 1) / 2) * gap, y: c.y)
                finger(pt, scale: press)
                if g.kind == "tap" { ripple(pt, start: 0.3) }
            }
            if g.kind == "hold" {
                var ring = Path()
                ring.addArc(center: c, radius: min(w, h) * 0.34, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * m), clockwise: false)
                ctx.stroke(ring, with: white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        case "edge":
            let inset = r * 1.6
            let a: CGPoint, b: CGPoint
            switch g.direction {
            case "left":  a = CGPoint(x: inset, y: c.y); b = CGPoint(x: w * 0.6, y: c.y)
            case "right": a = CGPoint(x: w - inset, y: c.y); b = CGPoint(x: w * 0.4, y: c.y)
            case "top":   a = CGPoint(x: c.x, y: inset); b = CGPoint(x: c.x, y: h * 0.65)
            default:      a = CGPoint(x: c.x, y: h - inset); b = CGPoint(x: c.x, y: h * 0.35)
            }
            let now = lerp(a, b, m)
            trail(a, now)
            finger(now)
        case "corner":
            let inset = r * 1.8
            let pt: CGPoint
            switch g.direction {
            case "tl": pt = CGPoint(x: inset, y: inset)
            case "tr": pt = CGPoint(x: w - inset, y: inset)
            case "bl": pt = CGPoint(x: inset, y: h - inset)
            default:   pt = CGPoint(x: w - inset, y: h - inset)
            }
            finger(pt)
            ripple(pt, start: 0.3)
        case "slide":
            let i = r * 1.6
            let a: CGPoint, b: CGPoint
            switch g.direction {
            case "rup":    a = CGPoint(x: w - i, y: h * 0.8); b = CGPoint(x: w - i, y: h * 0.2)
            case "rdown":  a = CGPoint(x: w - i, y: h * 0.2); b = CGPoint(x: w - i, y: h * 0.8)
            case "lup":    a = CGPoint(x: i, y: h * 0.8); b = CGPoint(x: i, y: h * 0.2)
            case "ldown":  a = CGPoint(x: i, y: h * 0.2); b = CGPoint(x: i, y: h * 0.8)
            case "tleft":  a = CGPoint(x: w * 0.8, y: i); b = CGPoint(x: w * 0.2, y: i)
            case "tright": a = CGPoint(x: w * 0.2, y: i); b = CGPoint(x: w * 0.8, y: i)
            case "bleft":  a = CGPoint(x: w * 0.8, y: h - i); b = CGPoint(x: w * 0.2, y: h - i)
            default:       a = CGPoint(x: w * 0.2, y: h - i); b = CGPoint(x: w * 0.8, y: h - i)
            }
            let now = lerp(a, b, m)
            trail(a, now)
            finger(now)
        default:
            // A custom gesture: a drawn squiggle that grows
            var path = Path()
            let steps = 40
            let shown = max(1, Int(Double(steps) * m))
            var last = CGPoint.zero
            for k in 0...shown {
                let t = Double(k) / Double(steps)
                let pt = CGPoint(x: w * (0.2 + 0.6 * t), y: c.y + sin(t * .pi * 3) * h * 0.22)
                if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                last = pt
            }
            ctx.stroke(path, with: .color(ink.opacity(0.4 * alpha)), style: StrokeStyle(lineWidth: r * 1.1, lineCap: .round, lineJoin: .round))
            finger(last)
        }
    }
}

/// One gesture as a card: the moving trackpad on top, and what it does below.
/// The card leans a little toward the mouse pointer.
struct GestureCard: View {
    let gesture: Gesture?
    let gestureTitle: String
    let action: GestureAction
    var warning: String?
    var menuHint: String?
    let edit: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    @State private var tilt = CGSize.zero
    @State private var size = CGSize(width: 180, height: 160)
    private let theme = Theme.current

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            AnimatedTrackpad(gesture: gesture)
                .frame(width: 78, height: 52)
                .offset(x: tilt.width * 5, y: tilt.height * 5)   // the fingers drift with the pointer
                .frame(maxWidth: .infinity)
                .padding(.top, 22)
                .padding(.bottom, 18)

            Rectangle().fill(theme.cardStroke.opacity(0.7)).frame(height: 0.5)
                .padding(.horizontal, 14)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if action.kind == .menu {
                        Image(systemName: "filemenu.and.selection").font(.caption).foregroundStyle(.secondary)
                            .help(menuHint ?? "")
                    } else if let key = action.mediaKey {
                        Image(systemName: key.symbol).font(.caption).foregroundStyle(.secondary)
                    }
                    ActionTitle(text: action.title)
                    Spacer(minLength: 0)
                    if let warning {
                        Image(systemName: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(theme.accent)
                            .help(L("macOS also uses this gesture: \(warning)", "המחווה הזו משמשת גם את macOS: \(warning)"))
                    }
                }
                Text(gestureTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.horizontal, 14)
            .padding(.top, 11)
            .padding(.bottom, 13)
        }
        .background(theme.cardBg)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.cardStroke.opacity(hovering ? 1 : 0.8), lineWidth: 0.75))
        .shadow(color: theme.ink.opacity(hovering ? 0.16 : 0.05), radius: hovering ? 16 : 4, y: hovering ? 9 : 2)
        .rotation3DEffect(.degrees(Double(-tilt.height) * 7), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        .rotation3DEffect(.degrees(Double(tilt.width) * 7), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: tilt)
        .animation(.easeOut(duration: 0.2), value: hovering)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { size = geo.size }
                .onChange(of: geo.size) { _, s in size = s }
        })
        .overlay(alignment: .topLeading) {
            if hovering {
                Button(action: delete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 20, height: 20)
                        .background(theme.cardBg, in: Circle())
                        .overlay(Circle().strokeBorder(theme.cardStroke, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .padding(11)
                .help(L("Delete", "מחק"))
                .accessibilityLabel(L("Delete", "מחק"))
                .transition(.opacity)
            }
        }
        .contentShape(shape)
        .onTapGesture(perform: edit)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p):
                hovering = true
                tilt = CGSize(width: max(-0.5, min(0.5, p.x / max(size.width, 1) - 0.5)),
                              height: max(-0.5, min(0.5, p.y / max(size.height, 1) - 0.5)))
            case .ended:
                hovering = false
                tilt = .zero
            }
        }
        .contextMenu {
            Button(L("Edit", "ערוך"), systemImage: "pencil", action: edit)
            Button(L("Delete", "מחק"), systemImage: "trash", role: .destructive, action: delete)
        }
        .help(L("Click to edit", "לחץ לעריכה"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(gestureTitle), \(action.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, edit)
        .accessibilityAction(named: L("Delete", "מחק"), delete)
    }
}

/// The last card in the grid: a quiet empty card inviting a new gesture.
struct AddGestureCard: View {
    let add: () -> Void
    @State private var hovering = false
    private let theme = Theme.current

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: add) {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                Text(L("New Gesture", "מחווה חדשה")).font(.callout.weight(.medium))
            }
            .foregroundStyle(hovering ? theme.accent : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 150)
            .background(theme.cardBg.opacity(hovering ? 0.7 : 0.35), in: shape)
            .overlay(shape.strokeBorder(theme.cardStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// An action's name. A bare keyboard shortcut (like ⌘Q) is drawn as small keys instead of symbols.
struct ActionTitle: View {
    let text: String
    private let theme = Theme.current

    private var keys: [String]? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 6 else { return nil }
        let mods: Set<Character> = ["⌘", "⇧", "⌥", "⌃", "^"]
        guard t.contains(where: { mods.contains($0) }),
              t.allSatisfy({ mods.contains($0) || $0.isUppercase || $0.isNumber || "[]\\-=,./;'←→↑↓⎋⇥↩⌫".contains($0) })
        else { return nil }
        return t.map { $0 == "^" ? "⌃" : String($0) }
    }

    var body: some View {
        if let keys {
            HStack(spacing: 3) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                    Text(k)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .frame(minWidth: 20, minHeight: 20)
                        .padding(.horizontal, 2)
                        .background(theme.glyphBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(theme.cardStroke, lineWidth: 0.75))
                        .shadow(color: theme.ink.opacity(0.12), radius: 0, y: 1)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel(text)
        } else {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
        }
    }
}
