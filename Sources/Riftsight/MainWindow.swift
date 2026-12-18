import AppKit
import SwiftUI

// 앱 본창: OP.GG 데스크톱 앱(맥 3.4.4 화면에서 뽑은 색)처럼 왼쪽 아이콘 줄 66 + 홈(배너·게임 카드) / 라인별 티어 / 메타 덱
enum Theme {
    static let bg = OV.hex(0x1C1C1F)
    static let card = OV.hex(0x28282F)
    static let border = OV.hex(0x32323D)
    static let line = Color.white.opacity(0.06)
    static let accent = OV.hex(0x2D69F4)
    static let icon = OV.hex(0x52515E)
    static let sub = Color.white.opacity(0.55)

    static func tier(_ t: Int) -> Color {
        [1: Color(red: 0.0, green: 0.73, blue: 0.64), 2: accent, 3: .yellow, 4: .orange][t] ?? .gray
    }
}

// 이 맥은 Xcode 없이 명령줄 도구만 있어 @State(매크로)를 못 쓰므로 화면 상태를 한 객체에 모은다
@MainActor final class Store: ObservableObject {
    enum Game: String { case home = "홈", lol = "롤", tft = "TFT", settings = "설정" }
    @Published var game = Game.home
    @Published var tiers: [String: [[String: Any]]] = [:]
    @Published var picked: (name: String, lane: String)?
    @Published var detail: [String: Any]?
    @Published var detailFailed = false
    @Published var decks: [[String: Any]] = []
    @Published var openDeck: String?          // 펼친 덱 id (배치도·아이템 보기)
    @Published var deckStage = "final" { didSet { deckVariant = 0 } }
    @Published var deckVariant = 0  // 레벨 안 배치 후보 (0 = 가장 많이 쓰인 것)
    @Published var buildUps: [String: TFTBoard.BuildUp] = [:]  // 덱 id → 레벨 4~10 배치 (펼칠 때 받음)
    @Published var teamAdded: [String: String] = [:]           // 덱 id → 팀 구성 추가 결과 문구

    func addTeam(_ d: [String: Any]) async {
        let id = d["id"] as? String ?? ""
        let units = (d["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }
        guard let set = League.tftSet(d["teamCode"] as? String ?? "") else { teamAdded[id] = "세트 정보가 없어요"; return }
        let ok = await League.addTFTTeam(set: set, name: (d["name"] as? [String: Any])?["ko_KR"] as? String ?? "Riftsight 덱", champions: units)
        teamAdded[id] = ok ? "팀 구성에 추가됨 ✓" : "롤 클라이언트를 켜 주세요"
    }

    func openDeck(_ id: String) async {
        openDeck = id
        if buildUps[id] == nil { buildUps[id] = await OPGG.buildUp(deckId: id) }
        // 빌드업이 있으면 레벨 4부터, 없으면 공식 최종부터
        deckStage = buildUps[id]?.isEmpty == false ? "\(buildUps[id]!.keys.min()!)" : "final"
    }

    func loadTiers() async {
        guard tiers.isEmpty else { return }
        for (lane, _) in LoLView.lanes { tiers[lane] = Array(await OPGG.laneTiers(lane).prefix(30)) }
    }

    func pick(_ name: String, _ lane: String) async {
        picked = (name, lane)
        detail = nil
        detailFailed = false
        guard let id = DDragon.shared.championId(name) else { detailFailed = true; return }
        detail = await OPGG.analysis(key: id, position: lane)
        detailFailed = detail == nil
    }

    var decksAt = Date.distantPast
    // 한 시간 지났으면 다시 받음 (오버레이와 같음). 실패하면 이전 목록 유지
    func loadDecks() async {
        if Date().timeIntervalSince(decksAt) > 3600 {
            let fresh = await OPGG.rawMetaDecks()
            if !fresh.isEmpty { decks = fresh; decksAt = Date() }
        }
        await DDragon.shared.loadTFT()
    }
}

struct Icon: View {
    let url: URL?
    var size: CGFloat = 28
    var body: some View {
        AsyncImage(url: url) { $0.resizable() } placeholder: { Theme.line }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
    }
}

// OP.GG 시너지 그림은 SVG 라 AsyncImage(ImageIO)가 못 그림 → NSImage 로 읽는다
struct WebImage: View {
    let url: URL?
    @StateObject private var box = Box()
    final class Box: ObservableObject { @Published var image: NSImage?; var url: URL? }
    var body: some View {
        Group { if let i = box.image { Image(nsImage: i).resizable() } else { Color.clear } }
            .task(id: url) {
                guard let url, box.url != url else { return }
                box.url = url
                box.image = (try? await URLSession.shared.data(from: url)).flatMap { NSImage(data: $0.0) }
            }
    }
}

struct MainView: View {
    @StateObject private var store = Store()
    @StateObject private var dd = DDragon.shared

    var body: some View {
        HStack(spacing: 0) {
            // 왼쪽 아이콘 줄: 폭 66, 고른 칸은 파란 40×40 타일, 아래 버전
            VStack(spacing: 16) {
                Text("RS").font(.system(size: 17, weight: .black)).padding(.top, 34).padding(.bottom, 30)
                ForEach([Store.Game.home, .lol, .tft, .settings], id: \.self) { railButton($0) }
                Spacer()
                Text("V\(Updater.current ?? "dev")").font(.system(size: 10)).foregroundStyle(Theme.icon).padding(.bottom, 14)
            }
            .frame(width: 66)
            .frame(maxHeight: .infinity)
            .background(Theme.card)

            Group {
                if !dd.ready { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if store.game == .home { HomeView(store: store) }
                else if store.game == .lol { LoLView(store: store) }
                else if store.game == .tft { TFTView(store: store) }
                else { SettingsView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .background(Theme.bg)
        .task { await dd.load() }
    }

    func railButton(_ g: Store.Game) -> some View {
        let icon = [Store.Game.home: "square.grid.2x2.fill", .lol: "shield.lefthalf.filled", .tft: "hexagon.fill", .settings: "gearshape.fill"][g]!
        let on = store.game == g
        return Button { store.game = g } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(on ? .white : Theme.icon)
                .frame(width: 40, height: 40)
                .background(on ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(g.rawValue)
    }
}

// OP.GG 티어 표시: 아래가 뾰족한 작은 방패
struct Banner: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = r.width * 0.12
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - r.height * 0.22))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - r.height * 0.22))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        return p
    }
}

struct TierBadge: View {
    let text: String, color: Color
    var w: CGFloat = 20
    var body: some View {
        Text(text).font(.system(size: w * 0.6, weight: .heavy)).foregroundStyle(.white).minimumScaleFactor(0.5)
            .frame(width: w, height: w * 1.25).padding(.bottom, w * 0.15)
            .background(color, in: Banner())
    }
    static func lol(_ t: Int) -> Color { [0: OV.hex(0xE84057), 1: OV.hex(0x4A8FF0), 2: OV.hex(0x3BAE95), 3: OV.hex(0xE5A93C), 4: OV.hex(0x9AA4AF), 5: OV.hex(0x8C6A4F)][t] ?? .gray }
    static func tft(_ t: String) -> Color { ["OP": OV.hex(0xE84057), "S": OV.hex(0x7B61E8), "A": OV.hex(0x4A8FF0), "B": OV.hex(0x3BAE95), "C": OV.hex(0xE5A93C)][t] ?? .gray }
}

// 홈: 배너 + 게임 카드 (OP.GG 홈과 같은 짜임, 그림은 Riot 공식 로딩 화면)
struct HomeView: View {
    @ObservedObject var store: Store
    @ObservedObject private var dd = DDragon.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Riftsight로\n더 편한 게임 플레이를 경험하세요.").font(.system(size: 26, weight: .bold)).lineSpacing(4)
                    Text("게임 중 오버레이, 챔피언 빌드, TFT 메타 덱을 한곳에서.\n게임에 들어가면 오버레이가 자동으로 떠요. Shift+Tab으로 창을 옮길 수 있어요.")
                        .font(.system(size: 12)).foregroundStyle(Theme.sub).lineSpacing(3)
                }
                .padding(.horizontal, 26).frame(maxWidth: .infinity, minHeight: 220, alignment: .leading)
                .background(OV.hex(0x202125), in: RoundedRectangle(cornerRadius: 12))
                Text("Riftsight").font(.system(size: 20, weight: .bold))
                HStack(spacing: 18) {
                    gameCard("리그 오브 레전드", "Jayce", .lol)
                    gameCard("전략적 팀 전투", "Lux", .tft)
                }
            }
            .padding(36)
        }
    }
    func gameCard(_ title: String, _ champ: String, _ g: Store.Game) -> some View {
        Button { store.game = g } label: {
            VStack(alignment: .leading, spacing: 0) {
                AsyncImage(url: URL(string: "https://ddragon.leagueoflegends.com/cdn/img/champion/loading/\(champ)_0.jpg")) { $0.resizable().scaledToFill() } placeholder: { Theme.bg }
                    .frame(width: 164, height: 248).clipped()
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13, weight: .bold))
                    Text("Riftsight 서비스").font(.system(size: 11)).foregroundStyle(Theme.icon)
                }.padding(12).frame(width: 164, alignment: .leading)
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: - 롤

struct LoLView: View {
    static let lanes = [("top", "탑"), ("jungle", "정글"), ("mid", "미드"), ("adc", "원딜"), ("support", "서포터")]
    @ObservedObject var store: Store

    var body: some View {
        if let p = store.picked {
            ChampionDetail(store: store, name: p.name, lane: p.lane)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("챔피언 티어").font(.system(size: 20, weight: .bold))
                    Text("기준: 랭크 게임 (OP.GG 자료) · 챔피언을 누르면 빌드").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(Self.lanes, id: \.0) { lane, title in
                            LaneColumn(title: title, rows: store.tiers[lane] ?? []) { n in Task { await store.pick(n, lane) } }
                        }
                    }.padding(.top, 10)
                }.padding(.horizontal, 18).padding(.vertical, 24)
            }
            .task { await store.loadTiers() }
        }
    }
}

// 라인 열: 머리(라인 이름) · "# 챔피언 티어" · 줄마다 순위 / 초상 32 / 티어 방패 (이름은 마우스 올림)
struct LaneColumn: View {
    let title: String
    let rows: [[String: Any]]
    let onPick: (String) -> Void
    @ObservedObject private var dd = DDragon.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 14, weight: .bold)).padding(.horizontal, 16).frame(height: 40)
            Rectangle().fill(Theme.bg).frame(height: 1)
            HStack {
                Text("#").frame(width: 26, alignment: .leading)
                Text("챔피언").frame(maxWidth: .infinity)
                Text("티어").frame(width: 30)
            }.font(.system(size: 11)).foregroundStyle(Theme.sub).padding(.horizontal, 16).frame(height: 30)
            if rows.isEmpty { ProgressView().padding(20).frame(maxWidth: .infinity) }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                let name = r["champion"] as? String ?? "?"
                let tier = Int(r["tier"] as? Double ?? 0)
                Rectangle().fill(Theme.bg).frame(height: 1)
                Button { onPick(name) } label: {
                    HStack {
                        Text("\(Int(r["rank"] as? Double ?? 0))").font(.system(size: 15, weight: .bold)).frame(width: 26, alignment: .leading)
                        Icon(url: dd.champion(name), size: 32).frame(maxWidth: .infinity)
                        TierBadge(text: tier == 0 ? "OP" : "\(tier)", color: TierBadge.lol(tier), w: 18).frame(width: 30)
                    }
                    .padding(.horizontal, 16).frame(height: 50)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                .help(String(format: "%@ · 승률 %.1f%%", name, (r["win_rate"] as? Double ?? 0) * 100))
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ChampionDetail: View {
    @ObservedObject var store: Store
    let name: String, lane: String
    @ObservedObject private var dd = DDragon.shared
    var data: [String: Any]? { store.detail }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button("‹ 티어 목록") { store.picked = nil }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                HStack(spacing: 14) {
                    Icon(url: dd.champion(name), size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.system(size: 24, weight: .bold))
                        Text(LoLView.lanes.first { $0.0 == lane }?.1 ?? lane).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    if let w = ((data?["summary"] as? [String: Any])?["average_stats"] as? [String: Any])?["win_rate"] as? Double {
                        Stat(title: "승률", value: String(format: "%.1f%%", w * 100))
                    }
                }
                if store.detailFailed { Text("OP.GG 빌드를 불러오지 못했어요").foregroundStyle(Theme.sub) }
                else if let d = data {
                    if let r = d["runes"] as? [String: Any] {
                        Section("룬") {
                            HStack(spacing: 18) {
                                RuneRow(page: r["primary_page_name"] as? String, runes: r["primary_rune_names"] as? [String] ?? [])
                                RuneRow(page: r["secondary_page_name"] as? String, runes: r["secondary_rune_names"] as? [String] ?? [])
                            }
                        }
                    }
                    ForEach([("starter_items", "시작 아이템"), ("core_items", "핵심 아이템"), ("boots", "신발")], id: \.0) { key, title in
                        Section(title) { ItemRow(names: (d[key] as? [String: Any])?["ids_names"] as? [String] ?? [], arrows: key == "core_items") }
                    }
                    if let o = (d["skills"] as? [String: Any])?["order"] as? [String] {
                        Section("스킬 순서") {
                            HStack(spacing: 4) {
                                ForEach(Array(o.enumerated()), id: \.offset) { _, k in
                                    Text(k).font(.system(size: 12, weight: .bold)).frame(width: 24, height: 24)
                                        .background(k == "R" ? Theme.accent : Theme.line, in: RoundedRectangle(cornerRadius: 5))
                                }
                            }
                        }
                    }
                } else { ProgressView() }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    struct Section<C: View>: View {
        let title: String
        @ViewBuilder let content: C
        init(_ title: String, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.sub)
                content
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    struct RuneRow: View {
        let page: String?, runes: [String]
        @ObservedObject private var dd = DDragon.shared
        var body: some View {
            HStack(spacing: 6) {
                if let p = page { Icon(url: dd.rune(p), size: 24) }
                ForEach(runes, id: \.self) { Icon(url: dd.rune($0), size: 32).help($0) }
            }
        }
    }

    struct ItemRow: View {
        let names: [String]
        var arrows = true
        @ObservedObject private var dd = DDragon.shared
        var body: some View {
            HStack(spacing: 6) {
                ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                    if i > 0 && arrows { Text("›").foregroundStyle(Theme.sub) }
                    VStack(spacing: 4) {
                        Icon(url: dd.item(n), size: 40)
                        Text(n).font(.system(size: 10)).foregroundStyle(Theme.sub).lineLimit(1).frame(width: 64)
                    }
                }
            }
        }
    }
}

struct Stat: View {
    let title: String, value: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 18, weight: .bold))
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.sub)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - TFT

struct TFTView: View {
    @ObservedObject var store: Store
    @ObservedObject private var dd = DDragon.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("메타 트렌드").font(.system(size: 20, weight: .bold))
                Text("기준: OP.GG 조합 통계").font(.system(size: 12)).foregroundStyle(Theme.sub).padding(.bottom, 6)
                if store.decks.isEmpty { ProgressView().padding(30).frame(maxWidth: .infinity) }
                ForEach(Array(store.decks.enumerated()), id: \.offset) { _, d in deckCard(d) }
            }.padding(20)
        }
        .task { while !Task.isCancelled { await store.loadDecks(); try? await Task.sleep(for: .seconds(60)) } }  // 1분마다 확인, 한 시간 지났을 때만 받음
    }

    func deckCard(_ d: [String: Any]) -> some View {
        let stat = d["stat"] as? [String: Any]
        let deck = stat?["deck"] as? [String: Any]
        let units = (d["units"] as? [[String: Any]] ?? []).sorted { ($0["isCore"] as? Bool ?? false) && !($1["isCore"] as? Bool ?? false) }
        let op = stat?["opTier"] as? String ?? "-"
        let id = d["id"] as? String ?? ""
        let open = store.openDeck == id
        // OP.GG 메타 트렌드 한 줄: 방패 등급 · 이름 · 태그 | 유닛 초상 38 (비용 테두리, 핵심 1~3 번호) + 이름
        return VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 18) {
            TierBadge(text: op, color: TierBadge.tft(op), w: 22)
            VStack(alignment: .leading, spacing: 8) {
                Text((d["name"] as? [String: Any])?["ko_KR"] as? String ?? "?").font(.system(size: 14, weight: .bold)).lineLimit(1)
                DeckBadges(deck: d, scale: 1.1)
            }.frame(width: 230, alignment: .leading)
            Rectangle().fill(Theme.border).frame(width: 1, height: 52)
            HStack(spacing: 12) {
                ForEach(Array(units.enumerated()), id: \.offset) { i, u in
                    let key = u["key"] as? String ?? ""
                    let c = TFTBoard.costColor(dd.tftCost[key])
                    VStack(spacing: 6) {
                        Icon(url: dd.tftUnit(key), size: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(c, lineWidth: 2))
                            .overlay(alignment: .topLeading) {
                                if u["isCore"] as? Bool == true {
                                    Text("\(i + 1)").font(.system(size: 10, weight: .bold)).padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(c, in: UnevenRoundedRectangle(topLeadingRadius: 6, bottomTrailingRadius: 6))
                                }
                            }
                        Text(dd.tftNames[key] ?? "?").font(.system(size: 12)).lineLimit(1).truncationMode(.tail).frame(width: 44)
                    }
                    .tftInfo(key, items: (u["items"] as? [Any] ?? []).compactMap { $0 as? String })
                }
            }
            Spacer()
            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.sub).rotationEffect(.degrees(open ? 180 : 0))
        }
        .contentShape(Rectangle())
        .onTapGesture { if open { store.openDeck = nil } else { Task { await store.openDeck(id) } } }
        if open { deckDetail(d) }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        // OP.GG처럼 왼쪽에서 등급 색이 옅게 번지는 그라데이션
        .background(LinearGradient(stops: [.init(color: TierBadge.tft(op).opacity(0.22), location: 0), .init(color: OV.hex(0x232328), location: 0.45)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border.opacity(0.6)))
    }
}

extension TFTView {
    // 펼친 덱: 레벨 탭 + 배치도 + (최종) 챔피언별 아이템
    func deckDetail(_ d: [String: Any]) -> some View {
        let bu = store.buildUps[d["id"] as? String ?? ""]
        // 레벨 탭이면 고른 후보 배치, 아니면 공식 배치
        let variants = Int(store.deckStage).flatMap { bu?[$0]?.variants } ?? []
        let vi = min(store.deckVariant, max(variants.count - 1, 0))
        let units = variants.isEmpty ? TFTBoard.units(d, stage: store.deckStage, buildUp: bu) : variants[vi].units
        let deck = (d["stat"] as? [String: Any])?["deck"] as? [String: Any], id = d["id"] as? String ?? ""
        return VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 18) {
            Stat(title: "평균 등수", value: String(format: "%.2f", deck?["avgPlacement"] as? Double ?? 0))
            Stat(title: "순방률", value: String(format: "%.0f%%", (deck?["top4Rate"] as? Double ?? 0) * 100))
            Stat(title: "1등률", value: String(format: "%.0f%%", (deck?["winRate"] as? Double ?? 0) * 100))
            Spacer()
            if let msg = store.teamAdded[id] { Text(msg).font(.system(size: 11)).foregroundStyle(msg.hasSuffix("✓") ? OV.teal : .orange) }
            Button("팀 구성에 추가") { Task { await store.addTeam(d) } }
        }
        UnlockList(keys: (d["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }, scale: 1.1)
        if let sim = OPGG.similar[id], !sim.isEmpty {
            HStack(spacing: 8) {
                Text("비슷한 조합").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.sub)
                ForEach(sim, id: \.id) { c in
                    Button { Task { await store.openDeck(c.id) } } label: {
                        HStack(spacing: 6) {
                            TierBadge(text: c.tier, color: TierBadge.tft(c.tier), w: 16)
                            Text(c.name).font(.system(size: 12, weight: .bold))
                            Text(String(format: "평균 %.2f등", c.avg)).font(.system(size: 11)).foregroundStyle(Theme.sub)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.line, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain).disabled(!store.decks.contains { $0["id"] as? String == c.id })
                }
            }
        }
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(TFTBoard.stages(bu), id: \.0) { key, title in
                        Button(title) { store.deckStage = key }.buttonStyle(.plain)
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(store.deckStage == key ? OV.teal : Theme.sub)
                            .background(store.deckStage == key ? OV.teal.opacity(0.12) : Theme.line, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                if variants.count > 1 { VariantPicker(variants: variants, selected: $store.deckVariant).frame(maxWidth: 560) }
                TraitRow(traits: variants.isEmpty ? TFTBoard.traits(d, stage: store.deckStage, buildUp: bu)
                                 : variants[vi].traits.filter { $0.style > 0 }.sorted { ($0.style, $0.count) > ($1.style, $1.count) }, size: 24, names: true)
                if units.isEmpty { Text("이 단계 배치 정보가 없어요").foregroundStyle(Theme.sub) }
                else { TFTBoard(units: units, cell: 48) }
            }
            let withItems = TFTBoard.byPriority(units.filter { !$0.items.isEmpty })
            if !withItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("아이템 우선순위").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.sub)
                    ForEach(Array(withItems.enumerated()), id: \.offset) { _, u in
                        HStack(spacing: 8) {
                            Icon(url: u.icon ?? dd.tftUnit(u.key), size: 30)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(TFTBoard.costColor(u.cost ?? dd.tftCost[u.key]), lineWidth: 2))
                                .tftInfo(u.key, items: u.items)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dd.tftNames[u.key] ?? u.key).font(.system(size: 12, weight: .bold))
                                if let r = TFTBoard.roleLabel(u.role) { Text(r).font(.system(size: 10, weight: .bold)).foregroundStyle(r == "캐리" ? .orange : Theme.sub) }
                            }.frame(width: 70, alignment: .leading)
                            ForEach(Array(u.items.enumerated()), id: \.offset) { _, i in
                                Icon(url: dd.tftItems[i]?.icon, size: 26).help(dd.tftItems[i]?.name ?? i)
                            }
                            Text(u.items.compactMap { dd.tftItems[$0]?.name }.joined(separator: ", "))
                                .font(.system(size: 11)).foregroundStyle(Theme.sub)
                        }
                    }
                }
            }
        }
        }
    }
}

// MARK: - 설정

struct SettingsView: View {
    @AppStorage("overlayOn") var overlayOn = true
    @AppStorage("showPanel") var showPanel = true
    @AppStorage("showAugments") var showAugments = true
    @AppStorage("opacity") var opacity = 0.7
    @AppStorage("scale") var scale = 1.0
    var screenOK: Bool { CGPreflightScreenCaptureAccess() }  // 권한은 앱을 다시 켜야 반영돼서 매번 읽어도 됨

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("설정").font(.system(size: 22, weight: .bold))

                card("오버레이") {
                    Toggle("게임 위에 오버레이 띄우기", isOn: $overlayOn)
                    Toggle("빌드·메타 덱 패널", isOn: $showPanel).disabled(!overlayOn)
                    Toggle("증강체 등급 배지 (끄면 화면 읽기도 멈춤)", isOn: $showAugments).disabled(!overlayOn)
                }

                card("화면 기록 권한") {
                    // 증강체 화면을 읽을 때만 쓰는 권한이라 게임 중에 처음 묻게 되므로 여기서 미리 켤 수 있게
                    Text(screenOK ? "허용됨 — 증강체 화면을 읽을 수 있어요" : "아직 허용 안 됨 — 증강체 배지를 쓰려면 필요해요")
                        .foregroundStyle(screenOK ? Theme.tier(1) : .orange)
                    if !screenOK {
                        Button("권한 요청 · 시스템 설정 열기") {
                            CGRequestScreenCaptureAccess()
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                        }
                        Text("시스템 설정에서 Riftsight 를 켠 뒤, 메뉴바 ◈ → 종료 후 다시 실행해 주세요.").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                }

                card("모양") {
                    HStack {
                        Text("오버레이 창 제목 줄을 끌어서 옮기고, 첫 창의 ≡ 로 게임 중에도 설정을 바꿀 수 있어요.")
                            .font(.system(size: 12)).foregroundStyle(Theme.sub)
                        Spacer()
                        Button("위치 처음으로") { (NSApp.delegate as? App)?.resetPanelPosition() }
                    }
                    HStack {
                        Text("패널 배경 진하기")
                        Slider(value: $opacity, in: 0.2...1)
                        Text("\(Int(opacity * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                    HStack {
                        Text("글자 크기")
                        Slider(value: $scale, in: 0.8...1.6, step: 0.1)
                        Text("\(Int(scale * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                    preview
                }

                card("TFT 증강체 등급표") {
                    Text("증강체마다 S~D 를 직접 정해 두면 TFT 증강체 화면에 배지로 뜹니다.").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    Button("등급표 열기") { (NSApp.delegate as? App)?.openTiers() }
                }

                card("정보") {
                    Text("버전 \(Updater.current ?? "개발용 실행")").foregroundStyle(Theme.sub)
                    Button("업데이트 확인") { Task { await Updater.check(manual: true) } }
                }
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
        }
    }

    // 바꾼 값이 오버레이에서 어떻게 보이는지 미리 보기
    var preview: some View {
        VStack(alignment: .leading, spacing: 4 * scale) {
            Text("말파이트 · top · 승률 52.0%").font(.system(size: 14 * scale, weight: .bold))
            Text("핵심  태양불꽃 방패 → 가시 갑옷 → 얼어붙은 심장").font(.system(size: 12 * scale))
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(.black.opacity(opacity), in: RoundedRectangle(cornerRadius: 8))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.green.opacity(0.5), .brown.opacity(0.6)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 8))  // 게임 화면 대신 배경
    }

    func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.sub)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
    }
}
