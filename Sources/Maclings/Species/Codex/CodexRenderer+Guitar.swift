// Codex 弹电吉他：姿势和琴的画法

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 弹电吉他

    /// 电吉他的颜色：淡紫琴身（上亮下暗）、深色琴颈和拾音器、浅色的品位点
    private static let guitarLight = rgb(0xb4a9f4)
    private static let guitarDark = rgb(0x7d6ee0)
    private static let guitarNeck = rgb(0x2a2540)
    private static let guitarShine = rgb(0xece8ff)
    private static let guitarGradient = CGGradient(colorsSpace: space, colors: [guitarLight, guitarDark] as CFArray, locations: [0, 1])!
    /// 吉他整体放大多少（琴自己的坐标 × 它 = 参考像素）：Codex 的小身子上要抱一把看得出来的琴
    private static let guitarScale: CGFloat = 1.5

    /// 弹电吉他（.special("guitar")）：微侧身（屏幕往左偏一点），电吉他斜抱在身前、琴头朝右上；
    /// 画面右边那只手按琴颈，左边那只手伸过来在琴身上扫弦。按 GuitarRiff 的格子选姿势（和 Clawd 同一套拍子）：
    /// groove 睁眼 >_、solo 闭眼（一横）脑袋跟着晃、rock 琴头扬起来 ^^ 点头；扫下去那一格身子往下一顿。
    /// 朝左时整体镜像
    func guitarRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = GuitarRiff.moment(at: pose.gestureTime)
        var r = Rig()
        r.squat = m.dip ? 3 : 0
        r.screenDX = -7
        switch m.section {
        case .groove:
            r.face = pose.eyeOpen < 0.5 ? .blink : (m.accent && m.dip ? .happy : .prompt)
        case .solo:
            r.face = .flat
            // 陶醉：脑袋一拍往左歪、一拍往右歪
            r.headTilt = (m.beatInSection % 2 == 0 ? 1 : -1) * 0.07
            r.headDX = (m.beatInSection % 2 == 0 ? -1 : 1) * 2
        case .rock:
            r.face = .happy
            // 跟着重音点头
            r.headDY = m.dip ? -3 : 0
            r.headTilt = m.dip ? -0.05 : 0
        }
        let up = self.up(r)
        let angle: CGFloat = m.neckUp ? -0.85 : -0.5
        let c = CGPoint(x: 98, y: 171 - up)
        r.guitar = GuitarHold(center: c, angle: angle)
        let k = Self.guitarScale
        let d = CGVector(dx: cos(angle) * k, dy: sin(angle) * k)
        let n = CGVector(dx: -d.dy, dy: d.dx)   // 垂直琴颈、朝琴身下方
        // 按琴颈的手：手臂在琴后面（从肩膀伸过去），只有手盖在琴颈上（gripFront 画在最前面）
        let f: CGFloat = m.neckUp ? 40 : 46
        r.armR = .abs(c.x + d.dx * f, c.y + d.dy * f)
        r.gripFront = true
        // 扫弦的手：在拾音器旁边沿着垂直琴颈的方向上下扫，整条手臂从身前伸过来
        let sv: CGFloat = m.strum == .high ? -9 : (m.strum == .mid ? 0 : 9)
        r.armL = .front(c.x + d.dx * 2 + n.dx * sv, c.y + d.dy * 2 + n.dy * sv)
        return (r, pose.facing < 0)
    }

    /// 电吉他：琴身是几个椭圆拼的双切角（一大一小两个琴腰、两只琴角），琴颈、琴头、弦钮、拾音器、琴桥、品位点。
    /// 先在琴自己的坐标里写（u 顺着琴颈往琴头、v 垂直琴颈），再转到参考画布
    func drawGuitar(_ ctx: CGContext, _ g: GuitarHold, o: CGFloat) {
        let ca = cos(g.angle) * Self.guitarScale, sa = sin(g.angle) * Self.guitarScale
        var t = CGAffineTransform(a: ca, b: sa, c: -sa, d: ca, tx: g.center.x, ty: g.center.y).concatenating(refToCanvas)
        func ell(_ u: CGFloat, _ v: CGFloat, _ ru: CGFloat, _ rv: CGFloat, grow: CGFloat = 0) -> CGRect {
            CGRect(x: u - ru - grow, y: v - rv - grow, width: (ru + grow) * 2, height: (rv + grow) * 2)
        }
        let body = CGMutablePath()
        for (u, v, ru, rv) in [(-6, 0, 17, 16), (9, 0, 11, 12), (15, -9, 8, 4.5), (12, 9, 6, 4)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            body.addEllipse(in: ell(u, v, ru, rv), transform: t)
        }
        let neck = CGPath(rect: CGRect(x: 14, y: -4, width: 58, height: 8), transform: &t)
        let head = CGPath(roundedRect: CGRect(x: 68, y: -7, width: 18, height: 13), cornerWidth: 4, cornerHeight: 4, transform: &t)
        ctx.saveGState()
        ctx.setLineJoin(.round)
        // 弦钮（琴头上沿两颗）
        ctx.setFillColor(Self.outline)
        for u: CGFloat in [73, 81] { ctx.addPath(CGPath(ellipseIn: ell(u, -8.5, 2.5 + o / 2, 2.5 + o / 2), transform: &t)) }
        ctx.fillPath()
        // 琴颈和琴头：描边 + 填色
        for (path, color) in [(neck, Self.guitarNeck), (head, Self.guitarLight)] {
            ctx.addPath(path); ctx.setStrokeColor(Self.outline); ctx.setLineWidth(R(o) * 2); ctx.strokePath()
            ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath()
        }
        // 琴身：上亮下暗（顺着 v）
        fillWithOutline(ctx, body, o) {
            let a = CGPoint(x: -14, y: -16).applying(t), b = CGPoint(x: -14, y: 16).applying(t)
            ctx.drawLinearGradient(Self.guitarGradient, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // 琴颈伸进琴身的那一截（指板）、两个拾音器、琴桥
        ctx.setFillColor(Self.guitarNeck)
        ctx.addPath(CGPath(rect: CGRect(x: 8, y: -4, width: 8, height: 8), transform: &t)); ctx.fillPath()
        for (u0, w) in [(-1, 5), (-10, 4)] as [(CGFloat, CGFloat)] {
            ctx.addPath(CGPath(roundedRect: CGRect(x: u0, y: -8, width: w, height: 16), cornerWidth: 1.5, cornerHeight: 1.5, transform: &t))
        }
        ctx.fillPath()
        ctx.addPath(CGPath(rect: CGRect(x: -19, y: -6, width: 3, height: 12), transform: &t)); ctx.fillPath()
        // 弦（一道浅色细线）和品位点
        ctx.setStrokeColor(Self.guitarShine)
        ctx.setLineWidth(R(max(2.2, o * 0.8)))
        ctx.addPath({ let p = CGMutablePath(); p.move(to: CGPoint(x: -17, y: 0), transform: t); p.addLine(to: CGPoint(x: 69, y: 0), transform: t); return p }())
        ctx.strokePath()
        ctx.setFillColor(Self.guitarShine)
        for u: CGFloat in [32, 48, 60] { ctx.addPath(CGPath(ellipseIn: ell(u, 0, 2.2, 2.2), transform: &t)) }
        ctx.fillPath()
        ctx.restoreGState()
    }
}
