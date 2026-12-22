// Codex 屏幕上的脸

import CoreGraphics
import Foundation

extension CodexRenderer {
    /// 屏幕上的脸，默认是 >_
    func drawFace(_ ctx: CGContext, _ f: Face, dx: CGFloat, dy: CGFloat) {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { P(x + dx, y + dy) }
        let (lx, rx, cy): (CGFloat, CGFloat, CGFloat) = (80, 120, 102)  // 左右眼中心与高度
        let mx: CGFloat = 100  // 嘴的水平位置

        ctx.saveGState()
        ctx.setStrokeColor(Self.face)
        ctx.setFillColor(Self.face)
        ctx.setLineWidth(R(6.5))
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)

        func chevron(_ x: CGFloat, right: Bool) {
            let s: CGFloat = right ? 1 : -1
            ctx.move(to: pt(x - 6 * s, cy - 11)); ctx.addLine(to: pt(x + 6 * s, cy)); ctx.addLine(to: pt(x - 6 * s, cy + 11))
        }
        func flat(_ x: CGFloat, _ y: CGFloat) { ctx.move(to: pt(x - 10, y)); ctx.addLine(to: pt(x + 10, y)) }
        func arc(_ x: CGFloat, up: Bool, at y: CGFloat = cy) {
            let s: CGFloat = up ? -1 : 1
            ctx.move(to: pt(x - 8, y + 2 * s)); ctx.addQuadCurve(to: pt(x + 8, y + 2 * s), control: pt(x, y - 8 * s))
        }
        func cross(_ x: CGFloat) {
            ctx.move(to: pt(x - 6, cy - 6)); ctx.addLine(to: pt(x + 6, cy + 6))
            ctx.move(to: pt(x - 6, cy + 6)); ctx.addLine(to: pt(x + 6, cy - 6))
        }
        func wavy(_ x: CGFloat) {
            for row: CGFloat in [-4, 4] {
                ctx.move(to: pt(x - 9, cy + row + 2))
                ctx.addQuadCurve(to: pt(x, cy + row), control: pt(x - 5, cy + row - 4))
                ctx.addQuadCurve(to: pt(x + 9, cy + row - 2), control: pt(x + 5, cy + row + 4))
            }
        }
        func quote(_ x: CGFloat) {
            ctx.move(to: pt(x, cy - 9)); ctx.addLine(to: pt(x, cy - 3))
            ctx.move(to: pt(x - 1, cy - 3)); ctx.addLine(to: pt(x - 5, cy + 1))
        }
        func question(_ x: CGFloat) {
            ctx.move(to: pt(x - 6, cy - 6))
            ctx.addQuadCurve(to: pt(x + 5, cy - 7), control: pt(x - 2, cy - 17))
            ctx.addQuadCurve(to: pt(x, cy + 3), control: pt(x + 8, cy - 1))
            ctx.addLine(to: pt(x, cy + 5))
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            let c = pt(x, y)
            ctx.fillEllipse(in: CGRect(x: c.x - R(r), y: c.y - R(r), width: R(r * 2), height: R(r * 2)))
        }
        func tee(_ x: CGFloat) {
            ctx.move(to: pt(x - 9, cy - 7)); ctx.addLine(to: pt(x + 9, cy - 7))
            ctx.move(to: pt(x, cy - 7)); ctx.addLine(to: pt(x, cy + 8))
        }
        func tearDrop(_ x: CGFloat, _ y: CGFloat) {
            // 水滴：上尖下圆
            let path = CGMutablePath()
            path.move(to: pt(x, y - 6))
            path.addQuadCurve(to: pt(x + 4, y + 2), control: pt(x + 4, y - 1))
            path.addQuadCurve(to: pt(x - 4, y + 2), control: pt(x, y + 7))
            path.addQuadCurve(to: pt(x, y - 6), control: pt(x - 4, y - 1))
            ctx.saveGState()
            ctx.setFillColor(Self.tear)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        switch f {
        case .prompt: chevron(lx, right: true); flat(rx, cy + 10)
        case .promptLeft: chevron(lx, right: false); flat(rx, cy + 10)
        case .blink: arc(lx, up: false); arc(rx, up: false)
        case .happy: arc(lx, up: true); arc(rx, up: true)
        case .squint: chevron(lx, right: true); chevron(rx, right: false)
        case .cross: cross(lx); cross(rx)
        case .wavy: ctx.setLineWidth(R(4.5)); ctx.setLineCap(.round); wavy(lx); wavy(rx)
        case .bars:
            ctx.move(to: pt(lx, cy - 8)); ctx.addLine(to: pt(lx, cy + 6))
            ctx.move(to: pt(rx, cy - 8)); ctx.addLine(to: pt(rx, cy + 6))
        case .quotes: ctx.setLineWidth(R(5)); quote(lx); quote(rx)
        case .flat: flat(lx, cy + 4); flat(rx, cy + 4)
        case .talk:
            // > 加一个实心光标块，像在打字输出
            chevron(lx, right: true)
            ctx.strokePath()
            ctx.fill(CGRect(x: pt(rx - 9, 0).x, y: pt(0, cy + 13).y, width: R(18), height: R(10)))
        case .laugh:
            ctx.setLineCap(.round)
            arc(lx, up: true, at: cy - 3); arc(rx, up: true, at: cy - 3)
            ctx.strokePath()
            ctx.move(to: pt(mx - 9, cy + 9)); ctx.addLine(to: pt(mx + 9, cy + 9))
            ctx.addQuadCurve(to: pt(mx - 9, cy + 9), control: pt(mx, cy + 26))
            ctx.fillPath()
        case .chew:
            ctx.setLineCap(.round)
            arc(lx, up: true, at: cy - 3); arc(rx, up: true, at: cy - 3)
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            ctx.setLineJoin(.round)
            ctx.move(to: pt(mx - 8, cy + 11)); ctx.addLine(to: pt(mx - 4, cy + 16)); ctx.addLine(to: pt(mx, cy + 11))
            ctx.addLine(to: pt(mx + 4, cy + 16)); ctx.addLine(to: pt(mx + 8, cy + 11))
        case .angry:
            // 斜着往中间压的两道眼睛 + 一个撇下来的嘴
            ctx.move(to: pt(lx - 9, cy - 7)); ctx.addLine(to: pt(lx + 8, cy + 1))
            ctx.move(to: pt(rx + 9, cy - 7)); ctx.addLine(to: pt(rx - 8, cy + 1))
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            ctx.setLineCap(.round)
            ctx.move(to: pt(mx - 8, cy + 17)); ctx.addQuadCurve(to: pt(mx + 8, cy + 17), control: pt(mx, cy + 9))
        case .question:
            ctx.setLineWidth(R(5))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            question(lx); question(rx)
            ctx.strokePath()
            dot(lx, cy + 12, 3); dot(rx, cy + 12, 3)
        case .tears, .tears2:
            tee(lx); tee(rx)
            ctx.strokePath()
            let y: CGFloat = f == .tears ? cy + 15 : cy + 21
            tearDrop(lx - 9, y); tearDrop(rx + 9, y + (f == .tears ? 4 : -4))
        case .wide:
            ctx.setLineWidth(R(5))
            for x in [lx, rx] {
                let c = pt(x, cy - 1)
                ctx.addEllipse(in: CGRect(x: c.x - R(7), y: c.y - R(7), width: R(14), height: R(14)))
            }
            ctx.strokePath()
            dot(lx, cy - 1, 2.5); dot(rx, cy - 1, 2.5)
        case .yawn:
            ctx.setLineCap(.round)
            arc(lx, up: false, at: cy - 4); arc(rx, up: false, at: cy - 4)
            ctx.strokePath()
            ctx.setLineWidth(R(5))
            let c = pt(mx, cy + 15)
            ctx.addEllipse(in: CGRect(x: c.x - R(6), y: c.y - R(7), width: R(12), height: R(14)))
        case .pant:
            // 累得眯成 > <，嘴张成一个小 o 喘气
            chevron(lx, right: true); chevron(rx, right: false)
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            let c = pt(mx, cy + 16)
            ctx.addEllipse(in: CGRect(x: c.x - R(5), y: c.y - R(5.5), width: R(10), height: R(11)))
        case .bang:
            ctx.setLineCap(.round)
            ctx.setLineWidth(R(8))
            ctx.move(to: pt(mx + 3, cy - 18)); ctx.addLine(to: pt(mx + 3, cy + 4))
            ctx.strokePath()
            dot(mx + 3, cy + 15, 4.5)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
