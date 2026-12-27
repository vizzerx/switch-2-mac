import Switch2Core
import SwiftUI

/// An outline of the controller that lights up whatever is pressed.
struct ControllerDiagram: View {
    @Environment(LiveInput.self) private var live

    var body: some View {
        let active = live.active
        let axes = live.axes
        Canvas { context, size in
            let scale = size.width / Artwork.size.width
            context.scaleBy(x: scale, y: scale)
            Drawing(context: context, active: active).draw(axes)
        }
        .aspectRatio(Artwork.size.width / Artwork.size.height, contentMode: .fit)
        .frame(maxWidth: 440)
        .accessibilityElement()
        .accessibilityLabel(tr("Controller"))
        .accessibilityValue(pressedNames(active))
    }

    private func pressedNames(_ active: InputMask) -> String {
        let names = PadButton.allCases.map(PadInput.button).filter(active.contains).map(\.title)
        return names.isEmpty ? tr("Nothing pressed") : names.joined(separator: ", ")
    }
}

/// Shapes in a 720 × 530 space. The left half is drawn and mirrored.
private enum Artwork {
    static let size = CGSize(width: 720, height: 530)

    static let body = Path { path in
        path.move(to: CGPoint(x: 243, y: 42))
        path.addLine(to: CGPoint(x: 477, y: 42))
        path.addCurve(to: CGPoint(x: 652, y: 107), control1: CGPoint(x: 560, y: 44), control2: CGPoint(x: 630, y: 70))
        path.addCurve(to: CGPoint(x: 715, y: 425), control1: CGPoint(x: 682, y: 205), control2: CGPoint(x: 715, y: 360))
        path.addCurve(to: CGPoint(x: 648, y: 523), control1: CGPoint(x: 715, y: 482), control2: CGPoint(x: 690, y: 523))
        path.addCurve(to: CGPoint(x: 604, y: 490), control1: CGPoint(x: 626, y: 523), control2: CGPoint(x: 612, y: 508))
        path.addCurve(to: CGPoint(x: 541, y: 387), control1: CGPoint(x: 583, y: 460), control2: CGPoint(x: 560, y: 412))
        path.addCurve(to: CGPoint(x: 518, y: 377), control1: CGPoint(x: 535, y: 380), control2: CGPoint(x: 528, y: 377))
        path.addLine(to: CGPoint(x: 202, y: 377))
        path.addCurve(to: CGPoint(x: 179, y: 387), control1: CGPoint(x: 192, y: 377), control2: CGPoint(x: 185, y: 380))
        path.addCurve(to: CGPoint(x: 116, y: 490), control1: CGPoint(x: 160, y: 412), control2: CGPoint(x: 137, y: 460))
        path.addCurve(to: CGPoint(x: 72, y: 523), control1: CGPoint(x: 108, y: 508), control2: CGPoint(x: 94, y: 523))
        path.addCurve(to: CGPoint(x: 5, y: 425), control1: CGPoint(x: 30, y: 523), control2: CGPoint(x: 5, y: 482))
        path.addCurve(to: CGPoint(x: 68, y: 107), control1: CGPoint(x: 5, y: 360), control2: CGPoint(x: 38, y: 205))
        path.addCurve(to: CGPoint(x: 243, y: 42), control1: CGPoint(x: 90, y: 70), control2: CGPoint(x: 160, y: 44))
        path.closeSubpath()
    }

    static let leftBumper = Path { path in
        path.move(to: CGPoint(x: 68, y: 107))
        path.addCurve(to: CGPoint(x: 205, y: 27), control1: CGPoint(x: 80, y: 62), control2: CGPoint(x: 135, y: 31))
        path.addCurve(to: CGPoint(x: 243, y: 42), control1: CGPoint(x: 230, y: 26), control2: CGPoint(x: 243, y: 32))
        path.addLine(to: CGPoint(x: 243, y: 49))
        path.addCurve(to: CGPoint(x: 68, y: 107), control1: CGPoint(x: 165, y: 50), control2: CGPoint(x: 100, y: 72))
        path.closeSubpath()
    }

    static let leftTrigger = Path { path in
        path.move(to: CGPoint(x: 122, y: 49))
        path.addLine(to: CGPoint(x: 144, y: 16))
        path.addQuadCurve(to: CGPoint(x: 162, y: 5), control: CGPoint(x: 151, y: 5))
        path.addLine(to: CGPoint(x: 222, y: 5))
        path.addQuadCurve(to: CGPoint(x: 232, y: 15), control: CGPoint(x: 232, y: 5))
        path.addLine(to: CGPoint(x: 232, y: 30))
        path.addCurve(to: CGPoint(x: 122, y: 49), control1: CGPoint(x: 200, y: 25), control2: CGPoint(x: 160, y: 30))
        path.closeSubpath()
    }

    static let leftSeam = Path { path in
        path.move(to: CGPoint(x: 42, y: 197))
        path.addQuadCurve(to: CGPoint(x: 179, y: 387), control: CGPoint(x: 120, y: 282))
    }

    /// On the back of the grip, so drawn dashed.
    static let leftBackButton = Path(
        roundedRect: CGRect(x: -15, y: -34, width: 30, height: 68), cornerRadius: 13
    ).applying(CGAffineTransform(rotationAngle: 0.22).concatenating(CGAffineTransform(translationX: 74, y: 408)))

    static func mirrored(_ path: Path) -> Path {
        path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0))
    }

    static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    static func square(_ x: CGFloat, _ y: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x - 13, y: y - 13, width: 26, height: 26), cornerRadius: 6)
    }
}

private struct Drawing {
    let context: GraphicsContext
    let active: InputMask

    private let line = Color.primary.opacity(0.65)
    private let faint = Color.primary.opacity(0.2)

    func draw(_ axes: StickAxes) {
        button(.zl, Artwork.leftTrigger, "ZL", at: CGPoint(x: 190, y: 17), size: 12)
        button(.zr, Artwork.mirrored(Artwork.leftTrigger), "ZR", at: CGPoint(x: 530, y: 17), size: 12)
        context.fill(Artwork.body, with: .color(Color(nsColor: .controlBackgroundColor)))
        context.stroke(Artwork.body, with: .color(line), lineWidth: 2.5)
        button(.l, Artwork.leftBumper, "L", at: CGPoint(x: 150, y: 48), size: 12)
        button(.r, Artwork.mirrored(Artwork.leftBumper), "R", at: CGPoint(x: 570, y: 48), size: 12)
        for seam in [Artwork.leftSeam, Artwork.mirrored(Artwork.leftSeam)] {
            context.stroke(seam, with: .color(faint), lineWidth: 1.5)
        }
        button(.gl, Artwork.leftBackButton, "GL", at: CGPoint(x: 74, y: 408), size: 12, isBehind: true)
        button(.gr, Artwork.mirrored(Artwork.leftBackButton), "GR", at: CGPoint(x: 646, y: 408), size: 12, isBehind: true)

        round(.x, "X", 548, 131)
        round(.y, "Y", 500, 179)
        round(.a, "A", 596, 179)
        round(.b, "B", 548, 227)
        round(.minus, "−", 271, 124, radius: 16)
        round(.plus, "+", 448, 124, radius: 16)
        round(.home, "⌂", 410, 179, radius: 16)
        button(.capture, Artwork.square(308, 179), "○", at: CGPoint(x: 308, y: 179), size: 15)
        button(.c, Artwork.square(360, 222), "C", at: CGPoint(x: 360, y: 222), size: 14)

        directionalPad()
        stick(.leftStick, .left, center: CGPoint(x: 165, y: 176), x: axes.leftX, y: axes.leftY)
        stick(.rightStick, .right, center: CGPoint(x: 454, y: 272), x: axes.rightX, y: axes.rightY)
        readout(tr("Left stick"), axes.leftX, axes.leftY, at: 280)
        readout(tr("Right stick"), axes.rightX, axes.rightY, at: 440)
    }

    private func button(
        _ button: PadButton, _ shape: Path, _ label: String, at point: CGPoint, size: CGFloat, isBehind: Bool = false
    ) {
        let isPressed = active.contains(.button(button))
        context.fill(shape, with: .color(isPressed ? .accentColor : Color(nsColor: .controlBackgroundColor)))
        context.stroke(
            shape, with: .color(isPressed ? .accentColor : isBehind ? line.opacity(0.6) : line),
            style: StrokeStyle(lineWidth: 2, dash: isBehind ? [5, 4] : [])
        )
        context.draw(
            Text(label).font(.system(size: size, weight: .semibold)).foregroundStyle(isPressed ? .white : line),
            at: point
        )
    }

    private func round(_ pad: PadButton, _ label: String, _ x: CGFloat, _ y: CGFloat, radius: CGFloat = 25) {
        button(pad, Artwork.circle(x, y, radius), label, at: CGPoint(x: x, y: y), size: radius > 20 ? 19 : 17)
    }

    private func directionalPad() {
        let center = CGPoint(x: 250, y: 278)
        let arms: [(PadButton, String, CGFloat, CGFloat)] =
            [(.up, "▲", 0, -1), (.down, "▼", 0, 1), (.left, "◀", -1, 0), (.right, "▶", 1, 0)]
        for (pad, label, dx, dy) in arms {
            let middle = CGPoint(x: center.x + dx * 39, y: center.y + dy * 39)
            let shape = Path(roundedRect: CGRect(x: middle.x - 19, y: middle.y - 19, width: 38, height: 38), cornerRadius: 5)
            button(pad, shape, label, at: middle, size: 10)
        }
    }

    /// The cap follows the stick. The ring lights when a direction passes the
    /// threshold and presses its key, the cap when the stick is pushed in.
    private func stick(_ pad: PadButton, _ side: StickSide, center: CGPoint, x: Float, y: Float) {
        let isTilted = StickDirection.allCases.contains { active.contains(.stick(side, $0)) }
        let isPressed = active.contains(.button(pad))
        let ring = Artwork.circle(center.x, center.y, 54)
        context.fill(ring, with: .color(isTilted ? .accentColor.opacity(0.25) : Color.primary.opacity(0.04)))
        context.stroke(ring, with: .color(isTilted ? .accentColor : line), lineWidth: 2)
        let cap = CGPoint(x: center.x + CGFloat(x) * 17, y: center.y - CGFloat(y) * 17)
        let outer = Artwork.circle(cap.x, cap.y, 36)
        context.fill(outer, with: .color(isPressed ? .accentColor : Color(nsColor: .controlBackgroundColor)))
        context.stroke(outer, with: .color(isPressed ? .accentColor : line), lineWidth: 2)
        context.stroke(Artwork.circle(cap.x, cap.y, 23), with: .color(isPressed ? .white.opacity(0.7) : faint), lineWidth: 1.5)
    }

    private func readout(_ name: String, _ x: Float, _ y: Float, at position: CGFloat) {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2)).sign(strategy: .always())
        context.draw(
            Text(name).font(.system(size: 14)).foregroundStyle(.secondary), at: CGPoint(x: position, y: 420)
        )
        context.draw(
            Text(verbatim: "\(Double(x).formatted(style))  \(Double(y).formatted(style))")
                .font(.system(size: 15).monospacedDigit()).foregroundStyle(.primary),
            at: CGPoint(x: position, y: 442)
        )
    }
}
