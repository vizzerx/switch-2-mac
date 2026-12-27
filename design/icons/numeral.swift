import CoreGraphics
// args: height weight cx cy  -> svg path of a rounded "2" (cap to cap height), centred
let a = CommandLine.arguments.dropFirst().map { CGFloat(Double($0)!) }
let (H, W, cx, cy) = (a[0], a[1], a[2], a[3])
let h = H - W                      // centreline height
let r = h * 0.30, c = CGPoint(x: r, y: r)
let foot = CGPoint(x: 0.02 * h, y: h)
// tangent from foot to the circle, on the right-hand side
let dx = foot.x - c.x, dy = foot.y - c.y, d = hypot(dx, dy)
let base = atan2(dy, dx), off = acos(r / d)
let t = base - off
let p = CGMutablePath()
p.addArc(center: c, radius: r, startAngle: .pi * 1.04, endAngle: t + 2 * .pi, clockwise: false)
p.addLine(to: foot); p.addLine(to: CGPoint(x: 2 * r + 0.02 * h, y: h))
let o = p.copy(strokingWithWidth: W, lineCap: .round, lineJoin: .round, miterLimit: 4).normalized(using: .winding)
let b = o.boundingBoxOfPath
var m = CGAffineTransform(translationX: cx - b.midX, y: cy - b.midY)
var s = ""
func f(_ q: CGPoint) -> String { String(Int((q.x * 10).rounded())).withPoint + " " + String(Int((q.y * 10).rounded())).withPoint }
extension String { var withPoint: String { let n = Int(self)!; return n % 10 == 0 ? "\(n / 10)" : "\(n < 0 ? "-" : "")\(abs(n) / 10).\(abs(n) % 10)" } }
o.copy(using: &m)!.applyWithBlock { e in let q = e.pointee.points
 switch e.pointee.type { case .moveToPoint: s += "M" + f(q[0]); case .addLineToPoint: s += "L" + f(q[0])
 case .addQuadCurveToPoint: s += "Q" + f(q[0]) + " " + f(q[1]); case .addCurveToPoint: s += "C" + f(q[0]) + " " + f(q[1]) + " " + f(q[2])
 case .closeSubpath: s += "Z"; @unknown default: break } }
print(s)
