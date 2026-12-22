import AppKit

// 读系统的空间列表（SkyLight 私有接口）

/// 系统里的一个空间
struct SpaceInfo {
    let id: Int
    let uuid: String
    let isDesktop: Bool
}

/// 读系统的空间列表（私有接口；找不到接口或读不出来时返回 nil）
enum SystemSpaces {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let api: (main: MainConnection, copy: CopyManagedDisplaySpaces)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func sym<T>(_ names: [String], _: T.Type) -> T? {
            for n in names { if let p = dlsym(h, n) { return unsafeBitCast(p, to: T.self) } }
            return nil
        }
        guard let main = sym(["SLSMainConnectionID", "CGSMainConnectionID"], MainConnection.self),
              let copy = sym(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], CopyManagedDisplaySpaces.self)
        else { return nil }
        return (main, copy)
    }()

    /// 主屏幕（有菜单栏的那块）上的当前空间和全部空间（按系统里从左到右的顺序）
    static func mainDisplay() -> (current: SpaceInfo, all: [SpaceInfo])? {
        guard let api, let list = api.copy(api.main())?.takeRetainedValue() as? [NSDictionary], !list.isEmpty else { return nil }
        let mainUUID = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())
            .map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        // "显示器具有单独的空间"关着时只有一项，标识是 "Main"；开着时每块屏幕一项，标识是屏幕的 UUID
        let display = list.first { d in
            guard let id = d["Display Identifier"] as? String else { return false }
            return id == "Main" || id == mainUUID
        } ?? list[0]
        guard let cur = (display["Current Space"] as? NSDictionary).flatMap(info) else { return nil }
        return (cur, (display["Spaces"] as? [NSDictionary] ?? []).compactMap(info))
    }

    private static func info(_ d: NSDictionary) -> SpaceInfo? {
        guard let id = (d["ManagedSpaceID"] as? Int) ?? (d["id64"] as? Int) else { return nil }
        return SpaceInfo(id: id, uuid: d["uuid"] as? String ?? "", isDesktop: (d["type"] as? Int ?? 0) == 0)
    }
}
