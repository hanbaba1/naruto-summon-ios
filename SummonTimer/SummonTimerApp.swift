import SwiftUI
import AVFoundation
import ReplayKit
import UIKit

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

struct BroadcastPickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        // 跟随签名后包名（全能签可能改包名），写死原包名会点选不了。
        if let bundleID = Bundle.main.bundleIdentifier {
            view.preferredExtension = bundleID + ".broadcast"
        }
        view.showsMicrophoneButton = false
        return view
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

struct PiPHostView: UIViewRepresentable {
    let pip: PiPManager
    func makeUIView(context: Context) -> UIView { pip.makeHostView() }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var pip = PiPManager()
    @State private var autoStatus = ""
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
            VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("自动识别（不用点）").font(.headline)
                Text("1. 点红圈开启屏幕广播，选「通灵计时广播」\n2. 点「开启冷却小窗」\n3. 切到游戏，对面放通灵/秘卷/替身/奥义会自动开始计时，小窗显示倒计时")
                    .font(.subheadline)
                HStack(spacing: 16) {
                    BroadcastPickerView().frame(width: 56, height: 56)
                    Text("开启 / 停止屏幕广播").font(.subheadline)
                    Spacer()
                    Button {
                        pip.toggle()
                    } label: {
                        Label(pip.isActive ? "关闭小窗" : "开启冷却小窗",
                              systemImage: pip.isActive ? "pip.exit" : "pip.enter")
                    }.buttonStyle(.borderedProminent)
                }
                PiPHostView(pip: pip).frame(width: 160, height: 90).cornerRadius(8)
                if !autoStatus.isEmpty {
                    Text(autoStatus).font(.footnote).foregroundColor(.secondary)
                }
                if !pip.statusMessage.isEmpty {
                    Text(pip.statusMessage).font(.footnote).foregroundColor(.secondary)
                }
            }.padding()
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
            }
            }.navigationTitle("通灵密卷计时")
        }
        .onReceive(timer) { t in
            now = t
            syncAutoTimers()
            for i in summons.indices {
                if let end = summons[i].end, end <= t {
                    summons[i].end = nil
                    AudioServicesPlaySystemSound(1005)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        }
    }

    /// 把广播扩展自动识别的对面计时同步到手动卡片上。
    private func syncAutoTimers() {
        let timers = Shared.loadTimers()
        let mapping = ["对面通灵": "opp_通灵", "对面秘卷": "opp_秘卷",
                       "对面替身": "opp_替身", "对面奥义": "opp_技能"]
        for i in summons.indices {
            guard let slotID = mapping[summons[i].name],
                  let timer = timers.first(where: { $0.id == slotID }) else { continue }
            let end = Date(timeIntervalSince1970: timer.endAt)
            // 已过期的不回填，否则会被反复清掉又填上、提示音连响。
            if end > Date(), summons[i].end != end { summons[i].end = end }
        }
        let status = Shared.defaults.string(forKey: Shared.Key.broadcastStatus) ?? ""
        let last = Shared.defaults.string(forKey: Shared.Key.lastRecognized) ?? ""
        let text = last.isEmpty ? status : status + " 最近识别：" + last
        if text != autoStatus { autoStatus = text }
    }
}
