import SwiftUI

// 게임 위 오버레이: OP.GG 윈도우판(stratum)과 같은 값 — 짙은 회색 창, 1px 흰 8% 테두리, 작은 모서리, 12px 글자.
// 기능마다 창 하나(추천 빌드·골드 비교·게임 정보)가 화면 왼쪽 위에 24px 여백으로 세로로 쌓이고, 증강체는 카드 위 띠
enum OV {
    static func hex(_ v: UInt32) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    static let bg = hex(0x18181A)
    static let box = Color.white.opacity(0.04)
    static let stroke = Color.white.opacity(0.08)
    static let teal = hex(0x00BBA3)
    static let blue = hex(0x0093FF)
    static let red = hex(0xE84057)
    static let gold = hex(0xEB9C00)
    static let sub = hex(0x9E9EB1)

    static func grade(_ t: String) -> Color {
        ["OP": red, "S": hex(0xFF8200), "A": blue, "B": teal, "C": Color(white: 0.7), "D": Color(white: 0.45)][t] ?? Color(white: 0.45)
    }
    static func pct(_ v: Double?) -> String { v.map { String(format: "%.1f%%", $0 * 100) } ?? "-" }
}

// 전체 화면 층(클릭은 게임으로 통과): 증강체 카드 위 띠만
struct OverlayView: View {
    @ObservedObject var model: Model
    @AppStorage("scale") var scale = 1.0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 가장 좋은 등급(OP > S > A) 하나에 추천 표시
                let rank = { (t: String) in AugmentOCR.order.firstIndex(of: t) ?? 99 }
                let best = model.augments.filter { rank($0.tier) <= 2 }.min { rank($0.tier) < rank($1.tier) }
                ShopMarks(cards: model.shop, size: geo.size)
                ForEach(model.augments) { a in
                    AugmentBand(hit: a, recommended: a.id == best?.id, scale: scale, width: geo.size.height * 0.278)  // OP.GG 카드 폭 292 ÷ 게임 높이 1050
                        // shortcut: 카드 위치는 이름 줄에서 화면 높이 비율로 추정(롤 증강체 카드 기준, 3440×1440 에서 잼), TFT 카드는 어긋날 수 있음
                        .position(x: a.box.midX * geo.size.width,
                                  y: (1 - a.box.midY) * geo.size.height - geo.size.height * 0.226 - 30 * scale)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// 정보 창 하나(kind)마다 따로 된 작은 창. 제목 줄을 끌면 그 창만 이동, ≡ 로 설정 창 열기
struct PanelsView: View {
    @ObservedObject var model: Model
    let kind: String  // build·gold·info·tft·lines·settings
    @AppStorage("showPanel") var showPanel = true
    @AppStorage("opacity") var opacity = 0.7
    @AppStorage("scale") var scale = 1.0
    @AppStorage("overlaySettingsOpen") var settingsOpen = false

    static let kinds = ["build", "gold", "info", "tft", "lines", "settings", "skill"]

    var body: some View {
        Group {
            if showPanel { content }
        }
        .foregroundStyle(.white)
        .fixedSize()  // 창 크기를 내용에 맞춤
    }

    @ViewBuilder var content: some View {
        switch kind {
        case "settings":
            if settingsOpen { Panel(title: "오버레이 설정", scale: scale, opacity: opacity, kind: kind) { OverlaySettings(scale: scale) } }
        case "build":
            if let c = model.card { Panel(title: "추천 빌드", scale: scale, opacity: opacity, kind: kind, width: 256) { BuildPanel(info: c, scale: scale) } }
        case "skill":
            if let c = model.card, let o = (c.data["skills"] as? [String: Any])?["order"] as? [String],
               let next = League.nextSkill(level: c.level, spent: c.spent, order: o) {
                Panel(title: "", scale: scale, opacity: opacity, kind: kind, width: 180) { SkillHint(next: next, level: c.level, after: Array(o.dropFirst(c.spent + 1).prefix(3)), scale: scale) }
            }
        case "gold":
            if model.card != nil, let g = model.gold { Panel(title: "골드 비교", scale: scale, opacity: opacity, kind: kind, width: 264) { GoldPanel(gold: g, scale: scale) } }
        case "info":
            if model.card != nil, !model.info.isEmpty {
                Panel(title: "게임 정보", scale: scale, opacity: opacity, kind: kind, width: 256) {
                    VStack(alignment: .leading, spacing: 6 * scale) {
                        ForEach(model.info, id: \.self) { Text($0).font(.system(size: 11 * scale, weight: .medium)) }
                    }
                }
            }
        case "tft":
            if model.card == nil, model.tftDeck != nil {
                Panel(title: "", scale: scale, opacity: opacity, kind: kind, width: 536, bg: .black, pad: 16) { TFTDeckPanel(model: model, scale: scale) }
            }
        default:  // lines: TFT 시너지(그림), 로딩·메타 덱·오류 같은 글줄
            if model.card == nil, let syn = model.synergy {
                Panel(title: "🧩 내 시너지", scale: scale, opacity: opacity, kind: kind, width: 340) { SynergyPanel(mine: syn.mine, near: syn.near, scale: scale) }
            } else if model.card == nil, !model.lines.isEmpty {
                Panel(title: model.lines.first ?? "", scale: scale, opacity: opacity, kind: kind) {
                    VStack(alignment: .leading, spacing: 6 * scale) {
                        ForEach(Array(model.lines.dropFirst().enumerated()), id: \.offset) { Text($1).font(.system(size: 11 * scale, weight: .medium)) }
                    }
                }
            }
        }
    }
}

// 오버레이 안 설정: 켜고 끄기, 창·배지 보이기, 배경 진하기, 크기, 위치 처음으로
struct OverlaySettings: View {
    let scale: Double
    @AppStorage("overlayOn") var overlayOn = true
    @AppStorage("showAugments") var showAugments = true
    @AppStorage("opacity") var opacity = 0.7
    @AppStorage("scale") var scaleSetting = 1.0
    var body: some View {
        let s = CGFloat(scale)
        VStack(alignment: .leading, spacing: 8 * s) {
            Toggle("오버레이 켜기", isOn: $overlayOn)
            Toggle("증강체 배지", isOn: $showAugments)
            HStack { Text("배경 진하기").frame(width: 70 * s, alignment: .leading); Slider(value: $opacity, in: 0.2...1) }
            HStack { Text("크기").frame(width: 70 * s, alignment: .leading); Slider(value: $scaleSetting, in: 0.7...1.4) }
            Button("위치 처음으로") { (NSApp.delegate as? App)?.resetPanelPosition() }
            Text("Shift+Tab: 조작 모드 켜고 끄기 · 끈 오버레이는 메뉴바 ◈ 에서").font(.system(size: 10 * s)).foregroundStyle(OV.sub)
        }
        .font(.system(size: 11 * s, weight: .medium))
        .toggleStyle(.switch).controlSize(.small)
    }
}

// 창 하나: 제목 줄(끌면 이 창만 이동, ≡ 설정 버튼) + 내용
struct Panel<C: View>: View {
    let title: String, scale: Double, opacity: Double
    var kind = ""
    var width: CGFloat = 300  // 덱 정보(배치도 3개)는 넓게
    var bg = OV.bg  // TFT 덱 창은 OP.GG처럼 검정
    var pad: CGFloat = 12
    @ViewBuilder let content: C
    @AppStorage("overlaySettingsOpen") var settingsOpen = false
    @AppStorage("overlayInteract") var interact = false  // Shift+Tab 조작 모드: 이때만 클릭·끌기를 받음
    var s: CGFloat { CGFloat(scale) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * s) {
            // 제목 없는 창(TFT 덱)은 조작 모드에서만 끌기 줄을 보이고, 평소엔 오른쪽 위에 안내만
            if !title.isEmpty || interact { header } else { HStack { Spacer(); hint } }
            content
        }
        .padding(pad * s)
        .frame(width: width * s, alignment: .leading)
        .background(bg.opacity(opacity), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(interact ? OV.gold.opacity(0.8) : bg == .black ? .clear : OV.stroke))
    }

    // 평소엔 클릭이 게임으로 통과하므로, 누르려면 무엇을 해야 하는지 작게 알려 줌
    var hint: some View {
        Text("⇧Tab 눌러 조작").font(.system(size: 10 * s, weight: .semibold)).foregroundStyle(OV.sub)
    }

    var header: some View {
            HStack(spacing: 6 * s) {
                Text(title).font(.system(size: 13 * s, weight: .bold))
                Spacer()
                if !kind.isEmpty && interact {
                    Button { settingsOpen.toggle() } label: {
                        Text(settingsOpen ? "✕" : "≡").font(.system(size: 14 * s, weight: .bold)).foregroundStyle(OV.sub)
                            .frame(width: 22 * s, height: 22 * s).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                } else if !interact { hint }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { _ in (NSApp.delegate as? App)?.dragPanel(kind) }
                .onEnded { _ in (NSApp.delegate as? App)?.endPanelDrag(kind) })
    }
}

// 창 안의 구역 상자
struct Box<C: View>: View {
    let title: String?, scale: Double
    var trailing: String? = nil
    @ViewBuilder let content: C
    var s: CGFloat { CGFloat(scale) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * s) {
            if let title {
                HStack {
                    Text(title).foregroundStyle(OV.sub)
                    Spacer()
                    if let trailing { Text(trailing) }
                }.font(.system(size: 11 * s, weight: .bold))
            }
            content
        }
        .padding(10 * s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OV.box, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(OV.stroke))
    }
}

// WR 59.1% 같은 알약 표시
struct Chip: View {
    let label: String, value: String, scale: Double
    var accent = false
    var body: some View {
        let s = CGFloat(scale)
        (Text(label + " ").foregroundColor(accent ? OV.teal : OV.sub) + Text(value))
            .font(.system(size: 11 * s, weight: .bold))
            .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
            .background(OV.box, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(accent ? OV.teal.opacity(0.6) : OV.stroke))
    }
}

struct BuildPanel: View {
    struct Info { let key: String, name: String, position: String, data: [String: Any]; var level = 0, spent = 0 }
    let info: Info
    var scale: Double = 1
    @ObservedObject private var dd = DDragon.shared

    var s: CGFloat { CGFloat(scale) }
    var d: [String: Any] { info.data }
    var stats: [String: Any]? { (d["summary"] as? [String: Any])?["average_stats"] as? [String: Any] }
    var core: [String: Any] { d["core_items"] as? [String: Any] ?? [:] }
    var fourth: [[String: Any]] { d["fourth_items"] as? [[String: Any]] ?? [] }
    func names(_ x: [String: Any]?) -> [String] { x?["ids_names"] as? [String] ?? [] }
    func wr(_ x: [String: Any]) -> Double? { (x["win"] as? Double).flatMap { w in (x["play"] as? Double).map { $0 > 0 ? w / $0 : 0 } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * s) {
            HStack(spacing: 10 * s) {
                Icon(url: dd.championById(info.key), size: 38 * s)
                VStack(alignment: .leading, spacing: 3 * s) {
                    HStack(spacing: 6 * s) {
                        Text(info.name).font(.system(size: 14 * s, weight: .bold))
                        if let t = stats?["tier"] as? Double {
                            Text("\(Int(t))티어").font(.system(size: 10 * s, weight: .bold))
                                .padding(.horizontal, 5 * s).padding(.vertical, 2 * s)
                                .background(Theme.tier(Int(t)), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    Text([LoLView.lanes.first { $0.0 == info.position }?.1 ?? "무작위 총력전",
                          (stats?["rank"] as? Double).map { "\(Int($0))위" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11 * s)).foregroundStyle(OV.sub)
                }
            }
            Box(title: "추천 빌드", scale: scale) {
                HStack(spacing: 6 * s) {
                    Chip(label: "WR", value: OV.pct(wr(core)), scale: scale, accent: true)
                    Chip(label: "PR", value: OV.pct(core["pick_rate"] as? Double), scale: scale)
                }
                items(names(core) + names(fourth.first).prefix(1), size: 30, arrows: true)
            }
            if fourth.count > 1 {
                Box(title: "다른 빌드", scale: scale) {
                    ForEach(Array(fourth.dropFirst().prefix(3).enumerated()), id: \.offset) { _, f in
                        HStack(spacing: 4 * s) {
                            items(names(core) + names(f), size: 22)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1 * s) {
                                Text("WR " + OV.pct(wr(f)))
                                Text("PR " + OV.pct(f["pick_rate"] as? Double)).foregroundStyle(OV.sub)
                            }.font(.system(size: 10 * s, weight: .bold))
                        }
                    }
                }
            }
            Box(title: "시작 · 신발 · 스펠", scale: scale) {
                HStack(spacing: 4 * s) {
                    items(names(d["starter_items"] as? [String: Any]) + names(d["boots"] as? [String: Any]), size: 24)
                    ForEach(((d["summoner_spells"] as? [String: Any])?["ids_names"] as? [Double] ?? []).map(Int.init), id: \.self) {
                        Icon(url: dd.spell($0), size: 24 * s)
                    }
                }
            }
            if let r = d["runes"] as? [String: Any] {
                Box(title: "룬", scale: scale) {
                    HStack(spacing: 4 * s) {
                        ForEach((r["primary_rune_names"] as? [String] ?? []) + (r["secondary_rune_names"] as? [String] ?? []), id: \.self) {
                            Icon(url: dd.rune($0), size: 24 * s)
                        }
                    }
                }
            }
            if let o = (d["skills"] as? [String: Any])?["order"] as? [String] {
                let master = (d["skill_masteries"] as? [String: Any])?["ids"] as? [String] ?? []
                Box(title: "스킬", scale: scale, trailing: master.isEmpty ? nil : master.joined(separator: " › ")) {
                    HStack(spacing: 2 * s) {
                        ForEach(Array(o.prefix(15).enumerated()), id: \.offset) { i, k in
                            Text(k).font(.system(size: 9 * s, weight: .bold)).frame(width: 15 * s, height: 15 * s)
                                .background(k == "R" ? OV.teal.opacity(0.8) : OV.box, in: RoundedRectangle(cornerRadius: 3))
                                .opacity(i < info.spent ? 0.35 : 1)  // 이미 찍은 칸은 흐리게
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(i == info.spent && info.level > info.spent ? OV.gold : .clear, lineWidth: 1.5))
                        }
                    }
                }
            }
        }
    }

    func items(_ names: [String], size: CGFloat, arrows: Bool = false) -> some View {
        HStack(spacing: 4 * s) {
            ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                if i > 0 && arrows { Text("▸").font(.system(size: 9 * s)).foregroundStyle(OV.teal) }
                Icon(url: dd.item(n), size: size * s)
            }
        }
    }
}

// 레벨업해서 남은 스킬 포인트가 있을 때만: 지금 올릴 스킬 크게, 그다음 몇 개 작게
struct SkillHint: View {
    let next: String, level: Int, after: [String]
    var scale: Double = 1
    var s: CGFloat { CGFloat(scale) }

    var body: some View {
        HStack(spacing: 10 * s) {
            Text(next).font(.system(size: 22 * s, weight: .heavy)).frame(width: 38 * s, height: 38 * s)
                .background(next == "R" ? OV.teal : OV.blue, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3 * s) {
                Text("Lv \(level) · \(next) 올리기").font(.system(size: 12 * s, weight: .bold))
                if !after.isEmpty { Text("다음 " + after.joined(separator: " › ")).font(.system(size: 10 * s)).foregroundStyle(OV.sub) }
            }
        }
    }
}

struct GoldPanel: View {
    let gold: League.Gold
    var scale: Double = 1
    @ObservedObject private var dd = DDragon.shared
    var s: CGFloat { CGFloat(scale) }

    var body: some View {
        let diff = gold.blue - gold.red
        VStack(alignment: .leading, spacing: 8 * s) {
            Box(title: "팀 골드", scale: scale) {
                HStack(spacing: 8 * s) {
                    team("블루", gold.blue, OV.blue, .leading)
                    Text((diff >= 0 ? "◂ " : "") + "\(abs(diff))" + (diff < 0 ? " ▸" : ""))
                        .font(.system(size: 12 * s, weight: .bold)).foregroundStyle(diff >= 0 ? OV.blue : OV.red)
                    team("레드", gold.red, OV.red, .trailing)
                }
                bar(gold.blue, gold.red, height: 6)
            }
            Box(title: "라인별 골드", scale: scale, trailing: diff == 0 ? nil : diff > 0 ? "블루 우세" : "레드 우세") {
                ForEach(Array(gold.lanes.enumerated()), id: \.offset) { _, l in
                    HStack(spacing: 6 * s) {
                        Icon(url: dd.championById(l.blueKey), size: 20 * s)
                        VStack(spacing: 2 * s) {
                            HStack {
                                Text("\(l.blueGold)").foregroundStyle(OV.blue)
                                Spacer()
                                Text("\(l.redGold)").foregroundStyle(OV.red)
                            }.font(.system(size: 10 * s, weight: .bold))
                            bar(l.blueGold, l.redGold, height: 3)
                        }
                        Icon(url: dd.championById(l.redKey), size: 20 * s)
                    }
                }
            }
        }
    }

    func team(_ name: String, _ g: Int, _ c: Color, _ align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2 * s) {
            Text(name).font(.system(size: 10 * s, weight: .bold)).foregroundStyle(c)
            Text("\(g)").font(.system(size: 17 * s, weight: .heavy))
        }
        .padding(8 * s).frame(maxWidth: .infinity, alignment: Alignment(horizontal: align, vertical: .center))
        .background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(c.opacity(0.5)))
    }

    func bar(_ a: Int, _ b: Int, height: CGFloat) -> some View {
        GeometryReader { g in
            let f = a + b == 0 ? 0.5 : CGFloat(a) / CGFloat(a + b)
            HStack(spacing: 0) {
                OV.blue.frame(width: g.size.width * f)
                OV.red
            }.clipShape(Capsule())
        }.frame(height: height * s)
    }
}

// 증강체 카드 위 띠: 아이콘 · 이름(추천) · 한 줄 평 · 등급 칸
// 증강체 카드: OP.GG tft-augments 와 같은 짜임 — [등급 24][아이콘 24][이름 12 굵게][추천 금색 알약], 추천이면 금색 테두리 + 이유 띠
struct AugmentBand: View {
    let hit: AugmentHit, recommended: Bool, scale: Double, width: CGFloat
    var s: CGFloat { CGFloat(scale) }
    var graded: Bool { AugmentOCR.order.contains(hit.tier) }
    static let gold = OV.hex(0xF2C94C)
    var body: some View {
        VStack(alignment: .leading, spacing: 12 * s) {
            HStack(spacing: 8 * s) {
                Text(graded ? hit.tier : "-").font(.system(size: 12 * s, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(.black)
                    .frame(width: 24 * s, height: 24 * s)
                    .background(graded ? OV.grade(hit.tier) : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 4 * s))
                if hit.icon != nil { Icon(url: hit.icon, size: 24 * s).clipShape(RoundedRectangle(cornerRadius: 4 * s)) }
                Text(hit.name).font(.system(size: 12 * s, weight: .bold)).lineLimit(1).opacity(graded ? 1 : 0.5)
                Spacer(minLength: 0)
                if recommended {
                    Text("추천").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(OV.hex(0x1A1306))
                        .padding(.horizontal, 6 * s).padding(.vertical, 1 * s)
                        .background(Self.gold, in: RoundedRectangle(cornerRadius: 4 * s))
                }
            }
            // 이유 띠: 우리 추천은 덱 궁합이 아니라 등급 기준이라 그 근거를 적음
            let why = [hit.note, hit.blurb].filter { !$0.isEmpty }.joined(separator: " · ")
            if recommended || !why.isEmpty {
                Text(why.isEmpty ? "세 장 중 등급이 가장 높아요" : why).font(.system(size: 11 * s, weight: .bold)).lineLimit(1)
                    .foregroundStyle(recommended ? Self.gold : OV.sub)
                    .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(recommended ? Self.gold.opacity(0.12) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 4 * s))
            }
        }
        .foregroundStyle(.white)
        .padding(12 * s)
        .frame(width: width)
        .background(.black, in: RoundedRectangle(cornerRadius: 8 * s))
        .overlay(RoundedRectangle(cornerRadius: 8 * s).stroke(recommended ? Self.gold : .black.opacity(0.9), lineWidth: 2))
    }
}

// TFT 덱 배치도: 4줄 × 7칸 육각 보드.
// 단계 = 레벨 4~10(OP.GG 웹 빌드업, 있으면) 또는 레벨 5(early)·7(middle), 그리고 최종(units, 아이템 포함)
struct TFTBoard: View {
    struct Unit { let key: String, x: Int, y: Int, items: [String], stars: Int; var icon: URL? = nil, cost: Int? = nil, role: String? = nil, priority: Int? = nil }
    // OP.GG 아이템 우선순위: 아이템 먼저 줄 순서(priority 1부터, 없는 유닛은 뒤)
    static func byPriority(_ us: [Unit]) -> [Unit] { us.enumerated().sorted { ($0.1.priority ?? 99, $0.0) < ($1.1.priority ?? 99, $1.0) }.map(\.1) }
    static func roleLabel(_ r: String?) -> String? { ["carry": "캐리", "tank": "탱커"][r ?? ""] }
    // 시너지: 공식 자료는 numUnits, 웹 빌드업은 count·imageUrl. style 0 비활성·1 브론즈·2 실버·3 골드·4 이상 프리즘
    struct Trait { let key: String, count: Int, style: Int; var icon: URL? = nil }
    // 레벨마다 가장 많이 쓰인 배치(units·traits) + OP.GG 처럼 후보 여러 개(판 수·라운드 승률)
    struct Variant { let units: [Unit]; let traits: [Trait]; let play: Int; let win: Int }
    typealias BuildUp = [Int: (units: [Unit], traits: [Trait], variants: [Variant])]

    static func trait(_ t: [String: Any]) -> Trait? {
        guard let k = t["key"] as? String else { return nil }
        return Trait(key: k, count: (t["count"] ?? t["numUnits"]) as? Int ?? 0, style: t["style"] as? Int ?? 0, icon: (t["imageUrl"] as? String).flatMap(URL.init))
    }

    // 켜진 시너지만, 높은 단계·많은 개수 순
    static func traits(_ deck: [String: Any], stage: String, buildUp: BuildUp? = nil) -> [Trait] {
        let all: [Trait]
        if let l = Int(stage) { all = buildUp?[l]?.traits ?? [] }
        else { all = ((stage == "final" ? deck["traits"] : (deck[stage] as? [String: Any])?["traits"]) as? [[String: Any]] ?? []).compactMap(trait) }
        return all.filter { $0.style > 0 }.sorted { ($0.style, $0.count) > ($1.style, $1.count) }
    }

    static func label(_ stage: String) -> String { Int(stage).map { "Lv.\($0)" } ?? ["early": "레벨 5", "middle": "레벨 7", "final": "최종"][stage] ?? stage }

    static func stages(_ b: BuildUp?) -> [(String, String)] {
        guard let b, !b.isEmpty else { return [("early", "레벨 5"), ("middle", "레벨 7"), ("final", "최종")] }
        return b.keys.sorted().map { ("\($0)", "Lv.\($0)") } + [("final", "최종")]
    }

    // OP.GG 유닛 하나. 공식 자료는 key·tier, 초·중반은 characterId, 웹 빌드업은 key·star·imageUrl
    static func unit(_ u: [String: Any]) -> Unit? {
        guard let k = (u["key"] ?? u["characterId"]) as? String else { return nil }
        let c = u["cell"] as? [String: Any], x = c?["x"] as? Int ?? 0, y = c?["y"] as? Int ?? 0  // 0 = 자리 정보 없음
        return Unit(key: k, x: x, y: y, items: (u["items"] as? [Any] ?? []).compactMap { $0 as? String },
                    stars: (u["tier"] ?? u["star"]) as? Int ?? 0, icon: (u["imageUrl"] as? String).flatMap(URL.init), cost: u["cost"] as? Int,
                    role: u["role"] as? String, priority: u["priority"] as? Int)
    }

    static func units(_ deck: [String: Any], stage: String, buildUp: BuildUp? = nil) -> [Unit] {
        if let l = Int(stage) { return buildUp?[l]?.units ?? [] }
        let list = stage == "final" ? deck["units"] as? [[String: Any]] : (deck[stage] as? [String: Any])?["units"] as? [[String: Any]]
        var out = (list ?? []).compactMap(unit)
        // 새 시즌 덱은 자리(cell)가 비어 오기도 함 → 빈칸에 앞줄부터 차례로 놓아 유닛이라도 보이게
        var free = [4, 3, 2, 1].flatMap { y in (1...7).map { (x: $0, y: y) } }.filter { p in !out.contains { $0.x == p.x && $0.y == p.y } }
        for i in out.indices where out[i].x == 0 && !free.isEmpty {
            let p = free.removeFirst(), u = out[i]
            out[i] = Unit(key: u.key, x: p.x, y: p.y, items: u.items, stars: u.stars, icon: u.icon, cost: u.cost, role: u.role, priority: u.priority)
        }
        return out
    }

    // 덱 이름 밑 표시: 난이도(1 쉬움·2 보통·3 어려움), 리롤 레벨(⟳ Lv 8)
    static func badges(_ deck: [String: Any]) -> [(String, Color, Color)] {
        let b = Dictionary((deck["badge"] as? [[String: Any]] ?? []).compactMap { x in (x["key"] as? String).map { ($0, x["value"]) } }, uniquingKeysWith: { a, _ in a })
        var out: [(String, Color, Color)] = []
        if let r = b["reroll"] as? Int { out.append(("↻ 리롤 \(r)", OV.teal, OV.hex(0x153E3A))) }
        if let d = b["difficulty"] as? Int, let t = [1: ("쉬움", OV.hex(0x75A254), OV.hex(0x243E20)), 2: ("보통", OV.gold, OV.hex(0x3E3420)),
                                                       3: ("어려움", OV.red, OV.hex(0x3E2026))][d] { out.append(t) }
        return out
    }

    // 지금 레벨에 맞는 단계 (오버레이는 눌러 고를 수 없어서)
    static func stage(forLevel l: Int?, buildUp: BuildUp? = nil) -> String {
        guard let l else { return "final" }
        if let b = buildUp, let lv = b.keys.sorted().last(where: { $0 <= max(l, b.keys.min() ?? l) }) { return "\(lv)" }
        return l <= 5 ? "early" : l <= 7 ? "middle" : "final"
    }

    let units: [Unit]
    var cell: CGFloat = 34
    @ObservedObject private var dd = DDragon.shared

    static func costColor(_ c: Int?) -> Color {
        [1: OV.hex(0x9AA4AF), 2: OV.hex(0x00AE0A), 3: OV.hex(0x0093FF), 4: OV.hex(0xE537A2), 5: OV.hex(0xEB9C00),
         6: OV.hex(0xDBFFC3), 7: OV.hex(0xBC7BF6)][c ?? 0] ?? Color(white: 0.4)
    }

    var body: some View {
        let gap = cell * 0.12, rowH = cell * 1.32
        VStack(alignment: .leading, spacing: 0) {
            // OP.GG 좌표는 y=1 이 맨 아래(내 쪽) 줄, 홀수 줄이 반 칸 밀림 (OP.GG 앱 배치표와 같은 모양)
            ForEach([4, 3, 2, 1], id: \.self) { y in
                HStack(spacing: gap) {
                    ForEach(1...7, id: \.self) { x in slot(units.first { $0.x == x && $0.y == y }) }
                }
                .padding(.leading, y % 2 == 1 ? (cell * Self.hexW + gap) / 2 : 0)
                .frame(height: rowH, alignment: .top)
            }
        }
    }

    func slot(_ u: Unit?) -> some View {
        ZStack(alignment: .bottom) {
            Hex().fill(OV.box).overlay(Hex().stroke(OV.stroke))
            if let u {
                Icon(url: u.icon ?? dd.tftUnit(u.key), size: cell * 0.86)
                    .clipShape(Hex())
                    .tftInfo(u.key, items: u.items)
                    .overlay(Hex().stroke(Self.costColor(u.cost ?? dd.tftCost[u.key]), lineWidth: 2))
                    .frame(maxHeight: .infinity, alignment: .center)
                if u.stars > 1 {
                    Text(String(repeating: "★", count: u.stars)).font(.system(size: cell * 0.2)).foregroundStyle(.yellow)
                        .frame(maxHeight: .infinity, alignment: .top).offset(y: -cell * 0.14)
                }
                // 덱에 아이템이 없는 유닛은 OP.GG 에서 가장 많이 쓴 조합을 흐리게
                let shown = u.items.isEmpty ? dd.tftBuilds[u.key]?.first?.items ?? [] : u.items
                HStack(spacing: 1) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { Icon(url: dd.tftItems[$1]?.icon, size: cell * 0.3) }
                }.offset(y: cell * 0.2).opacity(u.items.isEmpty ? 0.6 : 1)
            }
        }
        .frame(width: cell * Self.hexW, height: cell)
    }
    static let hexW = 3.squareRoot() / 2  // 정육각형 폭/높이
}

// 시너지 줄: 단계 색 육각형 안에 아이콘 + 개수 (names 면 이름도)
struct TraitRow: View {
    let traits: [TFTBoard.Trait]
    var size: CGFloat = 24
    var names = false
    @ObservedObject private var dd = DDragon.shared

    static func color(_ style: Int) -> Color {
        [1: Color(red: 0.72, green: 0.45, blue: 0.27), 2: Color(white: 0.72), 3: Color(red: 0.95, green: 0.75, blue: 0.25)][style]
            ?? Color(red: 0.75, green: 0.5, blue: 1)
    }

    var body: some View {
        HStack(spacing: size * 0.3) {
            ForEach(Array(traits.enumerated()), id: \.offset) { _, t in
                HStack(spacing: size * 0.15) {
                    ZStack {
                        Hex().fill(Self.color(t.style))
                        WebImage(url: t.icon ?? dd.tftTraitIcon(t.key)).colorMultiply(.black).opacity(0.85)
                            .frame(width: size * 0.62, height: size * 0.62)
                    }.frame(width: size, height: size)
                    Text(names ? "\(dd.tftNames[t.key] ?? t.key) \(t.count)" : "\(t.count)")
                        .font(.system(size: size * 0.45, weight: .bold)).fixedSize()
                }
            }
        }
        .fixedSize()  // 좁은 칸에서 개수 숫자가 눌려 사라지지 않게
    }
}

struct DeckBadges: View {
    let deck: [String: Any]
    var scale: Double = 1
    var body: some View {
        let s = CGFloat(scale)
        HStack(spacing: 5 * s) {
            ForEach(Array(TFTBoard.badges(deck).enumerated()), id: \.offset) { _, b in
                Text(b.0).font(.system(size: 11 * s, weight: .bold)).foregroundStyle(b.1)
                    .padding(.horizontal, 7 * s).frame(height: 18 * s)
                    .background(b.2, in: Capsule())
                    .overlay(Capsule().stroke(b.1 == OV.teal ? OV.teal.opacity(0.7) : .clear))
            }
        }
    }
}

struct Hex: Shape {
    func path(in r: CGRect) -> Path {
        // 칸 비율과 상관없이 정육각형(폭 = 높이 × √3/2)을 가운데에 — 늘이면 찌그러져 보임
        let h = min(r.height, r.width * 2 / 3.squareRoot()), w = h * 3.squareRoot() / 2
        let x0 = r.midX - w / 2, y0 = r.midY - h / 2
        return Path { p in
            p.move(to: CGPoint(x: x0 + w / 2, y: y0))
            p.addLine(to: CGPoint(x: x0 + w, y: y0 + h * 0.25)); p.addLine(to: CGPoint(x: x0 + w, y: y0 + h * 0.75))
            p.addLine(to: CGPoint(x: x0 + w / 2, y: y0 + h)); p.addLine(to: CGPoint(x: x0, y: y0 + h * 0.75)); p.addLine(to: CGPoint(x: x0, y: y0 + h * 0.25))
            p.closeSubpath()
        }
    }
}

// TFT 챔피언에 마우스를 올리면 뜨는 정보 카드 (코스트·시너지·스킬·스탯·이 덱 추천 아이템)
final class HoverFlag: ObservableObject { @Published var on = false }

struct TFTInfoHover: ViewModifier {
    let key: String, items: [String]
    @StateObject private var h = HoverFlag()
    func body(content: Content) -> some View {
        content.onHover { h.on = $0 }
            .popover(isPresented: $h.on, arrowEdge: .trailing) { TFTChampCard(key: key, items: items) }
    }
}

extension View {
    func tftInfo(_ key: String, items: [String] = []) -> some View { modifier(TFTInfoHover(key: key, items: items)) }
}

struct TFTChampCard: View {
    let key: String, items: [String]
    @ObservedObject private var dd = DDragon.shared

    // CDragon 설명은 <태그>·%i:아이콘%·@변수@ 가 섞여 있고 변수 값은 비어 와서 수치는 "?" 로 둔다
    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\\n", with: "\n").replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "%i:[^%]+%", with: "", options: .regularExpression)
            .replacingOccurrences(of: "@[^@]+@", with: "?", options: .regularExpression)
    }

    var body: some View {
        let c = dd.tftChamps[key] ?? [:]
        let cost = c["cost"] as? Int ?? dd.tftCost[key]
        let ab = c["ability"] as? [String: Any] ?? [:]
        let st = c["stats"] as? [String: Any] ?? [:]
        func n(_ k: String, _ f: String = "%.0f") -> String { (st[k] as? Double).map { String(format: f, $0) } ?? "-" }
        let stats = [("체력", n("hp")), ("공격력", n("damage")), ("방어력", n("armor")), ("마법 저항력", n("magicResist")),
                     ("공격 속도", n("attackSpeed", "%.2f")), ("사거리", n("range")), ("마나", "\(n("initialMana"))/\(n("mana"))")]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Icon(url: dd.tftUnit(key), size: 44)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(TFTBoard.costColor(cost), lineWidth: 2))
                VStack(alignment: .leading, spacing: 4) {
                    Text(dd.tftNames[key] ?? key).font(.system(size: 15, weight: .bold))
                    HStack(spacing: 6) {
                        if let cost { Text("\(cost)골드").font(.system(size: 11, weight: .bold)).foregroundStyle(TFTBoard.costColor(cost)) }
                        ForEach(c["traits"] as? [String] ?? [], id: \.self) { t in
                            HStack(spacing: 3) {
                                WebImage(url: dd.traitKey(t).flatMap(dd.tftTraitIcon)).frame(width: 14, height: 14)
                                Text(t).font(.system(size: 11))
                            }
                        }
                    }
                }
            }
            if let name = ab["name"] as? String {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.system(size: 12, weight: .bold)).foregroundStyle(OV.teal)
                    Text(Self.clean(ab["desc"] as? String ?? "")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !st.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                    ForEach(stats, id: \.0) { t, v in
                        HStack { Text(t).foregroundStyle(OV.sub); Spacer(); Text(v).bold() }.font(.system(size: 11))
                    }
                }
            }
            if let builds = dd.tftBuilds[key], !builds.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("많이 쓰는 아이템 (OP.GG)").font(.system(size: 11, weight: .bold)).foregroundStyle(OV.sub)
                    ForEach(Array(builds.prefix(4).enumerated()), id: \.offset) { _, b in
                        HStack(spacing: 4) {
                            ForEach(b.items, id: \.self) { Icon(url: dd.tftItems[$0]?.icon, size: 22).help(dd.tftItems[$0]?.name ?? $0) }
                            Spacer()
                            Text(String(format: "%.2f등 · 순방 %.0f%% · %d판", b.avg, b.top4 * 100, b.count)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
            }
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("덱 추천 아이템").font(.system(size: 11, weight: .bold)).foregroundStyle(OV.sub)
                    ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                        HStack(spacing: 6) { Icon(url: dd.tftItems[i]?.icon, size: 22); Text(dd.tftItems[i]?.name ?? i).font(.system(size: 11)) }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .task { await dd.loadBuilds(key) }
        .background(OV.bg)
        .environment(\.colorScheme, .dark)
    }
}

// 시너지 창: 내 시너지 육각형(단계 색: 동·은·금·보라, 안 켜진 건 회색) + 가까운 덱(🥇🥈, 겹친 시너지 막대, 핵심 챔피언 얼굴)
struct SynergyPanel: View {
    let mine: [(key: String, count: Int)]
    let near: [(deck: [String: Any], hit: Int, total: Int)]
    let scale: Double
    @ObservedObject private var dd = DDragon.shared
    var s: CGFloat { CGFloat(scale) }

    // 단계: 개수가 넘은 기준 수 (0 = 아직 안 켜짐). 기준을 모르면 1로 봄
    func tier(_ key: String, _ n: Int) -> Int {
        guard let lv = dd.tftTraitLevels[key], !lv.isEmpty else { return 1 }
        return lv.filter { n >= $0 }.count
    }
    func next(_ key: String, _ n: Int) -> Int? { dd.tftTraitLevels[key]?.first { $0 > n } }

    var body: some View {
        let sorted = mine.sorted { (tier($0.key, $0.count), $0.count) > (tier($1.key, $1.count), $1.count) }
        VStack(alignment: .leading, spacing: 10 * s) {
            // 시너지 칩: 2줄까지 감싸 보이게 3개씩
            VStack(alignment: .leading, spacing: 5 * s) {
                ForEach(Array(stride(from: 0, to: sorted.count, by: 3)), id: \.self) { i in
                    HStack(spacing: 5 * s) {
                        ForEach(Array(sorted[i..<min(i + 3, sorted.count)].enumerated()), id: \.offset) { _, t in chip(t.key, t.count) }
                    }
                }
            }
            if !near.isEmpty {
                Text("🎯 가까운 덱").font(.system(size: 12 * s, weight: .bold)).foregroundStyle(OV.sub)
                ForEach(Array(near.enumerated()), id: \.offset) { i, n in deckRow(i, n) }
            }
        }
    }

    func chip(_ key: String, _ n: Int) -> some View {
        let t = tier(key, n), on = t > 0
        let c = on ? TraitRow.color(min(t, 4)) : Color(white: 0.35)
        return HStack(spacing: 4 * s) {
            ZStack {
                Hex().fill(c)
                WebImage(url: dd.tftTraitIcon(key)).colorMultiply(.black).opacity(0.85).frame(width: 13 * s, height: 13 * s)
            }.frame(width: 20 * s, height: 20 * s)
            Text(dd.tftNames[key] ?? key).font(.system(size: 11 * s, weight: .semibold)).lineLimit(1)
            Text(next(key, n).map { "\(n)/\($0)" } ?? "\(n)").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(on ? c : OV.sub)
        }
        .padding(.horizontal, 6 * s).padding(.vertical, 3 * s)
        .background(c.opacity(on ? 0.16 : 0.08), in: Capsule())
        .overlay(Capsule().stroke(c.opacity(on ? 0.6 : 0.25), lineWidth: 1))
        .fixedSize()
    }

    func deckRow(_ i: Int, _ n: (deck: [String: Any], hit: Int, total: Int)) -> some View {
        let name = (n.deck["name"] as? [String: Any])?["ko_KR"] as? String ?? "?"
        let ratio = n.total > 0 ? Double(n.hit) / Double(n.total) : 0
        let c: Color = ratio >= 0.7 ? .green : ratio >= 0.4 ? .yellow : .orange
        let core = (n.deck["units"] as? [[String: Any]] ?? []).filter { $0["isCore"] as? Bool == true }.compactMap { $0["key"] as? String }
        return VStack(alignment: .leading, spacing: 4 * s) {
            HStack(spacing: 6 * s) {
                Text(i == 0 ? "🥇" : "🥈").font(.system(size: 13 * s))
                Text(name).font(.system(size: 12 * s, weight: .bold)).lineLimit(1)
                Spacer(minLength: 4 * s)
                Text("시너지 \(n.hit)/\(n.total)").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(c)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(c).frame(width: g.size.width * ratio)
                }
            }.frame(height: 4 * s)
            if !core.isEmpty {
                HStack(spacing: 4 * s) {
                    Text("핵심").font(.system(size: 10 * s, weight: .semibold)).foregroundStyle(OV.sub)
                    ForEach(Array(core.enumerated()), id: \.offset) { _, k in
                        Icon(url: dd.tftUnit(k), size: 22 * s).clipShape(RoundedRectangle(cornerRadius: 4 * s))
                            .overlay(RoundedRectangle(cornerRadius: 4 * s).stroke(TFTBoard.costColor(dd.tftCost[k]), lineWidth: 1.5))
                            .help(dd.tftNames[k] ?? k)
                    }
                }
            }
        }
        .padding(8 * s)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6 * s))
    }
}
