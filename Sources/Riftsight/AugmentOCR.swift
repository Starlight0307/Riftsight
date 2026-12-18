import Foundation
import ScreenCaptureKit
import Vision

// TFT 증강체 선택지는 클라이언트 API 에 없어서, 화면을 찍어 글자를 읽고 등급표와 맞춘다
struct AugmentHit: Identifiable {
    let id = UUID()
    let name: String, tier: String, note: String
    var blurb = "", icon: URL? = nil  // 한 줄 평("안정적인 선택")·아이콘 (롤만)
    let box: CGRect  // Vision 정규화 좌표 (원점 왼쪽 아래)
}

enum AugmentOCR {
    struct Entry { let tier: String; let note: String; var blurb = ""; var icon: URL? = nil }
    typealias Keyed = [String: (String, Entry)]

    // TFT 증강체 성적은 공개 데이터가 없어 사용자가 직접 채우는 등급표를 쓴다 (메뉴 → TFT 등급표 열기)
    static let tftFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Riftsight/tft_tiers.txt")

    // 고치면 다음 화면 읽기부터 바로 반영되도록 매번 읽는다 (파일이 작음)
    static func tft() -> Keyed { keyed(parseTiers((try? String(contentsOf: tftFile, encoding: .utf8)) ?? "")) }

    // 한 줄에 "등급 이름" (예: "S 대출 선지급"). # 뒤는 메모, 등급이 OP·S·A·B·C·D 가 아니면 건너뜀
    static func parseTiers(_ text: String) -> [String: Entry] {
        var out: [String: Entry] = [:]
        for raw in text.split(separator: "\n") {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces)
            guard let sp = line.firstIndex(of: " ") else { continue }
            let tier = line[..<sp].uppercased(), name = line[sp...].trimmingCharacters(in: .whitespaces)
            if order.contains(tier), !name.isEmpty { out[name] = Entry(tier: tier, note: "") }
        }
        return out
    }

    static let order = ["OP", "S", "A", "B", "C", "D"]  // 좋은 순

    static func keyed(_ t: [String: Entry]) -> Keyed {
        Dictionary(t.map { (norm($0.key), ($0.key, $0.value)) }, uniquingKeysWith: { a, _ in a })
    }

    static func norm(_ s: String) -> String { s.filter { !$0.isWhitespace } }

    // OCR 한 줄을 등급표 이름과 맞춘다: 공백 무시 후 같거나, 3글자 이상 이름이 줄에 들어 있으면
    static func match(_ line: String, in k: Keyed, fuzzy allowFuzzy: Bool = true) -> (String, Entry)? {
        let n = norm(line)
        if let hit = k[n] { return hit }
        if let hit = k.filter({ $0.key.count >= 3 && n.contains($0.key) }).max(by: { $0.key.count < $1.key.count }) { return hit.value }
        // 긴 이름은 카드에서 두 줄로 나뉘어 읽히므로 첫 줄(6글자 이상, "업그레이드" 같은 둘째 줄은 거름)이 이름 앞부분이면 인정
        if n.count >= 6, let hit = k.filter({ $0.key.hasPrefix(n) }).min(by: { $0.key.count < $1.key.count }) { return hit.value }
        return allowFuzzy ? fuzzy(n, in: k) : nil
    }

    // 글자 하나를 잘못 읽은 경우(받침·비슷한 모양): 4~6글자는 1글자, 7글자 이상은 2글자까지 틀려도 인정.
    // 가장 가까운 이름이 둘 이상이면 고르지 않는다 (엉뚱한 등급을 띄우느니 안 띄움).
    // 길이는 한 글자 차이까지만: 시너지 "스타 제조기"가 증강체 "스타 제조기 왕관"처럼 뒤가 빠진 이름으로 잡히지 않게
    static func fuzzy(_ n: String, in k: Keyed) -> (String, Entry)? {
        // 숫자·기호는 빼고 비교: 시너지 "신속타격대" + 아래 단계 줄 "2" → "신속타격대2" 가 "신속타격대 왕관"과 2글자 차이로 잡혔음
        let a = Array(n.filter { !$0.isASCII || $0.isLetter })
        guard a.count >= 4 else { return nil }
        var best: (Int, (String, Entry))? = nil, tie = false
        for (key, v) in k where abs(key.count - a.count) <= 1 {
            let d = distance(a, Array(key))
            guard d <= (key.count >= 7 ? 2 : key.count >= 4 ? 1 : 0) else { continue }
            if best == nil || d < best!.0 { best = (d, v); tie = false } else if d == best!.0 { tie = true }
        }
        return tie ? nil : best?.1
    }

    // 편집 거리(글자 넣기·빼기·바꾸기 횟수)
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var prev = Array(0...b.count)
        for (i, ca) in a.enumerated() {
            var cur = [i + 1]
            for (j, cb) in b.enumerated() { cur.append(min(prev[j + 1] + 1, cur[j] + 1, prev[j] + (ca == cb ? 0 : 1))) }
            prev = cur
        }
        return prev[b.count]
    }

    // TFT 증강체 선택 화면은 카드 세 장이 나란히 뜬다. 이름이 하나만 잡히면 다른 글자를 잘못 읽은 것으로 보고 안 띄움
    static func tftChoices(_ hits: [AugmentHit]) -> [AugmentHit] { hits.count >= 2 ? hits : [] }

    static func scan(_ table: Keyed, excluding window: CGWindowID?) async -> [AugmentHit] {
        table.isEmpty ? [] : hits(table, await read(excluding: window))
    }

    static func hits(_ table: Keyed, _ lines: [(String, CGRect)]) -> [AugmentHit] {
        var out: [AugmentHit] = [], seen = Set<String>()
        func add(_ hit: (String, Entry)?, _ box: CGRect) {
            guard let hit, seen.insert(hit.0).inserted else { return }
            out.append(AugmentHit(name: hit.0, tier: hit.1.tier, note: hit.1.note, blurb: hit.1.blurb, icon: hit.1.icon, box: box))
        }
        for (text, box) in lines {
            if let hit = match(text, in: table) { add(hit, box); continue }
            // 두 줄로 나뉜 이름: 바로 아래 줄(가운데가 맞고 한 줄 높이 안쪽)과 이어서 다시 맞춰 본다
            if let below = lines.first(where: { $0.1 != box && abs($0.1.midX - box.midX) < box.width / 2
                && box.minY - $0.1.maxY >= -box.height / 4 && box.minY - $0.1.maxY < box.height * 1.5 }) {
                // 이어 붙인 두 줄엔 글자 틀림 보정을 안 씀: 상점 카드 "스타 제조기" + "자야" 가 "스타 제조기 왕관"과 2글자 차이로 잡혔음
                add(match(text + below.0, in: table, fuzzy: false), box.union(below.1))
            }
        }
        return out
    }

    // 화면을 찍어 글자 줄과 위치(Vision 정규화 좌표)를 돌려준다. 증강체·TFT 시너지가 함께 씀
    static let gameApps: Set<String> = ["com.riotgames.LeagueofLegends.GameClient", "com.riotgames.league.teamfighttactics"]
    static var denied = false  // 마지막 화면 찍기가 권한 때문에 실패했는지 (오버레이에 알려 줌)
    static func read(excluding window: CGWindowID?) async -> [(String, CGRect)] {
        let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        denied = content == nil
        guard let content,
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else { return [] }
        // 롤·TFT 게임 창이 없으면 읽지 않음
        let games = content.windows.filter { gameApps.contains($0.owningApplication?.bundleIdentifier ?? "") }
        guard !games.isEmpty else { return [] }
        // 디스코드 화면 공유처럼 게임 창 하나만 찍음(desktopIndependentWindow): 위에 겹친 다른 창·내 오버레이는 안 찍히고,
        // 창 크기만큼만 읽어 CPU 절약. 그림 = 창 자체라 창 위치(frame)로 화면 좌표로 되돌림.
        // (예전 SCContentFilter(display:including:) 는 창을 그림 왼쪽 끝으로 옮겨 그려 위치가 어긋났음 — 그것과 다른 방식)
        guard let game = games.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return [] }
        let D = display.frame.size
        let crop = game.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let cfg = SCStreamConfiguration()
        cfg.width = Int(crop.width) * 2
        cfg.height = Int(crop.height) * 2
        cfg.ignoreShadowsSingleWindow = true
        guard crop.width > 0, let img = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: game), configuration: cfg) else { return [] }

        // 화면 전체를 한 번에 읽으면 왼쪽 시너지 목록 줄을 절반쯤 빠뜨림(실측: 펜타킬·학살자 등 누락) → 그 부분만 잘라 한 번 더 읽어 바꿔 넣음.
        // 시너지 목록 영역 = 창 그림의 왼쪽 25%, 위에서 12~85% (Vision 좌표: 왼쪽 아래 원점)
        let panel = CGRect(x: 0, y: 0.15, width: 0.25, height: 0.73)
        var lines = recognize(img).filter { !panel.contains(CGPoint(x: $0.1.midX, y: $0.1.midY)) }
        let W = Double(img.width), H = Double(img.height)
        if let part = img.cropping(to: CGRect(x: 0, y: H * (1 - panel.maxY), width: W * panel.width, height: H * panel.height)) {
            lines += recognize(part).map { ($0.0, fromPart($0.1, part: panel)) }
        }
        // 게임 창만 찍으니 다른 앱 글자(예: VS Code "최적화")는 애초에 안 들어옴
        return lines.map { ($0.0, toDisplay($0.1, crop: crop, display: D)) }
    }

    // 잘라 낸 부분 그림 안 Vision 좌표 → 전체 그림 Vision 좌표 (둘 다 왼쪽 아래 원점, 0~1)
    static func fromPart(_ b: CGRect, part p: CGRect) -> CGRect {
        CGRect(x: p.minX + b.minX * p.width, y: p.minY + b.minY * p.height, width: b.width * p.width, height: b.height * p.height)
    }

    // 그림 한 장 글자 인식: (글자, Vision 좌표 상자)
    static func recognize(_ img: CGImage) -> [(String, CGRect)] {
        let req = VNRecognizeTextRequest()
        req.recognitionLanguages = ["ko-KR", "en-US"]
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false  // 챔피언·증강체 이름엔 맞춤법 보정이 도움 안 되고 약 20% 느려짐
        try? VNImageRequestHandler(cgImage: img).perform([req])
        return (req.results ?? []).compactMap { obs in obs.topCandidates(1).first.map { ($0.string, obs.boundingBox) } }
    }

    // 잘라 찍은 그림 안 Vision 좌표(왼쪽 아래 원점, 0~1) → 화면 전체 기준 같은 좌표. crop 은 화면 점 단위, 왼쪽 위 원점
    static func toDisplay(_ b: CGRect, crop: CGRect, display D: CGSize) -> CGRect {
        CGRect(x: (crop.minX + b.minX * crop.width) / D.width,
               y: 1 - (crop.minY + (1 - b.minY) * crop.height) / D.height,
               width: b.width * crop.width / D.width, height: b.height * crop.height / D.height)
    }

    // 직접 적은 등급은 그대로 두고, 나머지는 OP.GG 웹 등급으로 채운다(메모에 OP.GG 표시 → 다음 갱신 때 새 값으로 바뀜)
    static func mergeTiers(_ old: String, _ augs: [(name: String, rarity: String, grade: String)]) -> String {
        let grades = parseTiers(old)
        let auto = Set(old.split(separator: "\n").filter { $0.hasSuffix("· OP.GG") }.compactMap { l in
            grades.keys.first { l.contains(" \($0)  #") } })
        let head = "# 맨 앞 등급(OP·S·A·B·C·D)을 고치면 그 줄은 직접 정한 등급으로 남습니다(메모의 'OP.GG'를 지우세요). ? 로 남긴 줄은 쓰지 않습니다. # 뒤는 메모.\n"
        return head + augs.sorted { ($0.rarity, $0.name) < ($1.rarity, $1.name) }.map { a in
            let web = order.contains(a.grade) ? a.grade : nil
            if let mine = grades[a.name], !auto.contains(a.name) { return "\(mine.tier) \(a.name)  # \(a.rarity)" }
            return web.map { "\($0) \(a.name)  # \(a.rarity) · OP.GG" } ?? "? \(a.name)  # \(a.rarity)"
        }.joined(separator: "\n") + "\n"
    }

    static func selfTest() {
        // 등급표 없이 매칭 규칙만 확인
        // 화면 1000×500 중 (100,50)에서 400×200 을 잘라 찍었을 때: 잘린 그림의 왼쪽 아래 끝 = 화면 x 0.1, y(아래 원점) 1-(50+200)/500
        let r = toDisplay(CGRect(x: 0, y: 0, width: 1, height: 1), crop: CGRect(x: 100, y: 50, width: 400, height: 200), display: CGSize(width: 1000, height: 500))
        assert(abs(r.minX - 0.1) < 1e-9 && abs(r.minY - 0.5) < 1e-9 && abs(r.width - 0.4) < 1e-9 && abs(r.height - 0.4) < 1e-9, "toDisplay \(r)")
        // 시너지 목록 부분 그림의 왼쪽 아래·오른쪽 위 끝은 그 영역의 모서리로 돌아와야 함
        let part = CGRect(x: 0, y: 0.15, width: 0.25, height: 0.73)
        assert(fromPart(CGRect(x: 0, y: 0, width: 1, height: 1), part: part) == part, "fromPart 전체")
        let half = fromPart(CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), part: part)
        assert(abs(half.minX - 0.125) < 1e-9 && abs(half.minY - 0.515) < 1e-9 && abs(half.height - 0.073) < 1e-9, "fromPart 가운데 \(half)")
        let k = keyed(["대출 선지급": Entry(tier: "A", note: ""), "초월": Entry(tier: "S", note: ""), "꽃피는 새벽의 검 업그레이드": Entry(tier: "B", note: ""), "업그레이드: 즈롯 차원문": Entry(tier: "C", note: "")])
        func m(_ l: String) -> String? { match(l, in: k)?.0 }
        assert(m("대출 선지급") == "대출 선지급")
        assert(m("대출선지급 II") == "대출 선지급")
        assert(m("초월") == "초월")
        assert(m("초월적인 힘") == nil, "2글자 이름은 정확히 같을 때만")
        assert(m("꽃피는 새벽의 검") == "꽃피는 새벽의 검 업그레이드", "two-line name")
        assert(m("업그레이드") == nil, "short prefix")
        assert(m("대줄 선지급") == "대출 선지급", "한 글자 오인식")
        assert(m("대줄 선지금") == nil, "4~6글자는 두 글자 틀리면 안 됨")
        assert(m("꽃피는 새벽의 겁 업그레이도") == "꽃피는 새벽의 검 업그레이드", "긴 이름은 두 글자까지")
        let crown = keyed(["스타 제조기 왕관": Entry(tier: "C", note: ""), "최적화": Entry(tier: "S", note: "")])
        assert(match("스타 제조기", in: crown) == nil, "시너지 이름(뒤 두 글자 빠짐)은 왕관 증강체가 아님")
        assert(tftChoices(hits(crown, [("최적화", CGRect(x: 0.4, y: 0.5, width: 0.05, height: 0.03))])).isEmpty, "증강체 하나만 보이면 선택 화면이 아님")
        assert(distance(Array("abc"), Array("")) == 3 && distance(Array(""), Array("ab")) == 2 && distance(Array("kitten"), Array("sitting")) == 3)
        let two = hits(k, [("꽃피는", CGRect(x: 0.40, y: 0.50, width: 0.06, height: 0.03)),
                           ("새벽의 검 업그레이드", CGRect(x: 0.38, y: 0.465, width: 0.10, height: 0.03)),
                           ("대출 선지급", CGRect(x: 0.70, y: 0.50, width: 0.08, height: 0.03))])
        assert(two.map(\.name) == ["꽃피는 새벽의 검 업그레이드", "대출 선지급"], "두 줄 이름 잇기: \(two.map(\.name))")
        let tied = keyed(["대출 선지급": Entry(tier: "A", note: ""), "대출 선지금": Entry(tier: "B", note: "")])
        assert(match("대출 선지굽", in: tied) == nil, "가까운 이름이 둘이면 안 고름")
        let p = parseTiers("# 메모\nS 대출 선지급  # 골드\n? 초월\na 빛나는 별\nX 엉뚱\nop 최고\n")
        assert(p["최고"]?.tier == "OP" && p.count == 3 && p["대출 선지급"]?.tier == "S" && p["빛나는 별"]?.tier == "A", "parseTiers")
        let m = mergeTiers("S 대출 선지급\nA 사라진 증강체\n", [("대출 선지급", "골드", "C"), ("새 증강체", "실버", ""), ("최고", "프리즘", "OP")])
        assert(m.contains("S 대출 선지급  # 골드\n") && m.contains("? 새 증강체  # 실버") && !m.contains("사라진"), "직접 정한 등급 유지")
        assert(m.contains("OP 최고  # 프리즘 · OP.GG"), "OP 등급 그대로")
        assert(mergeTiers(m, [("대출 선지급", "골드", "C"), ("새 증강체", "실버", ""), ("최고", "프리즘", "OP")]) == m, "같은 목록이면 그대로")
        let m2 = mergeTiers(m, [("대출 선지급", "골드", "C"), ("새 증강체", "실버", "B"), ("최고", "프리즘", "A")])
        assert(m2.contains("A 최고  # 프리즘 · OP.GG") && m2.contains("B 새 증강체  # 실버 · OP.GG") && m2.contains("S 대출 선지급  # 골드\n"), "자동 등급은 새 값으로")
        assert(parseTiers(m2)["최고"]?.tier == "A", "메모 붙은 줄도 읽힘")
        let kw = keyed(["신속타격대 왕관": Entry(tier: "C", note: "")])
        assert(match("신속타격대" + "2", in: kw) == nil, "시너지 + 단계 숫자를 왕관 증강으로 오인")
        assert(match("신속타격대 왕괸", in: kw)?.0 == "신속타격대 왕관", "한 글자 틀린 증강은 그대로 맞춤")
        let kj = keyed(["스타 제조기 왕관": Entry(tier: "C", note: ""), "대출 선지급": Entry(tier: "A", note: "")])
        assert(hits(kj, [("스타 제조기", CGRect(x: 0.5, y: 0.1, width: 0.05, height: 0.01)), ("자야", CGRect(x: 0.5, y: 0.085, width: 0.02, height: 0.01))]).isEmpty,
               "상점 카드 시너지 + 챔피언 이름을 왕관 증강으로 오인")
        print("AugmentOCR.match self-test OK")
    }
}
