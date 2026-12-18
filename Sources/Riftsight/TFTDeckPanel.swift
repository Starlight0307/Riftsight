import SwiftUI

// OP.GG TFT 오버레이 덱 창(tft-deck-info)과 같은 짜임·값 (CSS px 그대로, 창 배율은 Panel 쪽):
// 제목 줄(등급 28 · 이름 15 굵게 · 다른 덱 보기/새로고침) → 태그·시너지 칩 → 핵심/시너지 유닛 구간 → 유닛 36×62 칸 + ⌄ → 펼침
struct TFTDeckPanel: View {
    @ObservedObject var model: Model
    let scale: Double
    @ObservedObject private var dd = DDragon.shared
    var s: CGFloat { CGFloat(scale) }
    @AppStorage("tftOnlyOwned") var onlyOwned = false
    @AppStorage("tftSortOwned") var sortOwned = false
    static let line = OV.hex(0x3C3C48), sub = OV.hex(0x7B7A8E), divider = OV.hex(0x282830)

    static func tierColor(_ t: String) -> Color { t == "S" ? OV.hex(0xC7B9F2) : OV.grade(t) }

    func tierBadge(_ t: String, _ size: CGFloat) -> some View {
        Text(t).font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(t == "S" ? .black : .white)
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

    // 파란 버튼 (패딩 6·8, 모서리 4, 아이콘 + 12px 굵게)
    func blueButton(_ icon: String, _ text: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 2 * s) {
                Image(systemName: icon).font(.system(size: 12 * s, weight: .bold)).frame(width: 16 * s, height: 16 * s)
                if let text { Text(text).font(.system(size: 12 * s, weight: .bold)) }
            }
            .foregroundStyle(.white).padding(.horizontal, 8 * s).padding(.vertical, 6 * s)
            .background(OV.hex(0x006AFD), in: RoundedRectangle(cornerRadius: 4 * s))
        }.buttonStyle(.plain)
    }

    // 유닛 한 칸 36×62: 초상(비용색 테두리), 위에 별, 아래쪽에 아이템 12×12, 밑에 이름
    func unitCell(_ u: TFTBoard.Unit) -> some View {
        let c = TFTBoard.costColor(u.cost ?? dd.tftCost[u.key])
        let have = model.owned[u.key, default: 0]
        return VStack(spacing: 10 * s) {
            Icon(url: u.icon ?? dd.tftUnit(u.key), size: 36 * s)
                .clipShape(Rectangle())
                .overlay(Rectangle().stroke(c, lineWidth: 2 * s))
                .overlay(alignment: .top) {
                    if u.stars > 1 { Text(String(repeating: "★", count: u.stars)).font(.system(size: 9 * s)).foregroundStyle(OV.hex(0x00AE0A)).offset(y: -6 * s) }
                }
                .overlay(alignment: .top) {
                    HStack(spacing: 1 * s) {
                        ForEach(Array(u.items.prefix(3).enumerated()), id: \.offset) { _, i in
                            Icon(url: dd.tftItems[i]?.icon, size: 12 * s).clipShape(RoundedRectangle(cornerRadius: 2 * s))
                        }
                    }.offset(y: 30 * s)
                }
                .overlay(alignment: .topLeading) {
                    // 산 개수 (모서리 8·4·4·4, 비용 색 바탕)
                    if have > 0 {
                        Text("\(have)").font(.system(size: 10 * s, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 4 * s).padding(.vertical, 2 * s)
                            .background(c, in: UnevenRoundedRectangle(topLeadingRadius: 8 * s, bottomLeadingRadius: 4 * s, bottomTrailingRadius: 4 * s, topTrailingRadius: 4 * s))
                            .offset(x: -4 * s, y: -4 * s)
                    }
                }
                .saturation(model.owned.isEmpty || have > 0 ? 1 : 0).opacity(model.owned.isEmpty || have > 0 ? 1 : 0.6)
                .tftInfo(u.key)
            Text(dd.tftNames[u.key] ?? "?").font(.system(size: 12 * s)).lineLimit(1).fixedSize()
                .frame(width: 36 * s).frame(height: 16 * s)
        }
        .frame(width: 36 * s, height: 62 * s, alignment: .top)
    }

    // 핵심 유닛 | 시너지 유닛 구간 줄: 세로선 2×12, 아래 테두리 2px, 가운데 알약 라벨
    func sectionRow(_ n: Int) -> some View {
        let vline = Rectangle().fill(Self.line).frame(width: 2 * s, height: 12 * s)
        func part(_ w: CGFloat, _ label: String) -> some View {
            Rectangle().fill(Self.line).frame(width: w * s, height: 2 * s).frame(height: 12 * s, alignment: .bottom)
                .overlay(alignment: .bottom) {
                    Text(label).font(.system(size: 12 * s)).fixedSize().padding(.horizontal, 4 * s).padding(.vertical, 4 * s)
                        .background(Self.line, in: RoundedRectangle(cornerRadius: 8 * s)).offset(y: 12 * s)
                }
        }
        return HStack(spacing: 0) {
            vline; part(124, "핵심 유닛"); vline
            if n > 3 { part(CGFloat(36 * (n - 3) + 8 * max(0, n - 4) + 2), "시너지 유닛"); vline }
        }
        .padding(.bottom, 12 * s)  // 아래로 튀어나온 라벨 자리
    }

    var body: some View {
        if let t = model.tftDeck {
            let deckUnits = (t.deck["units"] as? [[String: Any]] ?? []).compactMap(TFTBoard.unit)
            let stat = t.deck["stat"] as? [String: Any]
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 16 * s) {
                    toggle("내가 가진 챔피언만 보기", $onlyOwned)
                    toggle("많이 보유한 순으로 보기", $sortOwned)
                }
                .padding(.bottom, 8 * s)
                // 제목 줄
                HStack(spacing: 8 * s) {
                    tierBadge(stat?["opTier"] as? String ?? "-", 28 * s)
                    Text(t.name).font(.system(size: 15 * s, weight: .bold)).lineLimit(1).frame(height: 22 * s)
                    Spacer(minLength: 8 * s)
                    HStack(spacing: 4 * s) {
                        blueButton("square.stack.3d.up", model.deckListOpen ? "닫기" : "다른 덱 보기") { model.deckListOpen.toggle() }
                        // 새로고침 = 눌러 고른 덱을 풀고 자동(지금 보드에 가까운 덱)으로
                        blueButton("arrow.clockwise", nil) { model.pinnedDeck = nil; model.autoDeck = nil; model.deckListOpen = false }  // 새로고침: 지금 시너지로 바로 다시 고름
                    }
                }
                .padding(.bottom, 12 * s)
                if model.deckListOpen { deckList(current: t.deck["id"] as? String) } else {
                    // 태그 · 시너지 칩
                    HStack(spacing: 4 * s) {
                        DeckBadges(deck: t.deck, scale: scale)
                        Spacer(minLength: 8 * s)
                        HStack(spacing: 2 * s) {
                            ForEach(Array(t.traits.filter { $0.style > 0 }.enumerated()), id: \.offset) { _, tr in
                                HStack(spacing: 4 * s) {
                                    WebImage(url: tr.icon ?? dd.tftTraitIcon(tr.key)).colorMultiply(TraitRow.color(tr.style)).frame(width: 12 * s, height: 12 * s)
                                    Text("\(tr.count)").font(.system(size: 12 * s, weight: .bold)).foregroundStyle(TraitRow.color(tr.style))
                                }
                                .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
                                .background(OV.hex(0x1C1C1F), in: Capsule())
                                .help(dd.tftNames[tr.key] ?? tr.key)
                            }
                        }.padding(.trailing, 4 * s)
                    }
                    .padding(.bottom, 18 * s)
                    sectionRow(deckUnits.count).padding(.bottom, 16 * s)
                    HStack(alignment: .top, spacing: 8 * s) {
                        ForEach(Array(deckUnits.enumerated()), id: \.offset) { _, u in unitCell(u) }
                        Spacer(minLength: 0)
                        Button { model.deckExpanded.toggle() } label: {
                            Image(systemName: "chevron.down").font(.system(size: 14 * s, weight: .bold)).foregroundStyle(Self.sub)
                                .rotationEffect(.degrees(model.deckExpanded ? 180 : 0)).frame(width: 24 * s, height: 36 * s).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    UnlockList(keys: deckUnits.map(\.key), scale: scale).padding(.top, 8 * s)
                    levelBoards(t.boards)
                    if model.deckExpanded { expanded(deckUnits) }
                }
            }
        }
    }

    // 펼침: 위 1px 선 아래 핵심 유닛 아이템 표(OP.GG 아이템 우선순위 순)
    func expanded(_ units: [TFTBoard.Unit]) -> some View {
        VStack(alignment: .leading, spacing: 12 * s) {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12 * s) {
                    ForEach(Array(TFTBoard.byPriority(units).prefix(6).enumerated()), id: \.offset) { _, u in
                        let items = u.items.isEmpty ? dd.tftBuilds[u.key]?.first?.items ?? [] : u.items
                        HStack(alignment: .center, spacing: 12 * s) {
                            Icon(url: u.icon ?? dd.tftUnit(u.key), size: 36 * s).clipShape(Rectangle())
                                .overlay(Rectangle().stroke(TFTBoard.costColor(u.cost ?? dd.tftCost[u.key]), lineWidth: 2 * s)).tftInfo(u.key)
                            VStack(alignment: .leading, spacing: 4 * s) {
                                HStack(spacing: 4 * s) {
                                    Text(dd.tftNames[u.key] ?? "?").font(.system(size: 12 * s))
                                    if let p = u.priority { Text("\(p)순위").font(.system(size: 10 * s, weight: .bold)).foregroundStyle(OV.teal) }
                                    if let r = TFTBoard.roleLabel(u.role) { Text(r).font(.system(size: 10 * s, weight: .bold)).foregroundStyle(r == "캐리" ? .orange : Self.sub) }
                                }
                                HStack(spacing: 4 * s) {
                                    ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                                        Icon(url: dd.tftItems[i]?.icon, size: 24 * s).clipShape(RoundedRectangle(cornerRadius: 4 * s)).help(dd.tftItems[i]?.name ?? i)
                                    }
                                }.opacity(u.items.isEmpty ? 0.6 : 1)
                            }
                        }
                    }
                }
        }
        .padding(.top, 12 * s)
        .overlay(alignment: .top) { Rectangle().fill(Self.divider).frame(height: 1) }
        .padding(.top, 16 * s)
    }

    // 레벨별 배치: 덱 창에 늘 보임 (펼치지 않아도). 탭은 본창과 같고, 누른 탭이 없으면 지금 레벨
    @ViewBuilder func levelBoards(_ boards: [(label: String, units: [TFTBoard.Unit], current: Bool, variants: [TFTBoard.Variant])]) -> some View {
        if !boards.isEmpty {
                // 레벨 탭 (본창과 같음): 누른 탭, 없으면 지금 레벨
                let sel = boards.first { $0.label == model.deckBoardPick } ?? boards.first { $0.current } ?? boards[0]
                VStack(alignment: .leading, spacing: 10 * s) {
                    HStack(spacing: 4 * s) {
                        ForEach(Array(boards.enumerated()), id: \.offset) { _, b in
                            Button { model.deckBoardPick = b.label } label: {
                                Text(b.label + (b.current ? " ●" : "")).font(.system(size: 12 * s, weight: .bold))
                                    .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
                                    .foregroundStyle(b.label == sel.label ? OV.teal : Self.sub)
                                    .background(b.label == sel.label ? OV.teal.opacity(0.12) : OV.hex(0x1C1C1F), in: RoundedRectangle(cornerRadius: 4 * s))
                            }.buttonStyle(.plain)
                        }
                    }
                    // OP.GG 처럼 이 레벨의 후보 배치들(최대 9): 판 수·라운드 승률, 눌러 바꿈
                    let vi = min(model.deckVariant, max(sel.variants.count - 1, 0))
                    if sel.variants.count > 1 { VariantPicker(variants: sel.variants, selected: $model.deckVariant, scale: s) }
                    let units = sel.variants.isEmpty ? sel.units : sel.variants[vi].units
                    if units.isEmpty { Text("이 단계 배치 정보가 없어요").font(.system(size: 12 * s)).foregroundStyle(Self.sub) }
                    else { TFTBoard(units: units, cell: 34 * s) }
                }
            .padding(.top, 12 * s)
        }
    }

    // 스위치: 트랙 32×12 #31313C, 손잡이 16 (꺼짐 #515163, 켜짐 오른쪽 16px·강조색)
    func toggle(_ label: String, _ on: Binding<Bool>) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.4)) { on.wrappedValue.toggle() } } label: {
            HStack(spacing: 8 * s) {
                Text(label).font(.system(size: 12 * s, weight: .bold))
                Capsule().fill(OV.hex(0x31313C)).frame(width: 32 * s, height: 12 * s)
                    .shadow(color: OV.hex(0x5383E8), radius: 1 * s)
                    .overlay(alignment: .leading) {
                        Circle().fill(on.wrappedValue ? OV.hex(0x5383E8) : OV.hex(0x515163)).frame(width: 16 * s, height: 16 * s)
                            .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                            .offset(x: on.wrappedValue ? 16 * s : 0)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("이번 판에 상점에서 산 챔피언 기준 (판 챔피언·회전초밥·전리품은 못 셈)")
    }

    // 덱 변경 목록: 등급 · 이름 · 평균 등수 · 유닛 그림 (지금 덱은 ✓)
    func deckList(current: String?) -> some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            ForEach(Array(model.shownDecks().prefix(20).enumerated()), id: \.offset) { _, d in
                let id = d["id"] as? String, stat = d["stat"] as? [String: Any]
                Button { model.pin(d) } label: {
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
                    .background(id == current ? OV.hex(0x006AFD).opacity(0.3) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6 * s))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}

// 레벨 안 배치 후보 버튼들 (오버레이 덱 창·본창 덱 상세 공용). 한 줄에 다 안 들어가면 여러 줄로
struct VariantPicker: View {
    let variants: [TFTBoard.Variant]
    @Binding var selected: Int
    var scale: CGFloat = 1
    var s: CGFloat { scale }

    // 라운드 승률 색: 60%↑ 초록, 50%↑ 노랑, 그 아래 주황
    static func winColor(_ v: TFTBoard.Variant) -> Color {
        let r = v.play > 0 ? Double(v.win) / Double(v.play) : 0
        return r >= 0.6 ? .green : r >= 0.5 ? .yellow : .orange
    }

    var body: some View {
        let vi = min(selected, max(variants.count - 1, 0))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84 * s), spacing: 4 * s)], alignment: .leading, spacing: 4 * s) {
            ForEach(Array(variants.enumerated()), id: \.offset) { i, v in
                Button { selected = i } label: {
                    VStack(spacing: 1 * s) {
                        Text("\(i + 1)안 · \(v.play)판").font(.system(size: 11 * s, weight: .bold))
                        Text(v.play > 0 ? String(format: "승률 %.1f%%", Double(v.win) / Double(v.play) * 100) : "-")
                            .font(.system(size: 10 * s, weight: .semibold)).foregroundStyle(Self.winColor(v))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 3 * s)
                    .foregroundStyle(i == vi ? .white : Color(white: 0.6))
                    .background(i == vi ? OV.hex(0x006AFD).opacity(0.35) : OV.hex(0x1C1C1F), in: RoundedRectangle(cornerRadius: 4 * s))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}

// 덱에 든 해금 챔피언의 해금 조건 (OP.GG 덱 상세처럼). 해금 챔피언이 없으면 아무것도 안 보임
struct UnlockList: View {
    let keys: [String]
    var scale: Double = 1
    @ObservedObject private var dd = DDragon.shared
    var body: some View {
        let s = CGFloat(scale)
        let list = keys.filter { dd.tftUnlock[$0] != nil }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4 * s) {
                ForEach(list, id: \.self) { k in
                    HStack(alignment: .top, spacing: 6 * s) {
                        Icon(url: dd.tftUnit(k), size: 18 * s).clipShape(RoundedRectangle(cornerRadius: 3 * s))
                        Text("🔓 \(dd.tftNames[k] ?? k) 해금: " + (dd.tftUnlock[k] ?? []).joined(separator: " · "))
                            .font(.system(size: 11 * s)).foregroundStyle(OV.hex(0xE8C26A)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
