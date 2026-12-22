import Foundation

/// Shared between main app and broadcast extension via App Group.
/// 组名与用户买的证书描述文件一致（group.5b9abdc7768c11f8.1），换证书要改这里和 project.yml 两处 entitlements。
enum Shared {
    static let appGroup = "group.5b9abdc7768c11f8.1"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    enum Key {
        static let timers = "autoTimers"          // JSON [TimerState]
        static let lastTrigger = "lastTrigger"    // [id: epoch]
        static let lastRecognized = "lastRecognized"
        static let broadcastStatus = "broadcastStatus"
    }

    struct TimerState: Codable, Identifiable, Equatable {
        var id: String
        var label: String
        var category: String
        var cooldown: Double
        var startedAt: Double   // epoch
        var endAt: Double       // epoch
        func remaining(at now: Date = Date()) -> Double {
            max(0, endAt - now.timeIntervalSince1970)
        }
    }

    struct KeywordRule {
        var id: String
        var label: String
        var category: String    // 通灵 / 秘卷 / 替身 / 技能
        var cooldown: Double
        var keywords: [String]
    }

    /// OCR 关键词表：画面上出现通灵兽名/秘卷名/替身/奥义字样即自动计时。
    /// 冷却为常用默认值，主 App 里可改手动卡片；自动计时用这里的值。
    static let rules: [KeywordRule] = [
        // 通灵
        .init(id: "sum_gama", label: "蛤蟆仙人", category: "通灵", cooldown: 50, keywords: ["蛤蟆仙人", "蛤蟆吉", "文太", "蛤蟆"]),
        .init(id: "sum_enma", label: "猿魔", category: "通灵", cooldown: 50, keywords: ["猿魔"]),
        .init(id: "sum_katsuyu", label: "蛞蝓", category: "通灵", cooldown: 50, keywords: ["蛞蝓"]),
        .init(id: "sum_dog", label: "忍犬", category: "通灵", cooldown: 45, keywords: ["忍犬", "帕克"]),
        .init(id: "sum_crow", label: "乌鸦", category: "通灵", cooldown: 45, keywords: ["乌鸦"]),
        .init(id: "sum_shark", label: "鲨鱼", category: "通灵", cooldown: 45, keywords: ["鲨鱼"]),
        .init(id: "sum_snake", label: "蓝蛇", category: "通灵", cooldown: 45, keywords: ["蓝蛇", "万蛇", "青蛇"]),
        .init(id: "sum_panda", label: "熊猫", category: "通灵", cooldown: 45, keywords: ["熊猫"]),
        .init(id: "sum_kamaitachi", label: "镰鼬", category: "通灵", cooldown: 40, keywords: ["镰鼬"]),
        .init(id: "sum_sanshouo", label: "山椒鱼", category: "通灵", cooldown: 50, keywords: ["山椒鱼", "井伏"]),
        .init(id: "sum_generic", label: "通灵", category: "通灵", cooldown: 50, keywords: ["通灵之术", "通灵兽"]),
        // 秘卷
        .init(id: "sec_qixuan", label: "风遁·气旋", category: "秘卷", cooldown: 25, keywords: ["气旋"]),
        .init(id: "sec_guidenglong", label: "火遁·鬼灯笼", category: "秘卷", cooldown: 25, keywords: ["鬼灯笼"]),
        .init(id: "sec_shuichongbo", label: "水遁·水冲波", category: "秘卷", cooldown: 25, keywords: ["水冲波"]),
        .init(id: "sec_leidianji", label: "雷遁·雷电击", category: "秘卷", cooldown: 25, keywords: ["雷电击", "雷遁"]),
        .init(id: "sec_tuliuqiang", label: "土遁·土流枪", category: "秘卷", cooldown: 25, keywords: ["土流枪"]),
        .init(id: "sec_yinyu", label: "禁术·阴愈伤灭", category: "秘卷", cooldown: 30, keywords: ["阴愈伤灭"]),
        .init(id: "sec_chakra", label: "查克拉", category: "秘卷", cooldown: 25, keywords: ["查克拉秘卷"]),
        .init(id: "sec_bati", label: "霸体", category: "秘卷", cooldown: 25, keywords: ["霸体秘卷", "霸体"]),
        .init(id: "sec_generic", label: "秘卷", category: "秘卷", cooldown: 25, keywords: ["秘卷"]),
        // 替身 / 奥义
        .init(id: "substitution", label: "替身术", category: "替身", cooldown: 15, keywords: ["替身术", "替身"]),
        .init(id: "ultimate", label: "奥义", category: "技能", cooldown: 30, keywords: ["奥义"]),
    ]

    // MARK: - Timer state storage

    static func loadTimers() -> [TimerState] {
        guard let data = defaults.data(forKey: Key.timers),
              let list = try? JSONDecoder().decode([TimerState].self, from: data)
        else { return [] }
        return list
    }

    static func saveTimers(_ list: [TimerState]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Key.timers)
        }
    }

    /// 识别到关键词时调用。防重复：同一 id 10 秒内只触发一次；
    /// 计时还在走且剩余 > 冷却-10 秒时不重置（名字还挂在画面上时防刷）。
    /// 同时写一条具体的（蛤蟆仙人）和一条对面类别槽（对面通灵），小窗两样都显示。
    @discardableResult
    static func trigger(rule: KeywordRule, now: Date = Date()) -> Bool {
        let epoch = now.timeIntervalSince1970
        var last = defaults.dictionary(forKey: Key.lastTrigger) as? [String: Double] ?? [:]
        if let t = last[rule.id], epoch - t < 10 { return false }

        var timers = loadTimers().filter { $0.endAt > epoch - 5 }
        if let existing = timers.first(where: { $0.id == rule.id }),
           existing.endAt - epoch > rule.cooldown - 10 {
            return false
        }
        last[rule.id] = epoch
        defaults.set(last, forKey: Key.lastTrigger)

        timers.removeAll { $0.id == rule.id }
        timers.append(TimerState(id: rule.id, label: rule.label, category: rule.category,
                                 cooldown: rule.cooldown, startedAt: epoch,
                                 endAt: epoch + rule.cooldown))
        let slotID = "opp_" + rule.category
        timers.removeAll { $0.id == slotID }
        timers.append(TimerState(id: slotID, label: "对面" + rule.category + "·" + rule.label,
                                 category: "对面", cooldown: rule.cooldown,
                                 startedAt: epoch, endAt: epoch + rule.cooldown))
        saveTimers(timers)
        defaults.set(rule.label, forKey: Key.lastRecognized)
        return true
    }

    /// OCR 文本匹配：去掉空格标点后包含关键词即命中，长关键词优先（避免「通灵」抢在「蛤蟆仙人」前）。
    static func matchRules(in text: String) -> [KeywordRule] {
        let cleaned = text.filter { !$0.isWhitespace && !"·・.,，。:：!！?？|/\\-—_()（）[]【】".contains($0) }
        guard !cleaned.isEmpty else { return [] }
        var hits: [KeywordRule] = []
        var hitCategories = Set<String>()
        let sorted = rules.sorted {
            ($0.keywords.map(\.count).max() ?? 0) > ($1.keywords.map(\.count).max() ?? 0)
        }
        for rule in sorted {
            if hitCategories.contains(rule.category) { continue }
            if rule.keywords.contains(where: { cleaned.contains($0) }) {
                hits.append(rule)
                hitCategories.insert(rule.category)
            }
        }
        return hits
    }
}
