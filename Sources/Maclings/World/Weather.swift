import Foundation

// 真实天气：用免费、不要 Key 的 Open-Meteo，城市在菜单里手动选（默认东京），不申请定位权限。
// 每 30 分钟取一次；取不到就保持上一次的结果，一直取不到就当作没有天气（不换装）。
// 调试（debug 编译）：MACLINGS_FAKE_WEATHER=rain|snow|hot|cold|clear 直接假装，不联网。

final class Weather {
    static let shared = Weather()

    enum Sky: String { case clear, cloudy, fog, rain, snow, thunder }

    struct Now: Equatable {
        var sky: Sky
        /// 气温（摄氏度）
        var temp: Double
        var isDay: Bool
    }

    struct City: Equatable {
        var name: String
        var lat: Double
        var lon: Double
    }

    /// 菜单里直接能选的城市
    static let presets: [City] = [
        City(name: "东京", lat: 35.6895, lon: 139.6917),
        City(name: "大阪", lat: 34.6937, lon: 135.5023),
        City(name: "札幌", lat: 43.0618, lon: 141.3545),
        City(name: "福冈", lat: 33.5904, lon: 130.4017),
        City(name: "那霸", lat: 26.2124, lon: 127.6809),
        City(name: "上海", lat: 31.2304, lon: 121.4737),
        City(name: "北京", lat: 39.9042, lon: 116.4074),
        City(name: "台北", lat: 25.0330, lon: 121.5654),
        City(name: "首尔", lat: 37.5665, lon: 126.9780),
    ]

    /// 城市在当前界面语言里的名字：预设城市按坐标认（存的名字是中文），其他城市用地名搜索时的名字
    static func displayName(_ c: City) -> String {
        let names: [String: (String, String)] = [
            "东京": ("Tokyo", "東京"), "大阪": ("Osaka", "大阪"), "札幌": ("Sapporo", "札幌"), "福冈": ("Fukuoka", "福岡"),
            "那霸": ("Naha", "那覇"), "上海": ("Shanghai", "上海"), "北京": ("Beijing", "北京"), "台北": ("Taipei", "台北"),
            "首尔": ("Seoul", "ソウル"),
        ]
        guard let p = presets.first(where: { abs($0.lat - c.lat) < 0.01 && abs($0.lon - c.lon) < 0.01 }),
              let n = names[p.name] else { return c.name }
        return L(p.name, n.0, n.1)
    }

    private(set) var real: Now?
    /// 调试菜单 / 环境变量假装的天气，优先于真实值
    var fake: Now? { didSet { onChange?() } }
    var now: Now? { enabled ? (fake ?? real) : nil }
    var onChange: (() -> Void)?

    private let defaults = UserDefaults.standard
    var enabled: Bool {
        get { defaults.object(forKey: "weather.enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "weather.enabled"); if newValue { refresh() }; onChange?() }
    }
    var city: City {
        get {
            guard let name = defaults.string(forKey: "weather.city") else { return Self.presets[0] }
            return City(name: name, lat: defaults.double(forKey: "weather.lat"), lon: defaults.double(forKey: "weather.lon"))
        }
        set {
            defaults.set(newValue.name, forKey: "weather.city")
            defaults.set(newValue.lat, forKey: "weather.lat")
            defaults.set(newValue.lon, forKey: "weather.lon")
            real = nil
            refresh()
        }
    }

    private var timer: Timer?

    func start() {
        #if DEBUG
        if let f = DevEnv["MACLINGS_FAKE_WEATHER"], let n = Self.fakeNow(f) {
            fake = n
            return
        }
        #endif
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    static func fakeNow(_ s: String) -> Now? {
        switch s {
        case "rain": return Now(sky: .rain, temp: 16, isDay: true)
        case "snow": return Now(sky: .snow, temp: -1, isDay: true)
        case "hot": return Now(sky: .clear, temp: 33, isDay: true)
        case "cold": return Now(sky: .cloudy, temp: 3, isDay: true)
        case "clear": return Now(sky: .clear, temp: 20, isDay: true)
        case "thunder": return Now(sky: .thunder, temp: 22, isDay: true)
        default: return nil
        }
    }

    func refresh() {
        guard enabled else { return }
        let c = city
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        u.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", c.lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", c.lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
        ]
        URLSession.shared.dataTask(with: u.url!) { [weak self] data, _, _ in
            guard let data, let n = Self.parse(data) else { return }
            DispatchQueue.main.async {
                guard let self, self.city == c else { return }
                let changed = self.real != n
                self.real = n
                if Brain.logging { print("天气：\(c.name) \(n.sky.rawValue) \(n.temp)°C"); fflush(stdout) }
                if changed { self.onChange?() }
            }
        }.resume()
    }

    static func parse(_ data: Data) -> Now? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = obj["current"] as? [String: Any],
              let code = (cur["weather_code"] as? NSNumber)?.intValue,
              let temp = (cur["temperature_2m"] as? NSNumber)?.doubleValue else { return nil }
        let day = ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        return Now(sky: sky(code), temp: temp, isDay: day)
    }

    /// WMO 天气代码 → 大类
    static func sky(_ code: Int) -> Sky {
        switch code {
        case 0, 1: return .clear
        case 2, 3: return .cloudy
        case 45, 48: return .fog
        case 51...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95...99: return .thunder
        default: return .cloudy
        }
    }

    /// 按名字查城市（Open-Meteo 的地名搜索），回调在主线程
    enum LookupResult { case found(City), notFound, failed }

    static func lookup(_ name: String, done: @escaping (LookupResult) -> Void) {
        var u = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        u.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "1"),
                        URLQueryItem(name: "language", value: Lang.current.rawValue)]
        URLSession.shared.dataTask(with: u.url!) { data, _, error in
            var city: City?
            if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let r = (obj["results"] as? [[String: Any]])?.first,
               let lat = (r["latitude"] as? NSNumber)?.doubleValue, let lon = (r["longitude"] as? NSNumber)?.doubleValue {
                city = City(name: (r["name"] as? String) ?? name, lat: lat, lon: lon)
            }
            let result: LookupResult = city.map { .found($0) } ?? (data == nil || error != nil ? .failed : .notFound)
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    // MARK: 换装规则（行为层和 Pet 用，绘制器不读这里）

    var raining: Bool { now.map { $0.sky == .rain || $0.sky == .thunder } ?? false }
    var snowing: Bool { now?.sky == .snow }
    /// 晴天白天、28 度以上：戴墨镜
    var sunny: Bool { now.map { $0.sky == .clear && $0.isDay && $0.temp >= 28 } ?? false }
    /// 8 度以下或下雪：围围巾
    var cold: Bool { now.map { $0.temp <= 8 || $0.sky == .snow } ?? false }

    var summary: String {
        let head = L("天气：", "Weather: ", "天気：")
        guard let n = now else { return head + (enabled ? L("还没取到", "not yet", "取得中") : L("已关闭", "off", "オフ")) }
        let sky: String
        switch n.sky.rawValue {
        case "clear": sky = L("晴", "clear", "晴れ")
        case "cloudy": sky = L("多云", "cloudy", "くもり")
        case "fog": sky = L("雾", "foggy", "霧")
        case "rain": sky = L("雨", "rain", "雨")
        case "snow": sky = L("雪", "snow", "雪")
        case "thunder": sky = L("雷雨", "thunderstorm", "雷雨")
        default: sky = ""
        }
        var place = Self.displayName(city)
        #if DEBUG
        if fake != nil { place = "（假装）" }
        #endif
        return head + "\(place) \(sky) \(Int(n.temp.rounded()))°C"
    }
}
