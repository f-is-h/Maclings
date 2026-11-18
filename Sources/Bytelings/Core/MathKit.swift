import CoreGraphics
import Foundation

extension CGPoint {
    static func + (a: CGPoint, b: CGVector) -> CGPoint { CGPoint(x: a.x + b.dx, y: a.y + b.dy) }
    static func - (a: CGPoint, b: CGPoint) -> CGVector { CGVector(dx: a.x - b.x, dy: a.y - b.y) }
    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
}

extension CGVector {
    var length: CGFloat { hypot(dx, dy) }
    static func * (v: CGVector, s: CGFloat) -> CGVector { CGVector(dx: v.dx * s, dy: v.dy * s) }
    static func + (a: CGVector, b: CGVector) -> CGVector { CGVector(dx: a.dx + b.dx, dy: a.dy + b.dy) }

    /// 限制向量长度
    func clamped(to maxLength: CGFloat) -> CGVector {
        let l = length
        return l > maxLength ? self * (maxLength / l) : self
    }
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

func lerp(_ a: CGVector, _ b: CGVector, _ t: CGFloat) -> CGVector {
    CGVector(dx: lerp(a.dx, b.dx, t), dy: lerp(a.dy, b.dy, t))
}

/// 与帧率无关的平滑系数：rate 越大跟得越快
func smoothing(_ rate: CGFloat, _ dt: CGFloat) -> CGFloat { 1 - exp(-rate * dt) }

/// 阻尼弹簧：所有“弹性”的来源（挤压回弹、摇晃、转身）
struct Spring {
    var value: CGFloat
    var velocity: CGFloat = 0
    var target: CGFloat
    var stiffness: CGFloat
    var damping: CGFloat

    init(_ value: CGFloat, stiffness: CGFloat, damping: CGFloat) {
        self.value = value
        self.target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    mutating func step(_ dt: CGFloat) {
        let force = -stiffness * (value - target) - damping * velocity
        velocity += force * dt
        value += velocity * dt
    }
}
