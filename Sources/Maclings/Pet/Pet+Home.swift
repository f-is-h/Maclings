import AppKit

// 小组件之家里宠物这一侧的状态切换。行为（什么时候回家、待多久）在 GoHomeAction。

extension Pet {
    /// 自己的家（每只一个；小组件不够分、关了时是 nil，或者有家但这一刻没认出小组件：hatchX 是 nil）
    var home: Home? { Homes.shared.home(for: id) }

    /// 在家里睡觉（长期记忆按睡着记账）
    var sleepingAtHome: Bool { atHome && (home?.sleepers.contains(id) ?? false) }

    /// 抓上绳梯（宠物站在梯子左边，梯子在它右手边）
    func startRopeClimb(x: CGFloat, top: CGFloat, _ w: WorldModel) {
        ropeX = x
        ropeTop = top
        startClimbing(side: 1, window: nil, w)
        // 起点按当前脚底定下"岩点"网格，绳梯的横档按它排，手正好抓在横档上
        homeClip = home?.card
    }

    /// 钻进门里：从这一刻起整只不画
    func enterHome(sleeping: Bool) {
        atHome = true
        climbVelocity = 0
        vel = .zero
        home?.enter(id, sleeping: sleeping)
    }

    /// 唯一的出口：不管是行为正常结束、被别的行为打断、被叫回、还是每帧自检发现不对，都走这里。
    /// 在家里：从门里掉出来（之后照常下落，高的话可能开伞）；在绳梯上：松手。
    func leaveHome() {
        let wasHome = atHome
        guard wasHome || ropeX != nil else { return }
        atHome = false
        home?.leave(id)
        ropeX = nil
        ropeTop = nil
        climbVelocity = 0
        if wasHome {
            // 家这一刻认不出来（小组件刚被挪走）就从原地掉下来
            if let h = home, let x = h.hatchX, let y = h.doorY {
                pos = CGPoint(x: x, y: y - 1)
                homeClip = h.card
            }
            wallWindow = nil
            mantleProgress = nil
            support = .air
            airOwnedByAction = false
            fallRolled = true
            vel = CGVector(dx: 0, dy: -40)
            // 家在屏幕顶上，掉下去很高：家里常备降落伞（雨伞、草裙……随物种），出门总会打开
            if pos.y - (lastContext?.world.groundY(atX: pos.x, near: pos) ?? pos.y) > 200 { openFallGear() }
        } else if isClimbing {
            letGo()
        }
    }

    /// 从门里跳下去：门开着、自己钻出来往下掉，打开降落伞慢慢飘下去
    func jumpOutOfHome() {
        leaveHome()
        sound(.jump, intensity: 0.5)
    }
}
