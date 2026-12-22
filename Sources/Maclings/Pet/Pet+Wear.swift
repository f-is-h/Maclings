import AppKit

// 宠物身上戴的东西：天气换装、戴上 / 收起的过程。

// MARK: - 天气换装

extension Pet {
    /// 每帧按真实天气换装。道具层只读 props，这里不判断物种
    /// 临时外观（生气、泡沫、湿身）由设置它的行为每帧维持；没人维持了（行为结束、被打断、睡着、被拎走）就自己慢慢消掉，
    /// 不会因为某条收尾路径漏了清理就一直挂着
    func settleTransientProps(_ dt: Double) {
        let fighting = session is FightSession || (session as? ChatSession)?.quarrel == true || brain.current?.key == "pushedAngry"
        if !fighting { props.anger = max(0, props.anger - CGFloat(dt * 0.18)) }
        // 《创造亚当》的斗篷和电光：不在这个会话里就收起来（会话自己也会收，这里兜底）
        if !(session is CreationSession) {
            props.cloak = false
            props.zap = max(0, props.zap - CGFloat(dt * 4))
            if props.zap == 0 { props.zapTo = nil }
        }
        if !(brain.current is BathAction) {
            props.bathFoam = max(0, props.bathFoam - CGFloat(dt * 1.2))
            props.wet = max(0, props.wet - CGFloat(dt * 0.35))
        }
    }

    func applyWeather() {
        props.handColor = species.renderer.limbColor
        let wx = Weather.shared
        props.sunglasses = wx.sunny && !isSleeping
        props.scarf = wx.cold
        props.snowfall = wx.snowing ? 1 : 0
        // 举伞只在站着、走着、手空着的时候（降落伞、攀爬、被拎着、睡觉都不举）
        props.umbrellaUp = wx.raining && isGrounded && !isSleeping && props.held == nil
            && props.parachute < 0.01 && !isClimbing && gesture == nil
    }
}

// MARK: - 戴上 / 收起的过程

extension Pet {
    /// 帽子、墨镜、围巾、伞：开关一变，不是一下子出现，而是先掏出来再戴上（约 1 秒），摘下来倒着走（约 0.6 秒）。
    /// 手里的东西换了：从手里冒出来（0.35 秒）
    func animateWear(_ dt: Double) {
        let d = CGFloat(dt)
        func step(_ p: inout CGFloat?, _ on: Bool) {
            var v = p ?? 0
            // 刚开始戴 / 刚开始摘：用手去拿（会这个动作、站着、手上没在做别的动作时）
            if (on && v <= 0.001) || (!on && v >= 0.999) {
                let g: Gesture = .intent(on ? .putOn : .takeOff)
                if isGrounded && !isSleeping && gesture == nil && species.renderer.gestures[g] != nil { playGesture(g) }
            }
            v = on ? min(1, v + d / 1.0) : max(0, v - d / 0.9)
            p = v
        }
        step(&props.nightcapOn, props.nightcap)
        step(&props.sunglassesOn, props.sunglasses)
        step(&props.scarfOn, props.scarf)
        step(&props.umbrellaOn, props.umbrellaUp)
        // 斗篷：从背后鼓出来（约 0.8 秒），收起约 0.5 秒。不是用手拿的，不触发"戴上"动作
        if props.cloak || (props.cloakOn ?? 0) > 0 {
            let v = props.cloakOn ?? 0
            props.cloakOn = props.cloak ? min(1, v + d / 0.8) : max(0, v - d / 0.5)
        }
        if props.held != lastHeld {
            // 放下 / 换掉的那件：先缩回手里再消失
            if let old = lastHeld { props.heldAway = old; props.heldAwayT = 1 }
            lastHeld = props.held
            props.heldIn = 0
        }
        if props.heldAway != nil {
            props.heldAwayT -= d / 0.35
            if props.heldAwayT <= 0 || props.held != nil { props.heldAway = nil; props.heldAwayT = 0 }
        }
        props.heldIn = min(1, (props.heldIn ?? 1) + d / 0.35)
    }
}
