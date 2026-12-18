import Foundation

// OP.GG 공식 MCP 서버(https://github.com/opgginc/opgg-mcp, MIT)에서 빌드·메타 덱을 받는다
enum OPGG {
    static let endpoint = URL(string: "https://mcp-api.op.gg/mcp")!
    // 갱신이 요청을 차례로 기다리므로 서버가 느려도 오버레이가 기본값(60초)만큼 멈추지 않게 10초에서 끊음
    // (받는 중 10초 동안 아무것도 안 올 때 끊김 — 24MB CDragon 파일도 계속 받히는 동안은 괜찮음)
    static let net: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()

    static func call(_ tool: String, _ args: [String: Any]) async -> String? {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": args],
        ])
        guard let (d, _) = try? await net.data(for: req),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let content = (j["result"] as? [String: Any])?["content"] as? [[String: Any]] else { return nil }
        return content.first?["text"] as? String
    }

    // 챔피언 빌드 원본 (오버레이 카드·앱 상세 화면이 함께 씀)
    static func analysis(key: String, position: String) async -> [String: Any]? {
        let args: [String: Any] = [
            // 라인 없는 게임(무작위 총력전·KIWI·연습)은 무작위 총력전 빌드. OP.GG 가 position 을 꼭 받지만 aram 에선 값을 무시함
            "game_mode": position.isEmpty ? "aram" : "ranked", "position": position.isEmpty ? "mid" : position,
            "champion": key.uppercased(), "lang": "ko_KR",
            "desired_output_fields": [
                "data.summary.average_stats.{win_rate,tier,rank}",
                "data.core_items.{pick_rate,play,win,ids[]}", "data.fourth_items[].{ids_names[],ids[],pick_rate,play,win}", "data.skill_masteries.{ids[]}",
                "data.starter_items.{ids[]}", "data.boots.{ids[]}", "data.fifth_items[].{ids[]}", "data.sixth_items[].{ids[]}",
                "data.runes.{primary_page_name,primary_rune_names[],secondary_page_name,secondary_rune_names[]}",
                "data.starter_items.{ids_names[]}", "data.core_items.{ids_names[]}",
                "data.boots.{ids_names[]}", "data.skills.{order[]}", "data.summoner_spells.{ids_names[]}",
            ],
        ]
        guard let text = await call("lol_get_champion_analysis", args) else { return nil }
        return (parse(text) as? [String: Any])?["data"] as? [String: Any]
    }

    // 롤 빌드 카드 (한 줄씩) + 추천 스펠 번호(챔프 선택 때 자동으로 넣음)
    static func build(key: String, name: String, position: String) async -> (lines: [String], spells: [Int], data: [String: Any]?) {
        guard let data = await analysis(key: key, position: position) else { return (["\(name): OP.GG 빌드를 불러오지 못했어요"], [], nil) }
        func names(_ k: String) -> String { ((data[k] as? [String: Any])?["ids_names"] as? [String] ?? []).joined(separator: " → ") }
        // shortcut: 아수라장(KIWI)도 OP.GG 에 따로 없어 무작위 총력전 통계로 보여 줌, OP.GG 가 모드를 추가하면 나누기
        var lines = [name + " · " + (position.isEmpty ? "무작위 총력전" : position)]
        let stats = (data["summary"] as? [String: Any])?["average_stats"] as? [String: Any]
        if let t = stats?["tier"] as? Double, let r = stats?["rank"] as? Double { lines[0] += " · \(Int(t))티어 \(Int(r))위" }
        if let w = stats?["win_rate"] as? Double { lines[0] += String(format: " · 승률 %.1f%%", w * 100) }
        if let r = data["runes"] as? [String: Any] {
            let p = (r["primary_rune_names"] as? [String] ?? []).joined(separator: ", ")
            let s = (r["secondary_rune_names"] as? [String] ?? []).joined(separator: ", ")
            lines.append("룬  \(r["primary_page_name"] as? String ?? ""): \(p) / \(r["secondary_page_name"] as? String ?? ""): \(s)")
        }
        lines.append("시작  " + names("starter_items"))
        lines.append("핵심  " + names("core_items"))
        lines.append("신발  " + names("boots"))
        // OP.GG 가 스펠은 이름 대신 번호로 줌 (롤 소환사 주문 번호, 거의 안 바뀜)
        let spell: [Int: String] = [1: "정화", 3: "탈진", 4: "점멸", 6: "유체화", 7: "회복", 11: "강타", 12: "순간이동", 13: "총명", 14: "점화", 21: "방어막", 32: "표식"]
        let ids = (data["summoner_spells"] as? [String: Any])?["ids_names"] as? [Double] ?? []
        if !ids.isEmpty { lines.append("스펠  " + ids.map { spell[Int($0)] ?? "\(Int($0))번" }.joined(separator: " + ")) }
        if let o = (data["skills"] as? [String: Any])?["order"] as? [String] { lines.append("스킬  " + o.joined(separator: " ")) }
        return (lines, ids.map { Int($0) }, data)
    }

    // 클라이언트 아이템 세트 칸: 시작 · 핵심(승률·픽률) · 신발 · 4~6번째 후보
    static func itemBlocks(_ d: [String: Any]) -> [(title: String, ids: [Int])] {
        func ids(_ x: Any?) -> [Int] { ((x as? [String: Any])?["ids"] as? [Double] ?? []).map { Int($0) } }
        func alts(_ k: String) -> [Int] { (d[k] as? [[String: Any]] ?? []).flatMap(ids).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        let core = d["core_items"] as? [String: Any] ?? [:]
        let wr = (core["win"] as? Double).flatMap { w in (core["play"] as? Double).map { $0 > 0 ? w / $0 * 100 : 0 } }
        let pr = (core["pick_rate"] as? Double).map { $0 * 100 }
        let coreTitle = "핵심 아이템" + (wr.map { String(format: " · 승률 %.1f%%", $0) } ?? "") + (pr.map { String(format: " · 픽률 %.1f%%", $0) } ?? "")
        return [("시작 아이템", ids(d["starter_items"])), (coreTitle, ids(core)), ("신발", ids(d["boots"])),
                ("4번째 아이템 후보", alts("fourth_items")), ("5번째 아이템 후보", alts("fifth_items")), ("6번째 아이템 후보", alts("sixth_items"))]
            .filter { !$0.ids.isEmpty }
    }

    // 영문 키(MonkeyKing) → 챔피언 번호. 증강체 조회가 번호로만 받는다
    static func championIds() async -> [String: Int] {
        guard let text = await call("lol_list_champions", ["desired_output_fields": ["data.champions[].{champion_id,key}"]]),
              let list = ((parse(text) as? [String: Any])?["data"] as? [String: Any])?["champions"] as? [[String: Any]] else { return [:] }
        return Dictionary(list.compactMap { c in (c["key"] as? String).flatMap { k in (c["champion_id"] as? Double).map { (k, Int($0)) } } },
                          uniquingKeysWith: { a, _ in a })
    }

    // 롤 증강체(무작위 총력전) 챔피언별 S~D 등급 + 희귀도
    static func lolAugments(championId: Int) async -> [String: AugmentOCR.Entry] {
        guard let text = await call("lol_list_aram_augments", [
            "champion_id": championId, "lang": "ko_KR", "desired_output_fields": ["data.augments[].{name,performance,popular}"],
        ]), let list = ((parse(text) as? [String: Any])?["data"] as? [String: Any])?["augments"] as? [[String: Any]] else { return [:] }
        let rarity = await rarities()
        let scored = list.compactMap { a in (a["name"] as? String).flatMap { n in (a["performance"] as? Double).map { (n, $0, a["popular"] as? Double ?? 0) } } }
        let g = grades(scored.map(\.1))
        let pops = scored.map(\.2).sorted()
        let median = pops.isEmpty ? 0 : pops[pops.count / 2]
        let graded = Dictionary(zip(scored, g).map { s, t in
            (s.0, AugmentOCR.Entry(tier: t, note: rarity[s.0]?.rarity ?? "", blurb: blurb(t, popular: s.2 >= median), icon: rarity[s.0]?.icon))
        }, uniquingKeysWith: { a, _ in a })
        // OP.GG 는 성적 좋은(tier 3 이상) 증강체만 주므로, 나머지(아수라장 전용 포함)는 희귀도만 보이고 등급은 "자료 없음"
        let rest = rarity.filter { graded[$0.key] == nil }.mapValues { AugmentOCR.Entry(tier: "자료 없음", note: $0.rarity, blurb: "통계 부족", icon: $0.icon) }
        return graded.merging(rest) { a, _ in a }
    }

    // 아수라장(KIWI) 증강체 등급: 공식 창구에 없어 OP.GG 웹 챔피언 아수라장 증강체 페이지를 읽는다 (비공식).
    // 등급은 글자가 아니라 S·A·B·C·D·E 모양 그림이라 그림 경로 앞부분으로 구분. 못 읽으면 빈 값 → 무작위 총력전 자료로 대체
    static func mayhemAugments(key: String) async -> [String: AugmentOCR.Entry] {
        var req = URLRequest(url: URL(string: "https://op.gg/ko/lol/modes/aram-mayhem/\(key.lowercased())/augments")!)
        req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        guard let (d, r) = try? await net.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: d, encoding: .utf8) else { return [:] }
        let grades = parseMayhem(html)
        guard !grades.isEmpty else { return [:] }
        let rarity = await rarities()
        let graded = grades.reduce(into: [String: AugmentOCR.Entry]()) { out, g in
            out[g.key] = AugmentOCR.Entry(tier: g.value, note: rarity[g.key]?.rarity ?? "", icon: rarity[g.key]?.icon)
        }
        let rest = rarity.filter { graded[$0.key] == nil }.mapValues { AugmentOCR.Entry(tier: "자료 없음", note: $0.rarity, blurb: "통계 부족", icon: $0.icon) }
        return graded.merging(rest) { a, _ in a }
    }

    static let mayhemGlyphs = [("M15 6.5v1.75", "S"), ("M13 15h2V6.5", "A"), ("M13.5 5H9v10", "B"),
                               ("M15 6.5 13.5 5", "C"), ("M9 5h4.5L15 6.5", "D"), ("M15 7V5H9v10", "E")]
    static func parseMayhem(_ html: String) -> [String: String] {
        var out: [String: String] = [:]
        // 증강체 한 줄 = <li class="flex w-full items-center gap-4 border-t ..."> … </li>
        for li in html.components(separatedBy: "<li class=\"flex w-full items-center gap-4 border-t").dropFirst() {
            let row = li.components(separatedBy: "</li>").first ?? ""
            guard let alt = row.components(separatedBy: "alt=\"").dropFirst().first?.components(separatedBy: "\"").first,
                  let path = row.components(separatedBy: "<path fill=\"#fff\"").dropFirst().first?.components(separatedBy: "d=\"").dropFirst().first,
                  let grade = mayhemGlyphs.first(where: { path.hasPrefix($0.0) })?.1 else { continue }
            out[alt.replacingOccurrences(of: "&amp;", with: "&")] = grade
        }
        return out
    }

    // 등급(성능)과 선호도(이 챔피언 안 중앙값 이상인지)로 한 줄 평
    static func blurb(_ grade: String, popular: Bool) -> String {
        switch (["S", "A"].contains(grade), grade == "D", popular) {
        case (true, _, true): return "성능과 선호도가 모두 좋음"
        case (true, _, false): return "숨은 고성능 선택"
        case (_, true, _): return "성적이 낮은 편"
        case (_, _, true): return "자주 고르는 무난한 픽"
        default: return "안정적인 선택"
        }
    }

    // OP.GG 성능 점수를 이 챔피언 증강체 안에서 줄 세워 5등분 → S A B C D
    // shortcut: OP.GG 가 이미 걸러 낸(tier 3 이상) 증강체끼리의 상대 등급이라 D 도 나쁜 편은 아님, 절대 기준이 생기면 바꾸기
    static func grades(_ perf: [Double]) -> [String] {
        let order = perf.indices.sorted { perf[$0] > perf[$1] }
        var out = Array(repeating: "D", count: perf.count)
        for (rank, i) in order.enumerated() { out[i] = ["S", "A", "B", "C", "D"][rank * 5 / perf.count] }
        return out
    }

    // 증강체 희귀도(실버·골드·프리즘)는 OP.GG 데이터에 없어 Community Dragon(롤 게임 파일 공개본)에서 받는다
    // shortcut: 아레나용 희귀도 표라 무작위 총력전과 다른 증강체가 있으면 틀릴 수 있음, 어긋나면 모드별 표로 바꾸기
    static var rarityCache: [String: (rarity: String, icon: URL?)]?
    static func rarities() async -> [String: (rarity: String, icon: URL?)] {
        if let r = rarityCache { return r }
        var req = URLRequest(url: URL(string: "https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/ko_kr/v1/cherry-augments.json")!)
        req.setValue("Riftsight", forHTTPHeaderField: "User-Agent")  // 기본 User-Agent 는 403
        guard let (d, _) = try? await net.data(for: req),
              let list = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [:] }
        let ko = ["kSilver": "실버", "kGold": "골드", "kPrismatic": "프리즘"]
        // 아이콘 경로 /lol-game-data/assets/ASSETS/... → Community Dragon 의 소문자 주소
        func icon(_ p: String?) -> URL? {
            p.flatMap { URL(string: "https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default/"
                                 + $0.replacingOccurrences(of: "/lol-game-data/assets/", with: "").lowercased()) }
        }
        let r = Dictionary(list.compactMap { a in
            (a["nameTRA"] as? String).flatMap { n in ko[a["rarity"] as? String ?? ""].map { (n, ($0, icon(a["augmentSmallIconPath"] as? String))) } }
        }, uniquingKeysWith: { a, _ in a })
        if !r.isEmpty { rarityCache = r }
        return r
    }

    // TFT 증강체 이름과 희귀도 (등급표 양식 만들기용)
    // grade = OP.GG 웹 증강체 페이지의 등급(OP·S·A·B·C). 페이지를 못 읽으면 빈 값 → 등급표에 ? 로 남음
    static func tftAugments() async -> [(name: String, rarity: String, grade: String)] {
        guard let text = await call("tft_list_augments", ["lang": "ko_KR"]),
              let j = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let headers = j["headers"] as? [String], let rows = j["rows"] as? [[Any]],
              let ni = headers.firstIndex(of: "name"), let ti = headers.firstIndex(of: "tier"),
              let ai = headers.firstIndex(of: "apiName") else { return [] }
        let ko = ["silver": "실버", "gold": "골드", "prism": "프리즘"]
        var req = URLRequest(url: URL(string: "https://op.gg/ko/tft/meta-trends/augments")!)
        req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        let html = (try? await net.data(for: req)).flatMap { String(data: $0.0, encoding: .utf8) } ?? ""
        let grades = parseAugmentGrades(html)
        var seen = Set<String>()  // 같은 이름이 여러 번 나옴
        var out: [(name: String, rarity: String, grade: String)] = rows.compactMap { r in
            guard let n = r[ni] as? String, seen.insert(n).inserted else { return nil }
            return (n, ko[r[ti] as? String ?? ""] ?? "", grades[r[ai] as? String ?? ""] ?? "")
        }
        // 공식 MCP 목록에 빠진 증강체(보석 연꽃·블라인드 박스 등 15개)는 웹 등급 키로 Community Dragon 한글 이름을 찾아 넣음
        let known = Set(rows.compactMap { $0[ai] as? String })
        await DDragon.shared.loadTFT()
        let cd = await DDragon.shared.tftItems
        for (k, g) in grades.sorted(by: { $0.key < $1.key }) where !known.contains(k) {
            if let n = cd[k]?.name, seen.insert(n).inserted { out.append((n, "희귀도 모름", g)) }
        }
        return out
    }

    // OP.GG 덱 목록 페이지 원문 (덱 자료·시너지 표·이름표를 모두 여기서 읽음)
    static func compsPage() async -> String {
        // OP.GG 앱 홈과 같은 조건: 한국·전체 티어·최근 72시간 (앱은 tft-api v4/decks?region=kr&window=72).
        // 웹 기본값(전 지역·플래티넘+)은 OP 등급이 거의 안 나와 앱과 달랐음
        var req = URLRequest(url: URL(string: "https://op.gg/ko/tft/meta-trends/comps?region=kr&tier=all")!)
        req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        return (try? await net.data(for: req)).flatMap { String(data: $0.0, encoding: .utf8) } ?? ""
    }

    // 시너지 표: 키 → 단계 개수(3·5·7…)와 속한 챔피언 (상점 시너지 추천용). 같은 페이지 안 levels·champions 가 있는 traits 배열
    static func parseTraitTable(_ html: String) -> [String: (levels: [Int], champions: [String])] {
        let text = unescape(html)
        var from = text.startIndex
        while let r = text.range(of: "\"traits\":[{\"key\"", range: from..<text.endIndex) {
            from = r.upperBound
            guard let list = embedded(String(text[r.lowerBound...]), after: "\"traits\":") as? [[String: Any]],
                  list.first?["champions"] is [Any] else { continue }  // 앞쪽엔 champions 가 "$81:…" 참조 글자인 사본이 있음
            var out: [String: (levels: [Int], champions: [String])] = [:]
            for t in list {
                guard let k = t["key"] as? String, out[k] == nil else { continue }  // 같은 키가 뒤에 또 나옴(다른 뜻의 champions) → 첫 것만
                let lv = (t["levels"] as? [[String: Any]] ?? []).compactMap { $0["count"] as? Int }.sorted()
                let ch = (t["champions"] as? [Any] ?? []).compactMap { ($0 as? String) ?? (($0 as? [String: Any])?["key"] as? String) }
                out[k] = (lv, ch)
            }
            return out
        }
        return [:]
    }

    // 새 시즌은 Community Dragon 보다 OP.GG 에 먼저 올라오므로, 덱 페이지 안 유닛·시너지·아이템 이름·그림을 대신 쓴다 (비공식)
    // 결과: 키 → (종류 tft-champion·tft-trait·tft-item, 한글 이름, 그림 주소, 코스트)
    static func parseTFTMeta(_ html: String) -> [String: (kind: String, name: String, image: URL, cost: Int?)] {
        let text = html.replacingOccurrences(of: "\\\"", with: "\"")
        let re = try! NSRegularExpression(pattern: #""key":"([A-Za-z0-9_]+)","name":"([^"]+)","imageUrl":"(https://c-tft-api\.op\.gg/img/set/\d+/(tft-champion|tft-trait|tft-item)/[^"]+)"(?:,"splashImageUrl":"[^"]*")?(?:,"cost":(\d+))?"#)
        var out: [String: (kind: String, name: String, image: URL, cost: Int?)] = [:]
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            func g(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
            guard let k = g(1), let n = g(2), let u = g(3).flatMap(URL.init), let kind = g(4) else { continue }
            if out[k]?.cost == nil { out[k] = (kind, n, u, g(5).flatMap { Int($0) }) }
        }
        return out
    }

    // 페이지 스크립트 안 {"key":"DA_..","opTier":"A"} → [apiName: 등급]
    static func parseAugmentGrades(_ html: String) -> [String: String] {
        let text = html.replacingOccurrences(of: "\\\"", with: "\"")
        let re = try! NSRegularExpression(pattern: #""key":"([^"]+)","opTier":"([A-Z]+)""#)
        var out: [String: String] = [:]
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            out[String(text[Range(m.range(at: 1), in: text)!])] = String(text[Range(m.range(at: 2), in: text)!])
        }
        return out
    }

    // 라인별 챔피언 티어: [{champion(한글), tier, rank, win_rate, pick_rate, ban_rate}]
    static func laneTiers(_ position: String) async -> [[String: Any]] {
        guard let text = await call("lol_list_lane_meta_champions", [
            "lang": "ko_KR", "position": position,
            "desired_output_fields": ["data.positions.\(position)[].{champion,tier,rank,win_rate,pick_rate,ban_rate}"],
        ]), let pos = ((parse(text) as? [String: Any])?["data"] as? [String: Any])?["positions"] as? [String: Any] else { return [] }
        return pos[position] as? [[String: Any]] ?? []
    }

    // 챔피언별 많이 쓰는 3개 아이템 조합 (공식 MCP), 쓰인 횟수 순
    struct ItemBuild { let items: [String]; let count: Int; let avg: Double; let top4: Double }
    static func itemBuilds(_ champ: String) async -> [ItemBuild] {
        guard let text = await call("tft_get_champion_item_build", ["champion_id": champ]) else { return [] }
        return parseItemBuilds(text)
    }
    static func parseItemBuilds(_ text: String) -> [ItemBuild] {
        let rows = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return rows.compactMap { r in
            guard let items = r["itemNames"] as? [String], !items.isEmpty else { return nil }
            return ItemBuild(items: items, count: r["itemCount"] as? Int ?? 0, avg: r["avgPlacement"] as? Double ?? 0, top4: r["top4Rate"] as? Double ?? 0)
        }.sorted { $0.count > $1.count }
    }

    // 덱 목록: OP.GG 사이트·앱과 같은 숫자가 나오도록 사이트 조합 페이지 자료를 먼저 쓴다 (비공식).
    // 공식 MCP 는 통계가 사이트와 다르고(예: 평균 3.25등 ↔ 3.82등) 덱 id 도 달라 레벨별 배치를 못 찾음 → 페이지 실패 시에만
    static func rawMetaDecks() async -> [[String: Any]] {
        let web = parseWebComps(await compsPage())
        if !web.isEmpty { return web }
        guard let text = await call("tft_list_meta_decks", [:]),
              let j = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [] }
        return j["data"] as? [[String: Any]] ?? []
    }

    // 화면에서 읽은 내 시너지와 메타 덱을 비교: 내 시너지 한 줄 + 가장 많이 겹치는 덱 2개
    // shortcut: 시너지 이름만 비교(유닛 수·등급 무시), 화면 글자 인식이 시너지 목록을 놓치면 덱 추천도 빠짐
    static func closestDecks(seen: Set<String>, decks: [[String: Any]], name: (String) -> String?) -> (lines: [String], best: [String: Any]?, near: [(deck: [String: Any], hit: Int, total: Int)]) {
        guard !seen.isEmpty else { return ([], nil, []) }
        let mine = seen.compactMap(name).sorted()
        let scored = decks.map { d -> (deck: [String: Any], hit: Int, total: Int) in
            let active = (d["traits"] as? [[String: Any]] ?? []).filter { ($0["style"] as? Int ?? 0) > 0 }.compactMap { $0["key"] as? String }
            return (d, active.filter(seen.contains).count, active.count)
        }.filter { $0.hit > 0 }.sorted { $0.hit > $1.hit }
        return (["내 시너지  " + mine.joined(separator: ", ")] + scored.prefix(2).map { s in
            let deckName = (s.deck["name"] as? [String: Any])?["ko_KR"] as? String ?? "?"
            let core = (s.deck["units"] as? [[String: Any]] ?? []).filter { $0["isCore"] as? Bool == true }.compactMap { ($0["key"] as? String).flatMap(name) }
            return "가까운 덱  \(deckName) (시너지 \(s.hit)/\(s.total))" + (core.isEmpty ? "" : " · 핵심 " + core.joined(separator: ", "))
        }, scored.first?.deck, Array(scored.prefix(2)))
    }

    // 덱 레벨별(4~10) 배치: 공식 창구에 없어 OP.GG 웹 덱 상세 페이지 안의 "buildUp" 자료를 읽는다 (비공식).
    // 레벨마다 가장 많이 쓰인 배치. 페이지 구조가 바뀌면 빈 값 → 공식 레벨 5·7·최종으로 돌아감
    static var buildUpCache: [String: TFTBoard.BuildUp] = [:]
    // 덱 상세 페이지의 비슷한 조합 (OP.GG 덱 상세와 같음): 덱 id → (id, 이름, 등급, 평균 등수)
    static var similar: [String: [(id: String, name: String, tier: String, avg: Double)]] = [:]
    static func parseSimilar(_ html: String) -> [(id: String, name: String, tier: String, avg: Double)] {
        (embedded(unescape(html), after: "\"similarComps\":") as? [[String: Any]] ?? []).compactMap { c in
            guard let id = c["id"] as? String, let n = c["name"] as? String, let st = c["stats"] as? [String: Any] else { return nil }
            return (id, n, st["tier"] as? String ?? "-", st["avgPlacement"] as? Double ?? 0)
        }
    }

    // 해금 챔피언 조건 (덱 목록 페이지 tables): 키 → 조건 줄들 (예: ["요구 사항: 7레벨", "서로 다른 비치 팝 … 5명"])
    static func parseUnlocks(_ html: String) -> [String: [String]] {
        // 챔피언 항목 사이에 스킬 등 {..} 가 끼어 있어, "unlock":[ 마다 바로 앞의 {"key":" 를 거꾸로 찾음
        let text = unescape(html)
        var out: [String: [String]] = [:], from = text.startIndex
        while let r = text.range(of: "\"unlock\":[", range: from..<text.endIndex) {
            from = r.upperBound
            guard let kr = text.range(of: "{\"key\":\"", options: .backwards, range: text.startIndex..<r.lowerBound),
                  let ke = text[kr.upperBound...].firstIndex(of: "\""),
                  let arr = embedded(String(text[r.lowerBound...]), after: "\"unlock\":") as? [String], !arr.isEmpty else { continue }
            let k = String(text[kr.upperBound..<ke])
            if out[k] == nil { out[k] = arr }
        }
        return out
    }
    static func buildUp(deckId: String) async -> TFTBoard.BuildUp {
        if let hit = buildUpCache[deckId] { return hit }
        var req = URLRequest(url: URL(string: "https://op.gg/ko/tft/meta-trends/comps/\(deckId)")!)
        req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        guard let (d, r) = try? await net.data(for: req), let html = String(data: d, encoding: .utf8) else { return [:] }
        let b = parseBuildUp(html)
        similar[deckId] = parseSimilar(html)
        // 페이지는 받았는데 배치 자료가 없으면 빈 값도 저장 (안 그러면 1.5초마다 페이지를 통째로 다시 받음)
        if !b.isEmpty || (r as? HTTPURLResponse)?.statusCode == 200 { buildUpCache[deckId] = b }
        return b
    }

    // 페이지 스크립트 안 JSON 에서 marker("\"buildUp\":" 등) 바로 뒤의 [..] 또는 {..} 하나를 꺼냄 (문자열 안 괄호는 건너뜀)
    static func embedded(_ text: String, after marker: String) -> Any? {
        guard let open = text.range(of: marker)?.upperBound, open < text.endIndex else { return nil }
        var depth = 0, inString = false, escaped = false
        for i in text[open...].indices {
            let c = text[i]
            if escaped { escaped = false; continue }
            if c == "\\" { escaped = true; continue }
            if c == "\"" { inString.toggle(); continue }
            if inString { continue }
            if c == "[" || c == "{" { depth += 1 } else if c == "]" || c == "}" { depth -= 1 }
            if depth == 0 { return try? JSONSerialization.jsonObject(with: Data(text[open...i].utf8)) }
        }
        return nil
    }

    static func unescape(_ html: String) -> String {
        html.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    // 사이트 자료는 유닛·아이템·시너지를 같은 페이지 tables 의 번호로 줌 → 키로 바꾼 유닛·시너지 dict 를 만드는 함수 둘
    static func resolver(_ text: String) -> (unit: ([String: Any]) -> [String: Any]?, trait: ([String: Any]) -> [String: Any]?) {
        let tables = embedded(text, after: "\"tables\":") as? [String: Any] ?? [:]
        func keys(_ t: String) -> [String] { (tables[t] as? [[String: Any]] ?? []).map { $0["key"] as? String ?? "" } }
        let champs = keys("champions"), items = keys("items"), traits = keys("traits")
        func at(_ a: [String], _ i: Any?) -> String? { (i as? Int).flatMap { a.indices.contains($0) ? a[$0] : nil } }
        return ({ u in
            guard let k = at(champs, u["champion"]) else { return nil }
            return ["key": k, "items": (u["items"] as? [Any] ?? []).compactMap { at(items, $0) }, "tier": u["star"] ?? 0,
                    "cell": u["cell"] ?? NSNull(), "isCore": u["isCore"] ?? false, "role": u["role"] ?? NSNull(), "priority": u["priority"] ?? NSNull()]
        }, { t in at(traits, t["trait"]).map { ["key": $0, "style": t["style"] ?? 0, "numUnits": t["count"] ?? 0] } })
    }

    // 사이트 조합 목록을 MCP 덱과 같은 모양으로: 유닛·아이템·시너지는 tables 의 번호로 와서 키로 바꾼다
    static func parseWebComps(_ html: String) -> [[String: Any]] {
        let text = unescape(html)
        guard let comps = embedded(text, after: "\"comps\":") as? [[String: Any]] else { return [] }
        let r = resolver(text)
        return comps.compactMap { c in
            guard let id = c["id"] as? String, let st = c["stats"] as? [String: Any] else { return nil }
            var badge: [[String: Any]] = []
            if let d = c["difficulty"] as? Int { badge.append(["key": "difficulty", "value": d]) }
            if c["isReroll"] as? Bool == true, let l = c["strategyLevel"] as? Int { badge.append(["key": "reroll", "value": l]) }
            return [
                "id": id, "name": ["ko_KR": c["name"] as? String ?? "?"], "badge": badge,
                "stat": ["opTier": st["tier"] ?? "-", "deck": st],
                "units": (c["units"] as? [[String: Any]] ?? []).compactMap(r.unit),
                "traits": (c["traits"] as? [[String: Any]] ?? []).compactMap(r.trait),
            ]
        }
    }

    static func parseBuildUp(_ html: String) -> TFTBoard.BuildUp {
        let text = unescape(html), r = resolver(text)
        guard let list = embedded(text, after: "\"buildUp\":") as? [[String: Any]] else { return [:] }
        var all: [Int: [TFTBoard.Variant]] = [:]
        for b in list {
            guard let l = b["level"] as? Int, var units = b["units"] as? [[String: Any]] else { continue }
            var tr = b["traits"] as? [[String: Any]] ?? []
            if units.first?["champion"] != nil { units = units.compactMap(r.unit); tr = tr.compactMap(r.trait) }  // 번호로 온 새 형식
            all[l, default: []].append(.init(units: units.compactMap(TFTBoard.unit), traits: tr.compactMap(TFTBoard.trait),
                                              play: b["play"] as? Int ?? 0, win: b["win"] as? Int ?? 0))
        }
        // 판 수 많은 순 후보 9개까지(OP.GG 앱과 같음), 대표는 가장 많이 쓰인 것
        return all.mapValues { v in
            let top = Array(v.sorted { $0.play > $1.play }.prefix(9))
            return (top[0].units, top[0].traits, top)
        }
    }

    // TFT 메타 덱 상위 5개
    static func metaDecks(_ decks: [[String: Any]]) -> [String] {
        if decks.isEmpty { return ["OP.GG 메타 덱을 불러오지 못했어요"] }
        return ["메타 덱 (OP.GG)"] + decks.prefix(5).map { d in
            let name = (d["name"] as? [String: Any])?["ko_KR"] as? String ?? "?"
            let stat = d["stat"] as? [String: Any]
            let deck = stat?["deck"] as? [String: Any]
            return String(format: "[%@] %@ · 평균 %.2f등 · 순방 %.0f%%",
                          stat?["opTier"] as? String ?? "-", name,
                          deck?["avgPlacement"] as? Double ?? 0, (deck?["top4Rate"] as? Double ?? 0) * 100)
        }
    }

    // OP.GG 롤 응답은 JSON 이 아니라 "class X: a,b" 머리말 + X(값, 값) 꼴이라 직접 푼다
    static func parse(_ text: String) -> Any? {
        var fields: [String: [String]] = [:]
        var body = ""
        for line in text.split(separator: "\n") {
            if line.hasPrefix("class "), let colon = line.firstIndex(of: ":") {
                let name = line[line.index(line.startIndex, offsetBy: 6)..<colon]
                fields[String(name)] = line[line.index(after: colon)...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty { body = String(line) }
        }
        var s = Substring(body)
        return value(&s, fields)
    }

    private static func value(_ s: inout Substring, _ fields: [String: [String]]) -> Any? {
        s = s.drop(while: { $0 == " " })
        guard let c = s.first else { return nil }
        if c == "\"" {  // JSON 문자열 그대로
            var i = s.index(after: s.startIndex), esc = false
            while i < s.endIndex, esc || s[i] != "\"" { esc = !esc && s[i] == "\\"; i = s.index(after: i) }
            guard i < s.endIndex else { return nil }
            let lit = s[s.startIndex...i]
            s = s[s.index(after: i)...]
            return try? JSONSerialization.jsonObject(with: Data(lit.utf8), options: .fragmentsAllowed)
        }
        if c == "[" { s = s.dropFirst(); return list(&s, close: "]", fields) }
        if c.isLetter {
            let ident = String(s.prefix(while: { $0.isLetter || $0.isNumber || $0 == "_" }))
            s = s.dropFirst(ident.count)
            if s.first == "(" {
                s = s.dropFirst()
                let args = list(&s, close: ")", fields)
                return Dictionary(zip(fields[ident] ?? [], args), uniquingKeysWith: { a, _ in a })
            }
            return ["true": true, "false": false][ident] as Any? ?? NSNull()
        }
        let num = s.prefix(while: { "-+.0123456789eE".contains($0) })
        s = s.dropFirst(num.count)
        return Double(num)
    }

    private static func list(_ s: inout Substring, close: Character, _ fields: [String: [String]]) -> [Any] {
        var out: [Any] = []
        while true {
            s = s.drop(while: { $0 == " " || $0 == "," })
            guard let c = s.first else { return out }
            if c == close { s = s.dropFirst(); return out }
            guard let v = value(&s, fields) else { return out }
            out.append(v)
        }
    }

    static func selfTest() {
        let g = parseAugmentGrades(#"x \"augments\":[{\"key\":\"DA_A\",\"opTier\":\"OP\",\"sourceVersion\":\"19.1\"},{\"key\":\"DA_B\",\"opTier\":\"C\"}]"#)
        assert(g == ["DA_A": "OP", "DA_B": "C"], "parseAugmentGrades \(g)")
        let t = parseTFTMeta(#"{\"key\":\"DA_Annie19\",\"name\":\"애니\",\"imageUrl\":\"https://c-tft-api.op.gg/img/set/19/tft-champion/tiles/annie.jpg\",\"splashImageUrl\":\"https://x/a.webp\",\"cost\":2,\"ability\":{}} {\"key\":\"DA_Jazz19\",\"name\":\"재즈\",\"imageUrl\":\"https://c-tft-api.op.gg/img/set/19/tft-trait/jazz.svg\",\"description\":\"\"} {\"key\":\"DA_Annie19\",\"name\":\"애니\",\"imageUrl\":\"https://c-tft-api.op.gg/img/set/19/tft-champion/tiles/annie.jpg\"}"#)
        assert(t["DA_Annie19"]?.name == "애니" && t["DA_Annie19"]?.cost == 2 && t["DA_Annie19"]?.kind == "tft-champion" && t["DA_Jazz19"]?.kind == "tft-trait", "parseTFTMeta \(t)")
        let tt = parseTraitTable(#"{\"traits\":[{\"key\":\"X\",\"name\":\"x\"}],\"z\":{\"traits\":[{\"key\":\"IS\",\"champions\":\"$81:x\"}]},\"y\":{\"traits\":[{\"key\":\"IS\",\"levels\":[{\"count\":5},{\"count\":3}],\"champions\":[\"A\",{\"key\":\"B\"}]}]}}"#)
        assert(tt["IS"]?.levels == [3, 5] && tt["IS"]?.champions == ["A", "B"] && tt["X"] == nil, "parseTraitTable \(tt)")
        let ib = parseItemBuilds(#"{"data":[{"characterId":"A","itemNames":["X","Y","Z"],"itemCount":5,"avgPlacement":4.2,"top4Rate":0.5},{"characterId":"A","itemNames":["P","Q","R"],"itemCount":9,"avgPlacement":3.9,"top4Rate":0.6}]}"#)
        assert(ib.map(\.items) == [["P", "Q", "R"], ["X", "Y", "Z"]], "parseItemBuilds")
        let w = parseWebComps(#"x \"tables\":{\"champions\":[{\"key\":\"DA_Annie19\"},{\"key\":\"DA_Tibbers19\"}],\"items\":[{\"key\":\"DA_IE\"}],\"traits\":[{\"key\":\"DA_Jazz19\"}]},\"x\":1 \"comps\":[{\"id\":\"c1\",\"name\":\"애니 [덱]\",\"stats\":{\"tier\":\"OP\",\"avgPlacement\":3.82},\"difficulty\":1,\"isReroll\":true,\"strategyLevel\":6,\"units\":[{\"champion\":1,\"items\":[0],\"star\":3,\"cell\":null}],\"traits\":[{\"count\":2,\"style\":2,\"trait\":0}]}]"#)
        assert(w.count == 1 && (w[0]["units"] as? [[String: Any]])?.first?["key"] as? String == "DA_Tibbers19"
               && ((w[0]["units"] as? [[String: Any]])?.first?["items"] as? [String]) == ["DA_IE"]
               && (w[0]["traits"] as? [[String: Any]])?.first?["key"] as? String == "DA_Jazz19"
               && (w[0]["stat"] as? [String: Any])?["opTier"] as? String == "OP" && (w[0]["badge"] as? [Any])?.count == 2, "parseWebComps \(w)")
        let b = TFTBoard.units(["units": [["key": "A", "cell": ["x": 1, "y": 4]], ["key": "B", "cell": NSNull()], ["key": "C"]]], stage: "final")
        assert(b.map { "\($0.key)\($0.x)\($0.y)" } == ["A14", "B24", "C34"], "자리 없는 유닛 채우기 \(b)")
        let sample = """
        class LolGetChampionAnalysis: data
        class Data: summary,core_items,runes
        class Summary: average_stats
        class AverageStats: win_rate,tier
        class CoreItems: ids_names,play,win
        class Runes: primary_page_name,primary_rune_names

        LolGetChampionAnalysis(Data(Summary(AverageStats(0.51,1)),CoreItems(["악의","그림자\\"불꽃"],7105,3852),Runes("지배",["감전","피의 맛"])))
        """
        assert(grades([70, 90, 80, 60, 50, 85, 75, 65, 55, 95]) == ["B", "S", "A", "C", "D", "A", "B", "C", "D", "S"], "grades")
        let decks: [[String: Any]] = [
            ["name": ["ko_KR": "햇빛 유나라"], "traits": [["key": "S", "style": 4], ["key": "E", "style": 1], ["key": "X", "style": 0]],
             "units": [["key": "U", "isCore": true], ["key": "V", "isCore": false]]],
            ["name": ["ko_KR": "다른 덱"], "traits": [["key": "Z", "style": 2]], "units": []],
        ]
        let names = ["S": "햇빛", "E": "처형자", "X": "엉뚱", "U": "유나라"]
        let li = ##"<li class="flex w-full items-center gap-4 border-t x"><img alt="전환: 혼돈" src="a"/><svg><path fill="#EB9C00" d="M2 0h20"></path><path fill="#fff" fill-rule="evenodd" d="M13 15h2V6.5L13.5 5z"></path></svg></li>"##
        assert(parseMayhem("<ul>" + li + li.replacingOccurrences(of: "전환: 혼돈", with: "되풀이").replacingOccurrences(of: "M13 15h2V6.5", with: "M15 7V5H9v10") + "</ul>")
               == ["전환: 혼돈": "A", "되풀이": "E"], "parseMayhem")
        let blocks = itemBlocks(["starter_items": ["ids": [1055.0]], "core_items": ["ids": [3031.0], "play": 10.0, "win": 6.0, "pick_rate": 0.2],
                                 "fourth_items": [["ids": [3036.0]], ["ids": [3036.0]], ["ids": [3072.0]]]])
        assert(blocks.map(\.title) == ["시작 아이템", "핵심 아이템 · 승률 60.0% · 픽률 20.0%", "4번째 아이템 후보"] && blocks[2].ids == [3036, 3072], "itemBlocks")
        let near = closestDecks(seen: ["S", "X"], decks: decks, name: { names[$0] })
        assert(near.lines == ["내 시너지  엉뚱, 햇빛", "가까운 덱  햇빛 유나라 (시너지 1/2) · 핵심 유나라"], "closestDecks")
        assert((near.best?["name"] as? [String: Any])?["ko_KR"] as? String == "햇빛 유나라", "closest best")
        assert(closestDecks(seen: [], decks: decks, name: { names[$0] }).lines.isEmpty)
        let page = #"x self.__next_f.push([1,"{\"buildUp\":[{\"level\":4,\"play\":5,\"units\":[{\"key\":\"A\",\"star\":2,\"cell\":{\"x\":1,\"y\":2},\"items\":[],\"name\":\"[괄호]\"}]},{\"level\":4,\"play\":9,\"units\":[{\"key\":\"B\",\"star\":1,\"cell\":{\"x\":3,\"y\":4},\"items\":[\"I\"]}],\"traits\":[{\"key\":\"T\",\"count\":3,\"style\":2}]}],\"x\":1}"])"#
        let bu = parseBuildUp(page)
        assert(bu[4]?.variants.map(\.play) == [9, 5], "parseBuildUp 후보는 판 수 순")
        assert(bu.count == 1 && bu[4]?.units.first?.key == "B" && bu[4]?.units.first?.items == ["I"] && bu[4]?.units.first?.x == 3, "parseBuildUp")
        assert(bu[4]?.traits.first?.count == 3 && bu[4]?.traits.first?.style == 2, "parseBuildUp traits")
        let bu2 = parseBuildUp(#"{\"tables\":{\"champions\":[{\"key\":\"A\"},{\"key\":\"B\"}],\"items\":[{\"key\":\"I\"}],\"traits\":[{\"key\":\"T\"}]},\"buildUp\":[{\"level\":5,\"play\":3,\"units\":[{\"champion\":1,\"items\":[0],\"star\":2,\"cell\":{\"x\":2,\"y\":3}}],\"traits\":[{\"count\":2,\"style\":1,\"trait\":0}]}]}"#)
        assert(bu2[5]?.units.first?.key == "B" && bu2[5]?.units.first?.items == ["I"] && bu2[5]?.traits.first?.key == "T", "parseBuildUp 번호 형식 \(bu2)")
        let deck: [String: Any] = ["traits": [["key": "A", "numUnits": 2, "style": 1], ["key": "B", "numUnits": 3, "style": 3], ["key": "C", "numUnits": 1, "style": 0]]]
        assert(TFTBoard.traits(deck, stage: "final").map(\.key) == ["B", "A"], "traits order")
        assert(blurb("S", popular: true) == "성능과 선호도가 모두 좋음" && blurb("B", popular: true) == "자주 고르는 무난한 픽"
               && blurb("D", popular: true) == "성적이 낮은 편" && blurb("C", popular: false) == "안정적인 선택", "blurb")
        let d = (parse(sample) as? [String: Any])?["data"] as? [String: Any]
        let core = (d?["core_items"] as? [String: Any])?["ids_names"] as? [String]
        assert(core == ["악의", "그림자\"불꽃"], "core items")
        assert(((d?["summary"] as? [String: Any])?["average_stats"] as? [String: Any])?["win_rate"] as? Double == 0.51, "win rate")
        assert((d?["runes"] as? [String: Any])?["primary_page_name"] as? String == "지배", "runes")
        let ul = parseUnlocks(#"{\"key\":\"DA_Zac19\",\"name\":\"자크\",\"ability\":{\"a\":1},\"unlock\":[\"요구 사항: 7레벨\",\"비치 팝 5명\"],\"traits\":[]} {\"key\":\"DA_X\",\"name\":\"x\",\"cost\":1}"#)
        assert(ul == ["DA_Zac19": ["요구 사항: 7레벨", "비치 팝 5명"]], "parseUnlocks \(ul)")
        let sm = parseSimilar(#"{\"similarComps\":[{\"id\":\"a\",\"name\":\"경호대 케넨\",\"stats\":{\"tier\":\"S\",\"avgPlacement\":4.17}}],\"x\":1}"#)
        assert(sm.count == 1 && sm[0].name == "경호대 케넨" && sm[0].tier == "S" && sm[0].avg == 4.17, "parseSimilar")
        print("OPGG.parse self-test OK")
    }
}
