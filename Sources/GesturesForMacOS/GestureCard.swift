import SwiftUI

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

/// One gesture as a card: the trackpad on top, and what it does below.
/// The fingers move while the pointer is over the card, drifting a little toward it, and the card lifts.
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
    @State private var confirmDelete = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let theme = Theme.current

    var body: some View {
        Button(action: edit) {
            VStack(alignment: .leading, spacing: 0) {
                AnimatedTrackpad(gesture: gesture, animate: hovering)
                    .frame(width: 78, height: 52)
                    .offset(x: tilt.width * 4, y: tilt.height * 4)   // the fingers drift with the pointer
                    .frame(maxWidth: .infinity)
                    // Room above the trackpad for the "Also macOS" tag (top 7 + about 19 high), so it never covers the drawing
                    .padding(.top, 30)
                    .padding(.bottom, 12)

                Rectangle().fill(theme.cardStroke.opacity(0.7)).frame(height: 0.5)
                    .padding(.horizontal, 14)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if !action.isRunnable {
                            // Saved by a newer version of the app: kept as is, but never performed here
                            Image(systemName: "arrow.down.circle").font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(Self.newerVersionText)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(2)
                        } else if action.kind == .menu {
                            Image(systemName: "filemenu.and.selection").font(.system(size: 11)).foregroundStyle(.secondary)
                                .help(menuHint ?? "")
                        } else if let key = action.mediaKey {
                            Image(systemName: key.symbol).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        if action.isRunnable {
                            ActionTitle(text: action.title)
                            if ActionTitle.keys(in: action.title) != nil {
                                Text(L("Shortcut", "קיצור")).font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    Text(gestureTitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .padding(.bottom, 13)
            }
            .card(hovering: hovering)
            .overlay(alignment: .topTrailing) {
                if let warning {
                    SystemConflictTag(detail: warning)
                        .padding(7)
                }
            }
        }
        .buttonStyle(.plain)
        .offset(y: hovering && !reduceMotion ? -2 : 0)   // the card lifts a little under the pointer
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75), value: tilt)
        .animation(.easeOut(duration: 0.2), value: hovering)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .overlay(alignment: .topLeading) {
            if hovering {
                Button { confirmDelete = true } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 20, height: 20)
                        .background(theme.cardBg, in: Circle())
                        .overlay(Circle().strokeBorder(theme.cardStroke, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .padding(10)
                .help(L("Delete", "מחק"))
                .accessibilityLabel(L("Delete", "מחק"))
                .transition(.opacity)
            }
        }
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
            Button(L("Delete", "מחק"), systemImage: "trash", role: .destructive) { confirmDelete = true }
        }
        // The Delete key deletes the card that has keyboard focus (Full Keyboard Access), after the same confirmation
        .onDeleteCommand { confirmDelete = true }
        .confirmationDialog(L("Delete this gesture?", "למחוק את המחווה הזו?"), isPresented: $confirmDelete) {
            Button(L("Delete", "מחק"), role: .destructive, action: delete)
        } message: {
            Text("\(gestureTitle): \(actionText)")
        }
        .help(L("Click to edit", "לחץ לעריכה"))
        .accessibilityLabel(warning.map { _ in L("\(gestureTitle), \(actionText). macOS also uses this gesture.", "\(gestureTitle), \(actionText). גם macOS משתמשת במחווה הזו.") }
                            ?? "\(gestureTitle), \(actionText)")
        .accessibilityAction(named: L("Delete", "מחק")) { confirmDelete = true }
    }

    static var newerVersionText: String { L("Needs a newer version", "דורשת גרסה חדשה יותר") }

    /// What the action does, in words (an action from a newer version has no usable title here)
    private var actionText: String { action.isRunnable ? action.title : Self.newerVersionText }
}

/// A small tag on a gesture that macOS itself also uses (from SystemGestures.conflict).
/// The same tag on the main screen and in the gesture picker.
struct SystemConflictTag: View {
    let detail: String
    private let theme = Theme.current

    var body: some View {
        Text(L("Also macOS", "גם macOS"))
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(theme.accentText)   // 5.12:1 on the tag in the warm look, see Theme.accentText
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(theme.accent.opacity(0.1), in: Capsule())
            .help(L("macOS also uses this gesture: \(detail)", "המחווה הזו משמשת גם את macOS: \(detail)"))
    }
}

/// The last card in the grid: a quiet empty card inviting a new gesture.
struct AddGestureCard: View {
    let add: () -> Void
    @State private var hovering = false
    private let theme = Theme.current

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: add) {
            VStack(spacing: 9) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(hovering ? Color.white : theme.accent)
                    .frame(width: 34, height: 34)
                    .background(hovering ? theme.accent : theme.accent.opacity(0.1), in: Circle())
                Text(L("New Gesture", "מחווה חדשה"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hovering ? theme.accentText : theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 168, maxHeight: .infinity)
            .background(theme.cardBg.opacity(hovering ? 0.8 : 0.4), in: shape)
            .overlay(shape.strokeBorder(theme.cardStroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// Keyboard keys drawn as small caps, always left to right, so ⇧⌘[ never turns into ]⌘⇧.
/// Drawn on a canvas: a row of views gets mirrored in a right-to-left window, a canvas does not.
struct KeyCaps: View {
    let keys: [String]
    var size: CGFloat = 11.5
    private let theme = Theme.current

    init(_ text: String, size: CGFloat = 11.5) {
        self.keys = Self.split(text)
        self.size = size
    }

    /// One cap per modifier, and one cap for the key itself, so F12 or Space stay a single key
    static func split(_ text: String) -> [String] {
        let mods: Set<Character> = ["⌘", "⇧", "⌥", "⌃"]
        var caps: [String] = []
        var key = ""
        for c in text.filter({ !$0.isWhitespace }).map({ $0 == "^" ? "⌃" : $0 }) {
            if mods.contains(c) {
                if !key.isEmpty { caps.append(key); key = "" }
                caps.append(String(c))
            } else {
                key.append(c)
            }
        }
        if !key.isEmpty { caps.append(key) }
        return caps
    }

    private var font: NSFont { NSFont.systemFont(ofSize: size, weight: .medium) }
    private var capHeight: CGFloat { (size * 1.75).rounded() }
    private let gap: CGFloat = 3

    private var widths: [CGFloat] {
        keys.map { max(capHeight, ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 9) }
    }

    var body: some View {
        let widths = widths
        let total = widths.reduce(0, +) + gap * CGFloat(max(keys.count - 1, 0))
        Canvas { ctx, _ in
            var x: CGFloat = 0
            for (k, w) in zip(keys, widths) {
                let rect = CGRect(x: x, y: 0, width: w, height: capHeight)
                let shape = Path(roundedRect: rect, cornerRadius: 5, style: .continuous)
                ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 1), cornerRadius: 5, style: .continuous),
                         with: .color(theme.ink.opacity(0.12)))
                ctx.fill(shape, with: .color(theme.glyphBg))
                ctx.stroke(Path(roundedRect: rect.insetBy(dx: 0.375, dy: 0.375), cornerRadius: 5, style: .continuous),
                           with: .color(theme.cardStroke), lineWidth: 0.75)
                ctx.draw(Text(verbatim: "\u{200E}" + k)
                            .font(.system(size: size, weight: .medium, design: .rounded))
                            .foregroundColor(theme.text),
                         at: CGPoint(x: rect.midX, y: rect.midY))
                x += w + gap
            }
        }
        .frame(width: total, height: capHeight + 1)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(keys.joined())
    }
}

/// An action's name. A bare keyboard shortcut (like ⌘Q) is drawn as small keys instead of symbols.
struct ActionTitle: View {
    let text: String

    static func keys(in text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 12 else { return nil }
        // Modifier caps first, then exactly one key: a single symbol, an F-key or Space (⌘1, F5, ⌘Space, ⌃⌥⇧⌘F12)
        let caps = KeyCaps.split(t)
        let mods: Set<String> = ["⌘", "⇧", "⌥", "⌃"]
        guard let key = caps.last, !mods.contains(key), caps.dropLast().allSatisfy({ mods.contains($0) }) else { return nil }
        let isFKey = key.count <= 3 && key.first == "F" && key.count > 1 && key.dropFirst().allSatisfy(\.isNumber)
        let isSpace = key == "Space" || key == "רווח"
        let isSymbol = key.count == 1 && key.allSatisfy({
            $0.isUppercase || $0.isNumber || "[]\\-=,./;'`←→↑↓⎋⇥↩⌤⌫⌦⌧↖↘⇞⇟".contains($0)
        })
        // A bare letter or digit is a normal word, not a shortcut. A bare F-key or symbol key is a shortcut.
        guard isFKey || isSpace || isSymbol else { return nil }
        if caps.count == 1, !(isFKey || (isSymbol && !key.first!.isLetter && !key.first!.isNumber)) { return nil }
        return t
    }

    var body: some View {
        if let keys = Self.keys(in: text) {
            KeyCaps(keys)
        } else {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
        }
    }
}

/// One action to choose, as a small card like the gesture cards on the main screen.
struct ActionCard: View {
    var symbol: String?
    let title: String
    var detail = ""
    var keys = ""
    var height: CGFloat = 96
    let selected: Bool
    let pick: () -> Void
    @State private var hovering = false
    private let theme = Theme.current

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(selected ? theme.accent : theme.ink)
                            .frame(width: 26, height: 26)
                            .background(selected ? theme.accent.opacity(0.12) : theme.glyphBg,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        titleView
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(theme.accent)
                        .opacity(selected ? 1 : 0)
                }
                if symbol != nil { titleView }
                Spacer(minLength: 0)
                if !keys.isEmpty { KeyCaps(keys, size: 10.5) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
            .card(selected: selected, hovering: hovering && !selected, radius: 12)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(detail.isEmpty ? title : "\(title): \(detail)")
        .accessibilityLabel(detail.isEmpty ? title : "\(title), \(detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var titleView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}
