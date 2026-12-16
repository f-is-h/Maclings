import Foundation

/// 宠物经历的一件事。所有能记录的都通过它进入记忆：写进事件日志、累加统计、推动性格成长、触发里程碑。
enum PetEvent: Codable, Equatable {
    // MARK: 被照顾
    case petted(seconds: Double)
    case poked
    case fed(kind: Int)
    case watered
    case bathed

    // MARK: 被欺负
    case pickedUp
    case thrown(speed: Double)
    case knockedDizzy
    /// 1.0.0：被甩飞以后撞上了屏幕边缘或菜单栏
    case thrownIntoEdge

    // MARK: 自己的生活
    /// 选中了一个行为（key）
    case behavior(String)
    /// 做了一段整段动作（名字）
    case gesture(String)
    case slept(seconds: Double)
    case walked(points: Double)
    case jumped(height: Double)
    /// 站上了某个 App 的窗口
    case visitedApp(String)
    case floatedOnBubble
    case bubblePopped
    case sawCursorShake
    /// 1.0.0：睡着了（一段睡眠记一次；睡了多久仍由 .slept 累加）
    case fellAsleep
    /// 1.0.0：从高处掉下来时打开了减速的东西（FallGear 的 rawValue）
    case openedFallGear(kind: String)

    // MARK: 和同伴
    case chatted(with: UUID, act: String)
    case quarreled(with: UUID)
    case fought(with: UUID, won: Bool)
    case reconciled(with: UUID)
    case sleptTogether(with: UUID)
    case carried(by: UUID)
    case carriedOther(UUID)
    case stoodOnHead(of: UUID)
    case beenStoodOn(by: UUID)
    case imitated(UUID)
    case playedHideAndSeek(with: UUID, wasHider: Bool, found: Bool)
    case collided(with: UUID)

    // MARK: 和真实世界
    /// 深夜还陪着主人（秒）
    case lateNight(seconds: Double)
    /// 给小组件之家添了一样装饰（HomeDecor 的 rawValue）
    case decoratedHome(item: String)
}
