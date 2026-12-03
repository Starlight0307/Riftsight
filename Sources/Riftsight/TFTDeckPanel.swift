import SwiftUI

// OP.GG TFT 오버레이 "MetaTrends" 창과 같은 짜임: 덱 이름·덱 변경 → 유닛 줄 → 시너지 → 초반·중반·후반 배치 → 챔피언별 아이템
struct TFTDeckPanel: View {
    @ObservedObject var model: Model
    let scale: Double
    @ObservedObject private var dd = DDragon.shared
    var s: CGFloat { CGFloat(scale) }

    static func tierColor(_ t: String) -> Color { OV.grade(t) }

    func tierBadge(_ t: String, _ size: CGFloat) -> some View {
        Text(t).font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(.white)
            .frame(width: size, height: size).background(Self.tierColor(t), in: RoundedRectangle(cornerRadius: size * 0.2))
    }

    func unitIcon(_ key: String, _ size: CGFloat, stars: Int = 0) -> some View {
        Icon(url: dd.tftUnit(key), size: size)
            .overlay(RoundedRectangle(cornerRadius: size * 0.2).stroke(TFTBoard.costColor(dd.tftCost[key]), lineWidth: 1.5))
            .overlay(alignment: .top) {
                if stars > 1 { Text(String(repeating: "★", count: stars)).font(.system(size: size * 0.22)).foregroundStyle(.yellow).offset(y: -size * 0.2) }
            }
            .tftInfo(key)
    }

    var body: some View {
        if let t = model.tftDeck {
            let deckUnits = (t.deck["units"] as? [[String: Any]] ?? []).compactMap(TFTBoard.unit)
            let stat = t.deck["stat"] as? [String: Any], st = stat?["deck"] as? [String: Any]
            VStack(alignment: .leading, spacing: 8 * s) {
                // 머리: 등급 · 이름 · 덱 변경
                HStack(spacing: 6 * s) {
                    tierBadge(stat?["opTier"] as? String ?? "-", 20 * s)
                    Text(t.name).font(.system(size: 13 * s, weight: .bold))
                    DeckBadges(deck: t.deck, scale: scale)
                    Spacer(minLength: 10 * s)
                    if model.pinnedDeck != nil {
                        Button { model.pinnedDeck = nil } label: { Text("자동 ✕").font(.system(size: 10 * s, weight: .bold)).foregroundStyle(OV.sub) }
                            .buttonStyle(.plain).help("자동(가까운 덱)으로 돌아가기")
                    }
                    Button { model.deckListOpen.toggle() } label: {
                        Text(model.deckListOpen ? "닫기" : "덱 변경").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
                            .background(Color(red: 0.45, green: 0.3, blue: 0.95), in: RoundedRectangle(cornerRadius: 5 * s))
                    }.buttonStyle(.plain)
                }
                if model.deckListOpen { deckList(current: t.deck["id"] as? String) } else {
                    if let st {
                        Text(String(format: "평균 %.2f등 · 순방 %.0f%% · 1등 %.0f%%", st["avgPlacement"] as? Double ?? 0,
                                    (st["top4Rate"] as? Double ?? 0) * 100, (st["winRate"] as? Double ?? 0) * 100))
                            .font(.system(size: 11 * s, weight: .medium)).foregroundStyle(Color(white: 0.8))
                    }
                    // 최종 덱 유닛 줄 (이름 포함)
                    HStack(alignment: .top, spacing: 5 * s) {
                        ForEach(Array(deckUnits.enumerated()), id: \.offset) { _, u in
                            VStack(spacing: 2 * s) {
                                unitIcon(u.key, 30 * s, stars: u.stars)
                                Text(dd.tftNames[u.key] ?? "?").font(.system(size: 9 * s)).lineLimit(1).frame(width: 34 * s)
                            }
                        }
                    }
                    TraitRow(traits: t.traits, size: 18 * s)
                    // 초반·중반·후반 배치 (지금 레벨에 가까운 것 강조)
                    HStack(alignment: .top, spacing: 10 * s) {
                        ForEach(Array(t.boards.enumerated()), id: \.offset) { _, b in
                            VStack(alignment: .leading, spacing: 3 * s) {
                                Text(b.label).font(.system(size: 10 * s, weight: .bold)).foregroundStyle(b.current ? OV.teal : OV.sub)
                                TFTBoard(units: b.units, cell: 19 * s)
                            }
                            .padding(4 * s)
                            .overlay(RoundedRectangle(cornerRadius: 6 * s).stroke(b.current ? OV.teal : .clear, lineWidth: 1.5))
                        }
                    }
                    // 챔피언별 아이템: 덱에 적힌 아이템, 없으면 OP.GG 최다 조합(흐리게)
                    VStack(alignment: .leading, spacing: 3 * s) {
                        Text("챔피언 아이템").font(.system(size: 10 * s, weight: .bold)).foregroundStyle(OV.sub)
                        LazyVGrid(columns: [GridItem(.fixed(150 * s), alignment: .leading), GridItem(.fixed(150 * s), alignment: .leading)], alignment: .leading, spacing: 3 * s) {
                            ForEach(Array(deckUnits.enumerated()), id: \.offset) { _, u in
                                let items = u.items.isEmpty ? dd.tftBuilds[u.key]?.first?.items ?? [] : u.items
                                HStack(spacing: 3 * s) {
                                    unitIcon(u.key, 20 * s)
                                    Text(dd.tftNames[u.key] ?? "?").font(.system(size: 10 * s)).lineLimit(1).frame(width: 52 * s, alignment: .leading)
                                    ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                                        Icon(url: dd.tftItems[i]?.icon, size: 18 * s).help(dd.tftItems[i]?.name ?? i)
                                    }
                                }.opacity(u.items.isEmpty ? 0.6 : 1)
                            }
                        }
                    }
                }
            }
        }
    }

    // 덱 변경 목록: 등급 · 이름 · 평균 등수 · 유닛 그림 (지금 덱은 ✓)
    func deckList(current: String?) -> some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            ForEach(Array(model.deckList.prefix(20).enumerated()), id: \.offset) { _, d in
                let id = d["id"] as? String, stat = d["stat"] as? [String: Any]
                Button { model.pinnedDeck = id; model.deckListOpen = false } label: {
                    VStack(alignment: .leading, spacing: 3 * s) {
                        HStack(spacing: 6 * s) {
                            tierBadge(stat?["opTier"] as? String ?? "-", 16 * s)
                            Text((d["name"] as? [String: Any])?["ko_KR"] as? String ?? "?").font(.system(size: 11 * s, weight: .bold))
                            Spacer(minLength: 8 * s)
                            Text(String(format: "%.2f등", (stat?["deck"] as? [String: Any])?["avgPlacement"] as? Double ?? 0))
                                .font(.system(size: 10 * s)).foregroundStyle(Color(white: 0.7))
                            if id == current { Text("✓").font(.system(size: 11 * s, weight: .bold)).foregroundStyle(OV.teal) }
                        }
                        HStack(spacing: 3 * s) {
                            ForEach(Array((d["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }.enumerated()), id: \.offset) { _, k in
                                Icon(url: dd.tftUnit(k), size: 22 * s)
                                    .overlay(RoundedRectangle(cornerRadius: 4 * s).stroke(TFTBoard.costColor(dd.tftCost[k]), lineWidth: 1))
                            }
                        }
                    }
                    .padding(6 * s)
                    .background(id == current ? Color(red: 0.45, green: 0.3, blue: 0.95).opacity(0.3) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6 * s))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
