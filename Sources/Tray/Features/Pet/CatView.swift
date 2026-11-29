import SwiftUI

/// Vector cat drawn on a 40×30 canvas. Poses follow `PetState`.
struct CatView: View {
    let state: PetState

    private let fur = Color(white: 0.88)
    private let shade = Color(white: 0.62)
    private let ink = Color(white: 0.12)
    private let pink = Color(red: 1.0, green: 0.62, blue: 0.7)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                var ctx = context
                ctx.scaleBy(x: size.width / 40, y: size.height / 30)
                switch state {
                case .sleeping: drawSleeping(&ctx, t)
                case .music: drawMusic(&ctx, t)
                case .focusing: drawFocusing(&ctx, t)
                case .celebrating: drawCelebrating(&ctx, t)
                }
            }
        }
    }

    // MARK: Poses

    /// Curled up, breathing, with floating "z"s.
    private func drawSleeping(_ ctx: inout GraphicsContext, _ t: Double) {
        let breath = 1 + 0.05 * sin(t * 1.8)

        // Tail wrapped around the body
        var tail = Path()
        tail.move(to: CGPoint(x: 31, y: 23))
        tail.addQuadCurve(to: CGPoint(x: 15, y: 28.2), control: CGPoint(x: 30, y: 29.5))
        ctx.stroke(tail, with: .color(shade), style: StrokeStyle(lineWidth: 3, lineCap: .round))

        // Body (scaled from the ground line to "breathe")
        var body = ctx
        body.translateBy(x: 0, y: 28)
        body.scaleBy(x: 1, y: breath)
        body.translateBy(x: 0, y: -28)
        body.fill(Path(ellipseIn: CGRect(x: 7, y: 15, width: 26, height: 13.5)), with: .color(fur))

        // Head tucked on the front paws
        ctx.fill(Path(ellipseIn: CGRect(x: 5.5, y: 17, width: 12, height: 10.5)), with: .color(fur))
        ctx.fill(triangle((7, 19.2), (7.8, 14.2), (11.2, 17.6)), with: .color(fur))
        ctx.fill(triangle((11.8, 17.6), (15.2, 14.2), (16, 19.2)), with: .color(fur))
        ctx.fill(triangle((8.4, 18.6), (8.6, 15.8), (10.4, 17.8)), with: .color(pink.opacity(0.7)))

        // Closed eyes
        for x in [8.6, 13.4] {
            var eye = Path()
            eye.move(to: CGPoint(x: x - 1.4, y: 22.2))
            eye.addQuadCurve(to: CGPoint(x: x + 1.4, y: 22.2), control: CGPoint(x: x, y: 23.6))
            ctx.stroke(eye, with: .color(ink), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
        }

        // Zzz
        for i in 0..<3 {
            let phase = (t * 0.45 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let text = Text("z").font(.system(size: 5 + CGFloat(i) * 1.2, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(1 - phase))
            ctx.draw(text, at: CGPoint(x: 23 + phase * 9, y: 13 - phase * 10))
        }
    }

    /// Sitting upright, head bobbing to the beat.
    private func drawMusic(_ ctx: inout GraphicsContext, _ t: Double) {
        let beat = t * 2 * .pi * 1.7
        drawTail(&ctx, sway: sin(t * 3) * 3)
        drawSittingBody(&ctx, lift: 0)

        var head = ctx
        head.translateBy(x: 20, y: 11.5 + abs(sin(beat)) * 1.4)
        head.rotate(by: .degrees(8 * sin(beat)))
        drawHead(&head, mood: .content)

        for i in 0..<2 {
            let phase = (t * 0.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let note = Text("♪").font(.system(size: 7, weight: .bold)).foregroundColor(.pink.opacity(1 - phase))
            ctx.draw(note, at: CGPoint(x: 31 + Double(i) * 4, y: 12 - phase * 9))
        }
    }

    /// Wide awake behind a laptop, brows furrowed, locked in on the task.
    private func drawFocusing(_ ctx: inout GraphicsContext, _ t: Double) {
        drawTail(&ctx, sway: sin(t * 1.4) * 1.5)
        drawSittingBody(&ctx, lift: 0)

        // Head, barely moving — a tiny "typing" tremor.
        var head = ctx
        head.translateBy(x: 20, y: 11.5 + sin(t * 9) * 0.25)
        drawHead(&head, mood: .focused)

        // Laptop lid facing us, with a softly pulsing logo.
        let lid = Path(roundedRect: CGRect(x: 10, y: 17.5, width: 20, height: 10), cornerRadius: 1.4)
        ctx.fill(lid, with: .color(Color(white: 0.32)))
        ctx.stroke(lid, with: .color(Color(white: 0.5)), lineWidth: 0.5)
        let glow = 0.55 + 0.35 * sin(t * 2.2)
        ctx.fill(Path(ellipseIn: CGRect(x: 18.2, y: 21, width: 3.6, height: 3.6)), with: .color(.white.opacity(glow)))
        ctx.fill(Path(roundedRect: CGRect(x: 8.5, y: 27, width: 23, height: 1.6), cornerRadius: 0.8),
                 with: .color(Color(white: 0.42)))

        // Little concentration sparks.
        let spark = (t * 0.7).truncatingRemainder(dividingBy: 1)
        ctx.draw(Text("•").font(.system(size: 5, weight: .bold)).foregroundColor(.red.opacity(1 - spark)),
                 at: CGPoint(x: 31 + spark * 3, y: 8 - spark * 4))
    }

    /// Jumping with raised paws and sparkles.
    private func drawCelebrating(_ ctx: inout GraphicsContext, _ t: Double) {
        let jump = abs(sin(t * 2 * .pi * 1.6)) * 7
        var jumping = ctx
        jumping.translateBy(x: 0, y: -jump)

        drawTail(&jumping, sway: sin(t * 9) * 4)

        // Raised paws
        let wave = sin(t * 14) * 1.2
        for (shoulder, hand) in [((15.0, 19.5), (10.5, 11.5 + wave)), ((25.0, 19.5), (29.5, 11.5 - wave))] {
            var arm = Path()
            arm.move(to: CGPoint(x: shoulder.0, y: shoulder.1))
            arm.addLine(to: CGPoint(x: hand.0, y: hand.1))
            jumping.stroke(arm, with: .color(fur), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }
        drawSittingBody(&jumping, lift: 0)

        var head = jumping
        head.translateBy(x: 20, y: 11.5)
        drawHead(&head, mood: .cheering)

        for i in 0..<4 {
            let phase = (t * 1.1 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
            let angle = Double(i) * .pi / 2 + .pi / 4
            let radius = 12 + phase * 5
            let star = Text("✦").font(.system(size: 6 + (1 - phase) * 3)).foregroundColor(.yellow.opacity(1 - phase))
            ctx.draw(star, at: CGPoint(x: 20 + cos(angle) * radius * 1.3, y: 14 + sin(angle) * radius * 0.7))
        }
    }

    // MARK: Parts

    private enum Mood { case content, cheering, focused }

    private func drawTail(_ ctx: inout GraphicsContext, sway: Double) {
        var tail = Path()
        tail.move(to: CGPoint(x: 27, y: 26))
        tail.addQuadCurve(to: CGPoint(x: 35 + sway, y: 16), control: CGPoint(x: 36, y: 27))
        ctx.stroke(tail, with: .color(shade), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func drawSittingBody(_ ctx: inout GraphicsContext, lift: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: 12, y: 15 - lift, width: 16, height: 14)), with: .color(fur))
        ctx.fill(Path(ellipseIn: CGRect(x: 14.5, y: 24, width: 4.2, height: 4)), with: .color(shade))
        ctx.fill(Path(ellipseIn: CGRect(x: 21.3, y: 24, width: 4.2, height: 4)), with: .color(shade))
    }

    /// Head centered on the context origin.
    private func drawHead(_ ctx: inout GraphicsContext, mood: Mood) {
        ctx.fill(triangle((-6.6, -2.8), (-5.8, -9.4), (-1.6, -5.6)), with: .color(fur))
        ctx.fill(triangle((1.6, -5.6), (5.8, -9.4), (6.6, -2.8)), with: .color(fur))
        ctx.fill(triangle((-5.2, -4.4), (-4.9, -7.4), (-2.9, -5.4)), with: .color(pink.opacity(0.75)))
        ctx.fill(triangle((2.9, -5.4), (4.9, -7.4), (5.2, -4.4)), with: .color(pink.opacity(0.75)))
        ctx.fill(Path(ellipseIn: CGRect(x: -7.2, y: -6.2, width: 14.4, height: 12.4)), with: .color(fur))

        switch mood {
        case .content:
            for x in [-3.0, 3.0] {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.1, y: -1.6, width: 2.2, height: 2.6)), with: .color(ink))
            }
        case .focused:
            for x in [-3.0, 3.0] {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: -1.0, width: 2.4, height: 2.0)), with: .color(ink))
                // Furrowed brow slanting toward the nose.
                var brow = Path()
                brow.move(to: CGPoint(x: x + (x < 0 ? -2.0 : 2.0), y: -3.6))
                brow.addLine(to: CGPoint(x: x + (x < 0 ? 1.6 : -1.6), y: -2.2))
                ctx.stroke(brow, with: .color(ink), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            }
        case .cheering:
            for x in [-3.0, 3.0] {
                var eye = Path()
                eye.move(to: CGPoint(x: x - 1.6, y: 0.4))
                eye.addQuadCurve(to: CGPoint(x: x + 1.6, y: 0.4), control: CGPoint(x: x, y: -2.4))
                ctx.stroke(eye, with: .color(ink), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: -1.4, y: 2.9, width: 2.8, height: 2.4)), with: .color(pink))
        }
        ctx.fill(triangle((-0.9, 1.6), (0.9, 1.6), (0, 2.6)), with: .color(pink))

        var whiskers = Path()
        for dy in [0.4, 2.0] {
            whiskers.move(to: CGPoint(x: -4.2, y: 2 + dy * 0.3)); whiskers.addLine(to: CGPoint(x: -8.4, y: dy))
            whiskers.move(to: CGPoint(x: 4.2, y: 2 + dy * 0.3)); whiskers.addLine(to: CGPoint(x: 8.4, y: dy))
        }
        ctx.stroke(whiskers, with: .color(.white.opacity(0.45)), lineWidth: 0.4)
    }

    private func triangle(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: a.0, y: a.1))
        p.addLine(to: CGPoint(x: b.0, y: b.1))
        p.addLine(to: CGPoint(x: c.0, y: c.1))
        p.closeSubpath()
        return p
    }
}
