#if DEBUG
import AppKit

/// 两只宠物（主演见 SnapshotCast）的组合场景快照：MACLINGS_SNAPSHOT_SET=scenes。用来检查挂载点对不对齐（站头顶、被背着）。
enum SnapshotScenes {
    struct Placed {
        let species: PetSpecies
        var pose: PetPose
        var x: CGFloat
        var y: CGFloat = 0
    }

    static func render(to path: String) {
        let (c, x) = SnapshotCast.pair
        func pose(_ f: (inout PetPose) -> Void) -> PetPose { var p = PetPose(); p.time = 0.7; f(&p); return p }
        /// b 站 / 坐在 a 身上
        func ride(_ a: PetSpecies, _ ap: PetPose, _ b: PetSpecies, _ bp: PetPose, sitting: Bool) -> [Placed] {
            let an = a.renderer.anchors(for: ap, metrics: a.metrics)
            let p = sitting ? an.back : an.headTop
            return [Placed(species: a, pose: ap, x: 0), Placed(species: b, pose: bp, x: p.x, y: p.y)]
        }
        let say: (Utterance, Script) -> SpeechState = { u, s in
            SpeechState(text: Language.write(Language.encode(u), in: s), shown: 99, age: 1, mood: u.mood)
        }
        let scenes: [(String, [Placed])] = [
            ("\(x.displayName) 站在 \(c.displayName) 头上", ride(c, pose { _ in }, x, pose { _ in }, sitting: false)),
            ("\(c.displayName) 站在 \(x.displayName) 头上", ride(x, pose { _ in }, c, pose { _ in }, sitting: false)),
            ("\(c.displayName) 背 \(x.displayName)", ride(c, pose { $0.stance = .carrying }, x, pose { $0.stance = .carried; $0.dangle = 1; $0.castsShadow = false }, sitting: true)),
            ("\(x.displayName) 背 \(c.displayName)", ride(x, pose { $0.stance = .carrying }, c, pose { $0.stance = .carried; $0.dangle = 1; $0.castsShadow = false }, sitting: true)),
            ("聊天", [Placed(species: c, pose: pose { $0.facing = 1; $0.gesture = .intent(.talk); $0.gestureTime = 0.3; $0.gestureDuration = 2
                                                       $0.speech = say(Utterance(act: .invite, topic: .hideAndSeek, mood: 1), c.script) }, x: -45),
                    Placed(species: x, pose: pose { $0.facing = -1; $0.watching = true; $0.look = CGVector(dx: -1, dy: 0) }, x: 45)]),
            ("吵架", [Placed(species: c, pose: pose { $0.facing = 1; $0.gesture = .intent(.angry); $0.gestureTime = 0.3; $0.gestureDuration = 2; $0.props.anger = 1
                                                       $0.speech = say(Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3), c.script) }, x: -45),
                    Placed(species: x, pose: pose { $0.facing = -1; $0.gesture = .intent(.angry); $0.gestureTime = 0.5; $0.gestureDuration = 2; $0.props.anger = 1 }, x: 45)]),
            ("打架", [Placed(species: c, pose: pose { $0.hidden = true }, x: -18),
                    Placed(species: x, pose: pose { $0.hidden = true; $0.props.fightCloud = 1; $0.props.fightCloudDX = -18; $0.props.fightLimbs = [x.renderer.limbColor, c.renderer.limbColor] }, x: 18)]),
            ("背对背生闷气", [Placed(species: c, pose: pose { $0.facing = -1; $0.gesture = .intent(.sulk); $0.gestureTime = 0.5; $0.gestureDuration = 3 }, x: -40),
                         Placed(species: x, pose: pose { $0.facing = 1; $0.gesture = .intent(.peekBack); $0.gestureTime = 0.4; $0.gestureDuration = 1 }, x: 40)]),
            ("一起睡", [Placed(species: c, pose: pose { $0.stance = .sit; $0.expression = .sleeping; $0.props.snotBubble = 9; $0.props.nightcap = true }, x: -32),
                     Placed(species: x, pose: pose { $0.stance = .sit; $0.facing = -1; $0.expression = .sleeping; $0.gesture = .intent(.coverEars); $0.gestureTime = 0.4; $0.gestureDuration = 2 }, x: 32)]),
            ("抢零食", [Placed(species: c, pose: pose { $0.facing = 1; $0.gesture = .intent(.angry); $0.gestureTime = 0.3; $0.gestureDuration = 2; $0.props.anger = 1 }, x: -45),
                     Placed(species: x, pose: pose { $0.facing = 1; $0.gesture = .intent(.eat); $0.gestureTime = 0.3; $0.gestureDuration = 2; $0.props.held = .food(0) }, x: 45)]),
        ]

        let cellW: CGFloat = 300, cellH: CGFloat = 240, cols = 4
        let rows = (scenes.count + cols - 1) / cols
        let size = CGSize(width: cellW * CGFloat(cols), height: cellH * CGFloat(rows))
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, (name, placed)) in scenes.enumerated() {
            let ox = CGFloat(i % cols) * cellW, oy = CGFloat(rows - 1 - i / cols) * cellH
            ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
            ctx.stroke(CGRect(x: ox, y: oy, width: cellW, height: cellH))
            (name as NSString).draw(at: CGPoint(x: ox + 6, y: oy + 6),
                                    withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.darkGray])
            for p in placed {
                ctx.saveGState()
                ctx.translateBy(x: ox + cellW / 2 + p.x, y: oy + 30 + p.y)
                PetView.drawPet(in: ctx, species: p.species, pose: p.pose, particles: [])
                ctx.restoreGState()
            }
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
#endif
