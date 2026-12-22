import SwiftUI
import AVFoundation

struct Summon: Identifiable {
    let id = UUID()
    var name: String
    var category: String
    var cooldown: Double
    var end: Date? = nil
}

@main
struct SummonTimerApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @State private var summons: [Summon] = [
        .init(name: "蛤蟆仙人", category: "通灵", cooldown: 50), .init(name: "猿魔", category: "通灵", cooldown: 50),
        .init(name: "蛞蝓", category: "通灵", cooldown: 50), .init(name: "忍犬", category: "通灵", cooldown: 45),
        .init(name: "乌鸦", category: "通灵", cooldown: 45), .init(name: "鲨鱼", category: "通灵", cooldown: 45),
        .init(name: "蓝蛇", category: "通灵", cooldown: 45), .init(name: "熊猫", category: "通灵", cooldown: 45),
        .init(name: "风遁·气旋", category: "秘卷", cooldown: 25), .init(name: "火遁·鬼灯笼", category: "秘卷", cooldown: 25),
        .init(name: "水遁·水冲波", category: "秘卷", cooldown: 25), .init(name: "雷遁·雷电击", category: "秘卷", cooldown: 25),
        .init(name: "土遁·土流枪", category: "秘卷", cooldown: 25), .init(name: "禁术·阴愈伤灭", category: "秘卷", cooldown: 30),
        .init(name: "替身术", category: "替身", cooldown: 15),
        .init(name: "技能一", category: "技能", cooldown: 8), .init(name: "技能二", category: "技能", cooldown: 12),
        .init(name: "奥义", category: "技能", cooldown: 30),
        .init(name: "对面通灵", category: "对面", cooldown: 50), .init(name: "对面秘卷", category: "对面", cooldown: 25),
        .init(name: "对面替身", category: "对面", cooldown: 15), .init(name: "对面技能一", category: "对面", cooldown: 8),
        .init(name: "对面技能二", category: "对面", cooldown: 12), .init(name: "对面奥义", category: "对面", cooldown: 30),
    ]
    @State private var now = Date()
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        NavigationView {
            ScrollView {
                ForEach(["对面", "通灵", "秘卷", "替身", "技能"], id: \.self) { cat in
                    Text(cat).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach($summons.filter { $0.wrappedValue.category == cat }) { $s in
                        VStack(spacing: 8) {
                            Text(s.name).font(.headline)
                            let left = max(0, (s.end ?? now).timeIntervalSince(now))
                            Text(left > 0 ? String(format: "%.1f", left) : "就绪")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundColor(left > 0 ? .orange : .green)
                            HStack {
                                Text("冷却")
                                TextField("秒", value: $s.cooldown, format: .number)
                                    .keyboardType(.numberPad).frame(width: 50).textFieldStyle(.roundedBorder)
                                Text("秒")
                            }.font(.caption)
                            HStack {
                                Button("释放") { s.end = Date().addingTimeInterval(s.cooldown) }
                                    .buttonStyle(.borderedProminent)
                                Button("重置") { s.end = nil }.buttonStyle(.bordered)
                            }
                        }.padding().background(Color(.secondarySystemBackground)).cornerRadius(16)
                    }
                    }.padding(.horizontal)
                }
            }.navigationTitle("通灵密卷计时")
        }
        .onReceive(timer) { t in
            now = t
            for i in summons.indices {
                if let end = summons[i].end, end <= t {
                    summons[i].end = nil
                    AudioServicesPlaySystemSound(1005)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        }
    }
}
