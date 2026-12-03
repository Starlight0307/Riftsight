import SwiftUI

// 게임 위 오버레이: 짙은 남색 반투명 창 + 청록 강조, 기능마다 창 하나(추천 빌드·골드 비교·게임 정보), 증강체는 카드 위 띠
enum OV {
    static let bg = Color(red: 0.06, green: 0.08, blue: 0.12)
    static let box = Color.white.opacity(0.04)
    static let stroke = Color.white.opacity(0.09)
    static let teal = Color(red: 0.24, green: 0.83, blue: 0.71)
    static let blue = Color(red: 0.35, green: 0.58, blue: 1)
    static let red = Color(red: 1, green: 0.38, blue: 0.45)
    static let sub = Color.white.opacity(0.5)

    static func grade(_ t: String) -> Color {
        ["OP": Color(red: 1, green: 0.3, blue: 0.45), "S": Color(red: 1, green: 0.55, blue: 0.25), "A": blue, "B": teal, "C": Color(white: 0.7), "D": Color(white: 0.45)][t] ?? Color(white: 0.45)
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
                ForEach(model.augments) { a in
                    AugmentBand(hit: a, recommended: a.id == best?.id, scale: scale, width: geo.size.height * 0.29)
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

    static let kinds = ["build", "gold", "info", "tft", "lines", "settings"]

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
            if let c = model.card { Panel(title: "추천 빌드", scale: scale, opacity: opacity, kind: kind) { BuildPanel(info: c, scale: scale) } }
        case "gold":
            if model.card != nil, let g = model.gold { Panel(title: "골드 비교", scale: scale, opacity: opacity, kind: kind) { GoldPanel(gold: g, scale: scale) } }
        case "info":
            if model.card != nil, !model.info.isEmpty {
                Panel(title: "게임 정보", scale: scale, opacity: opacity, kind: kind) {
                    VStack(alignment: .leading, spacing: 6 * scale) {
                        ForEach(model.info, id: \.self) { Text($0).font(.system(size: 11 * scale, weight: .medium)) }
                    }
                }
            }
        case "tft":
            if model.card == nil, let t = model.tftDeck {
                Panel(title: "덱 정보", scale: scale, opacity: opacity, kind: kind) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4 * scale) {
                            // 덱 이름을 누르면 메타 덱 목록이 펼쳐지고, 고르면 그 덱을 보여 줌
                            Button { model.deckListOpen.toggle() } label: {
                                Text(t.name + (model.deckListOpen ? "  ▴" : "  ▾")).font(.system(size: 12 * scale, weight: .bold)).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("다른 덱 보기")
                            DeckBadges(deck: t.deck, scale: scale)
                        }
                        Spacer()
                        Text(TFTBoard.label(t.stage)).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(OV.teal)
                        if model.pinnedDeck != nil {
                            Button { model.pinnedDeck = nil } label: { Text("고른 덱 ✕").font(.system(size: 10 * scale, weight: .bold)) }
                                .buttonStyle(.plain).help("자동(가까운 덱)으로 돌아가기")
                        }
                    }
                    if model.deckListOpen {
                        VStack(alignment: .leading, spacing: 3 * scale) {
                            ForEach(Array(model.deckList.enumerated()), id: \.offset) { _, d in
                                let id = d["id"] as? String
                                Button { model.pinnedDeck = id; model.deckListOpen = false } label: {
                                    HStack(spacing: 6 * scale) {
                                        Text((d["stat"] as? [String: Any])?["opTier"] as? String ?? "-").font(.system(size: 10 * scale, weight: .heavy))
                                            .frame(width: 22 * scale).foregroundStyle(OV.teal)
                                        Text((d["name"] as? [String: Any])?["ko_KR"] as? String ?? "?").font(.system(size: 11 * scale, weight: .medium))
                                        Spacer(minLength: 8 * scale)
                                        Text(String(format: "%.2f등", ((d["stat"] as? [String: Any])?["deck"] as? [String: Any])?["avgPlacement"] as? Double ?? 0))
                                            .font(.system(size: 10 * scale)).foregroundStyle(Color(white: 0.7))
                                    }
                                    .padding(.vertical, 2 * scale).padding(.horizontal, 4 * scale)
                                    .background(id == (t.deck["id"] as? String) ? OV.teal.opacity(0.25) : Color.clear)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if let st = (t.deck["stat"] as? [String: Any])?["deck"] as? [String: Any] {
                        Text(String(format: "%@ · 평균 %.2f등 · 순방 %.0f%% · 1등 %.0f%%",
                                    (t.deck["stat"] as? [String: Any])?["opTier"] as? String ?? "-",
                                    st["avgPlacement"] as? Double ?? 0, (st["top4Rate"] as? Double ?? 0) * 100, (st["winRate"] as? Double ?? 0) * 100))
                            .font(.system(size: 11 * scale, weight: .medium)).foregroundStyle(Color(white: 0.8))
                    }
                    TraitRow(traits: t.traits, size: 20 * scale)
                    TFTBoard(units: t.units, cell: 30 * scale)
                }
            }
        default:  // lines: 로딩·TFT 시너지·오류 같은 글줄
            if model.card == nil, !model.lines.isEmpty {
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
            Text("끈 오버레이는 메뉴바 ◈ 에서 다시 켤 수 있어요").font(.system(size: 10 * s)).foregroundStyle(OV.sub)
        }
        .font(.system(size: 11 * s, weight: .medium))
        .toggleStyle(.switch).controlSize(.small)
    }
}

// 창 하나: 제목 줄(끌면 이 창만 이동, ≡ 설정 버튼) + 내용
struct Panel<C: View>: View {
    let title: String, scale: Double, opacity: Double
    var kind = ""
    @ViewBuilder let content: C
    @AppStorage("overlaySettingsOpen") var settingsOpen = false
    var s: CGFloat { CGFloat(scale) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10 * s) {
            HStack(spacing: 8 * s) {
                Text("◈").font(.system(size: 11 * s, weight: .heavy)).foregroundStyle(OV.teal)
                    .padding(.horizontal, 6 * s).padding(.vertical, 2 * s)
                    .background(OV.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(OV.teal.opacity(0.5)))
                Text(title).font(.system(size: 14 * s, weight: .bold))
                Spacer()
                if !kind.isEmpty {
                    Button { settingsOpen.toggle() } label: {
                        Text(settingsOpen ? "✕" : "≡").font(.system(size: 14 * s, weight: .bold)).foregroundStyle(OV.sub)
                            .frame(width: 22 * s, height: 22 * s).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { _ in (NSApp.delegate as? App)?.dragPanel(kind) }
                .onEnded { _ in (NSApp.delegate as? App)?.endPanelDrag(kind) })
            content
        }
        .padding(14 * s)
        .frame(width: 300 * s, alignment: .leading)
        .background(OV.bg.opacity(opacity), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(OV.stroke))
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
        .background(OV.box, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(OV.stroke))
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
            .background(OV.box, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent ? OV.teal.opacity(0.6) : OV.stroke))
    }
}

struct BuildPanel: View {
    struct Info { let key: String, name: String, position: String, data: [String: Any] }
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
                        ForEach(Array(o.prefix(15).enumerated()), id: \.offset) { _, k in
                            Text(k).font(.system(size: 9 * s, weight: .bold)).frame(width: 15 * s, height: 15 * s)
                                .background(k == "R" ? OV.teal.opacity(0.8) : OV.box, in: RoundedRectangle(cornerRadius: 3))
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
struct AugmentBand: View {
    let hit: AugmentHit, recommended: Bool, scale: Double, width: CGFloat
    var s: CGFloat { CGFloat(scale) }
    var graded: Bool { AugmentOCR.order.contains(hit.tier) }
    var body: some View {
        HStack(spacing: 8 * s) {
            if hit.icon != nil { Icon(url: hit.icon, size: 26 * s) }
            VStack(alignment: .leading, spacing: 2 * s) {
                HStack(spacing: 5 * s) {
                    Text(hit.name).font(.system(size: 12 * s, weight: .bold)).lineLimit(1)
                    if recommended {
                        Text("추천").font(.system(size: 9 * s, weight: .bold)).foregroundStyle(OV.teal)
                            .padding(.horizontal, 5 * s).padding(.vertical, 1 * s)
                            .background(OV.teal.opacity(0.15), in: Capsule())
                    }
                }
                Text([hit.note, hit.blurb].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 10 * s)).foregroundStyle(OV.sub).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(graded ? hit.tier : "-").font(.system(size: 13 * s, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(OV.grade(hit.tier))
                .frame(width: 26 * s, height: 26 * s)
                .background(OV.grade(hit.tier).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(OV.grade(hit.tier).opacity(0.7)))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10 * s).padding(.vertical, 7 * s)
        .frame(width: width)
        .background(OV.bg.opacity(0.94), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(recommended ? OV.grade(hit.tier).opacity(0.8) : OV.stroke))
    }
}

// TFT 덱 배치도: 4줄 × 7칸 육각 보드.
// 단계 = 레벨 4~10(OP.GG 웹 빌드업, 있으면) 또는 레벨 5(early)·7(middle), 그리고 최종(units, 아이템 포함)
struct TFTBoard: View {
    struct Unit { let key: String, x: Int, y: Int, items: [String], stars: Int; var icon: URL? = nil, cost: Int? = nil }
    // 시너지: 공식 자료는 numUnits, 웹 빌드업은 count·imageUrl. style 0 비활성·1 브론즈·2 실버·3 골드·4 이상 프리즘
    struct Trait { let key: String, count: Int, style: Int; var icon: URL? = nil }
    typealias BuildUp = [Int: (units: [Unit], traits: [Trait])]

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
                    stars: (u["tier"] ?? u["star"]) as? Int ?? 0, icon: (u["imageUrl"] as? String).flatMap(URL.init), cost: u["cost"] as? Int)
    }

    static func units(_ deck: [String: Any], stage: String, buildUp: BuildUp? = nil) -> [Unit] {
        if let l = Int(stage) { return buildUp?[l]?.units ?? [] }
        let list = stage == "final" ? deck["units"] as? [[String: Any]] : (deck[stage] as? [String: Any])?["units"] as? [[String: Any]]
        var out = (list ?? []).compactMap(unit)
        // 새 시즌 덱은 자리(cell)가 비어 오기도 함 → 빈칸에 앞줄부터 차례로 놓아 유닛이라도 보이게
        var free = [4, 3, 2, 1].flatMap { y in (1...7).map { (x: $0, y: y) } }.filter { p in !out.contains { $0.x == p.x && $0.y == p.y } }
        for i in out.indices where out[i].x == 0 && !free.isEmpty {
            let p = free.removeFirst(), u = out[i]
            out[i] = Unit(key: u.key, x: p.x, y: p.y, items: u.items, stars: u.stars, icon: u.icon, cost: u.cost)
        }
        return out
    }

    // 덱 이름 밑 표시: 난이도(1 쉬움·2 보통·3 어려움), 리롤 레벨(⟳ Lv 8)
    static func badges(_ deck: [String: Any]) -> [(String, Color)] {
        let b = Dictionary((deck["badge"] as? [[String: Any]] ?? []).compactMap { x in (x["key"] as? String).map { ($0, x["value"]) } }, uniquingKeysWith: { a, _ in a })
        var out: [(String, Color)] = []
        if let d = b["difficulty"] as? Int, let t = [1: ("쉬움", OV.teal), 2: ("보통", Color.yellow), 3: ("어려움", OV.red)][d] { out.append(t) }
        if let r = b["reroll"] as? Int { out.append(("⟳ Lv \(r)", Color(white: 0.75))) }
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
        [1: Color(white: 0.6), 2: Color(red: 0.2, green: 0.75, blue: 0.4), 3: Color(red: 0.25, green: 0.55, blue: 1),
         4: Color(red: 0.75, green: 0.35, blue: 0.95), 5: Color(red: 1, green: 0.75, blue: 0.2)][c ?? 0] ?? Color(white: 0.4)
    }

    var body: some View {
        let gap = cell * 0.12, rowH = cell * 1.32
        VStack(alignment: .leading, spacing: 0) {
            // OP.GG 좌표는 y=1 이 맨 아래(내 쪽) 줄, 홀수 줄이 반 칸 밀림 (OP.GG 앱 배치표와 같은 모양)
            ForEach([4, 3, 2, 1], id: \.self) { y in
                HStack(spacing: gap) {
                    ForEach(1...7, id: \.self) { x in slot(units.first { $0.x == x && $0.y == y }) }
                }
                .padding(.leading, y % 2 == 1 ? (cell + gap) / 2 : 0)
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
        .frame(width: cell, height: cell)
    }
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
                Text(b.0).font(.system(size: 10 * s, weight: .bold)).foregroundStyle(b.1)
                    .padding(.horizontal, 6 * s).padding(.vertical, 2 * s)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(b.1.opacity(0.6)))
            }
        }
    }
}

struct Hex: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        return Path { p in
            p.move(to: CGPoint(x: w / 2, y: 0))
            p.addLine(to: CGPoint(x: w, y: h * 0.25)); p.addLine(to: CGPoint(x: w, y: h * 0.75))
            p.addLine(to: CGPoint(x: w / 2, y: h)); p.addLine(to: CGPoint(x: 0, y: h * 0.75)); p.addLine(to: CGPoint(x: 0, y: h * 0.25))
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
                                WebImage(url: dd.tftTraits[AugmentOCR.norm(t)].flatMap(dd.tftTraitIcon)).frame(width: 14, height: 14)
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
