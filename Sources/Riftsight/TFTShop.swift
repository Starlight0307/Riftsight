import SwiftUI

// TFT 상점 알림·시너지 추천 (OP.GG 오버레이의 Shop Highlights · Synergy Build Marks 와 같은 역할).
// 화면 글자 인식 줄에서 상점 카드(챔피언 이름 줄)와 내 시너지 개수를 찾아 계산한다.
enum TFTShop {
    struct Card: Identifiable {
        let id = UUID()
        let key: String, box: CGRect, gap: CGFloat  // box: 이름 줄(Vision 정규화), gap: 옆 카드까지 거리(카드 폭)
        let inDeck: Bool
        let mark: Mark?
    }
    // 사면 시너지가 켜지거나 오름(up) / 다음 단계까지 진행(count/next)
    struct Mark { let trait: String, count: Int, next: Int, up: Bool }

    // 시너지 이름 맞추기용: 공백 없애고 소문자, 화면 글자에서 I 가 l 로 읽히는 일이 잦아 l → i
    static func loose(_ s: String) -> String { AugmentOCR.norm(s).lowercased().replacingOccurrences(of: "l", with: "i") }

    // 왼쪽 시너지 목록 한 칸: [큰 숫자] 이름 / 아래 줄. 켜진 시너지는 아래 줄이 단계("3 > 5 > 7")이고 개수는 왼쪽 큰 숫자,
    // 꺼진 시너지는 아래 줄이 "1 / 2"(첫 숫자 = 개수). 숫자 1 은 I·l·| 로 읽히기도 함
    static func myTraits(_ lines: [(String, CGRect)], key: (String) -> String?) -> [String: Int] {
        func num(_ s: Substring) -> Int? { Int(s) ?? (["I", "l", "|", "["].contains(String(s)) ? 1 : nil) }
        var out: [String: Int] = [:]
        for (text, box) in lines {
            let t = text.trimmingCharacters(in: .whitespaces)
            let parts = t.split(separator: " ", maxSplits: 1)
            var lead: Int? = nil, name = t
            if parts.count == 2, let n = num(parts[0]), key(String(parts[1])) != nil { lead = n; name = String(parts[1]) }
            guard let k = key(name) else { continue }
            let below = lines.filter { $0.1.maxY <= box.minY + box.height * 0.3 && box.minY - $0.1.maxY < box.height * 1.2 && abs($0.1.minX - box.minX) < box.height * 2 }
                .max { $0.1.maxY < $1.1.maxY }?.0 ?? ""
            let left = lines.first { $0.1.maxX <= box.minX + box.height * 0.2 && box.minX - $0.1.maxX < box.height * 3 && abs($0.1.midY - box.midY) < box.height }
                .flatMap { num(Substring($0.0.trimmingCharacters(in: .whitespaces))) }
            // 왼쪽 목록의 시너지만: 앞에 개수가 붙었거나, 이름 아래 줄이 단계 줄("3 > 5 > 7"·"1 / 2", "112"로 읽히기도)이어야 함.
            // 상점 카드에 적힌 시너지 이름(아래 줄이 챔피언 이름·다른 시너지)은 제외
            let stepLine = !below.isEmpty && below.allSatisfy { $0.isNumber || " >/|Il~≥".contains($0) }
            guard lead != nil || stepLine else { continue }
            let firstDigit = below.first(where: \.isNumber).flatMap { Int(String($0)) }
            if let n = lead ?? left { out[k] = n }
            else if below.contains(">") { out[k] = firstDigit }  // 켜졌는데 큰 숫자를 못 읽음 → 최소 첫 단계
            else if let n = firstDigit { out[k] = n }
        }
        return out
    }

    // 상점: 챔피언 이름과 똑같은 줄 중 같은 높이에 2개 이상 나란한 무리 (카드 아래쪽 이름)
    static func shop(_ lines: [(String, CGRect)], aspect: CGFloat = 1.547, champ: (String) -> String?) -> [(key: String, box: CGRect, gap: CGFloat)] {
        let named = lines.compactMap { l in champ(l.0.trimmingCharacters(in: .whitespaces)).map { (key: $0, box: l.1) } }
        var rows: [[(key: String, box: CGRect)]] = []
        for n in named {
            if let i = rows.firstIndex(where: { abs($0[0].box.minY - n.box.minY) < n.box.height * 0.5 }) { rows[i].append(n) } else { rows.append([n]) }
        }
        guard let row = rows.filter({ $0.count >= 2 }).max(by: { $0.count < $1.count }) else { return [] }
        let xs = row.map(\.box.minX).sorted()
        // 카드 폭: 이웃 이름 사이 거리 중 가장 짧은 것. 산 칸이 비면 두세 배로 벌어지므로 글자 높이로 어림한 폭(≈ 글자 높이 × 11.5,
        // 화면 비율 aspect = 가로/세로)에 가장 가까운 배수로 나눈다
        let est = row[0].box.height * 11.5 / aspect
        let minGap = zip(xs.dropFirst(), xs).map { $0 - $1 }.min() ?? est
        let gap = minGap / max(1, (minGap / est).rounded())
        return row.map { ($0.key, $0.box, gap) }
    }

    // 산 카드 찾기: 지난번 상점에 있던 카드 한 장의 자리가 비고, 나머지 카드는 같은 자리에 그대로면(리롤 아님) 그 카드를 산 것.
    // x = 이름 줄 왼쪽(Vision 정규화), gap = 카드 폭. 상점이 안 보이거나(카드 0~1장) 리롤이면 빈 배열
    static func bought(prev: [(key: String, x: CGFloat)], now: [(key: String, x: CGFloat)], gap: CGFloat) -> [(key: String, x: CGFloat)] {
        func at(_ list: [(key: String, x: CGFloat)], _ x: CGFloat) -> String? { list.first { abs($0.x - x) < gap * 0.3 }?.key }
        let kept = prev.filter { at(now, $0.x) == $0.key }
        let gone = prev.filter { at(now, $0.x) == nil }
        // 나머지가 모두 그대로이고 새 카드가 끼어들지 않았을 때만 (리롤·화면 가림과 구별)
        guard !kept.isEmpty, kept.count + gone.count == prev.count, now.count == kept.count else { return [] }
        return gone
    }

    static func mark(_ champ: String, mine: [String: Int], champTraits: [String: [String]], levels: [String: [Int]]) -> Mark? {
        let marks = (champTraits[champ] ?? []).compactMap { t -> Mark? in
            guard let lv = levels[t], let first = lv.first, first > 1 else { return nil }  // 고유 시너지(1명) 제외
            let n = (mine[t] ?? 0) + 1
            if lv.contains(n) { return Mark(trait: t, count: n, next: n, up: true) }
            return lv.first { $0 > n }.map { Mark(trait: t, count: n, next: $0, up: false) }
        }
        // 켜지는 것 우선, 그다음 남은 개수가 적은 것
        return marks.min { ($0.up ? 0 : 1, $0.next - $0.count) < ($1.up ? 0 : 1, $1.next - $1.count) }
    }

    static func selfTest() {
        func r(_ x: Double, _ y: Double, _ w: Double = 0.03) -> CGRect { CGRect(x: x, y: y, width: w, height: 0.011) }
        let keys = ["ionicspark": "IS", "신동": "PR", "경호대": "BG"]
        let k = { (s: String) in keys[loose(s)] }
        let mine = myTraits([("5 lonic Spark", r(0.19, 0.627)), ("3>5", r(0.199, 0.62)), ("신동", r(0.192, 0.533)), ("1/2", r(0.19, 0.521)),
                             ("경호대", r(0.19, 0.600)), ("112", r(0.19, 0.586))], key: k)
        assert(mine == ["IS": 5, "PR": 1, "BG": 1], "myTraits \(mine)")
        let m2 = myTraits([("2", r(0.18, 0.60, 0.006)), ("경호대", r(0.19, 0.600)), ("2>4>6", r(0.19, 0.586)), ("I Ionic Spark", r(0.19, 0.5))], key: k)
        assert(m2 == ["BG": 2, "IS": 1], "myTraits 왼쪽 숫자·I \(m2)")
        // 상점 카드 안 시너지 이름(아래 줄이 챔피언 이름)은 내 시너지가 아님
        let m3 = myTraits([("신동", r(0.5, 0.12)), ("말자하", r(0.5, 0.105))], key: k)
        assert(m3.isEmpty, "상점 카드 시너지 제외 \(m3)")
        let names = ["잭스": "J", "릴리아": "L", "갈리오": "G"]
        let s = shop([("잭스", r(0.369, 0.175)), ("릴리아", r(0.533, 0.175)), ("갈리오", r(0.615, 0.175)), ("갈리오", r(0.05, 0.9))], champ: { names[$0] })
        assert(s.map(\.key) == ["J", "L", "G"] && abs(s[0].gap - 0.082) < 0.001, "shop \(s)")
        let s2 = shop([("잭스", r(0.369, 0.175)), ("갈리오", r(0.533, 0.175))], champ: { names[$0] })
        assert(abs(s2[0].gap - 0.082) < 0.001, "빈 칸 사이 카드 폭 \(s2.map(\.gap))")
        let ct = ["J": ["BG", "U"], "L": ["PR"]], lv = ["BG": [2, 4], "U": [1], "PR": [2, 4, 6], "IS": [3, 5, 7]]
        let m = mark("J", mine: mine, champTraits: ct, levels: lv)
        assert(m?.trait == "BG" && m?.count == 2 && m?.up == true, "mark up")
        assert(mark("L", mine: [:], champTraits: ct, levels: lv).map { ($0.count, $0.next, $0.up) } ?? (0, 0, true) == (1, 2, false), "mark progress")
        let p: [(key: String, x: CGFloat)] = [("A", 0.30), ("B", 0.38), ("C", 0.46), ("D", 0.54), ("E", 0.62)]
        assert(bought(prev: p, now: [("A", 0.30), ("C", 0.461), ("D", 0.54), ("E", 0.62)], gap: 0.08).map(\.key) == ["B"], "산 카드")
        assert(bought(prev: p, now: [("F", 0.30), ("G", 0.38), ("C", 0.46), ("H", 0.54), ("I", 0.62)], gap: 0.08).isEmpty, "리롤은 구매 아님")
        assert(bought(prev: p, now: [], gap: 0.08).isEmpty, "상점 안 보임")
        assert(bought(prev: p, now: p, gap: 0.08).isEmpty, "그대로")
        print("TFTShop self-test OK")
    }
}

// 화면 전체 창 위에 상점 카드 표시: 고른 덱 챔피언은 보라 테두리, 시너지 배지는 카드 오른쪽 위
struct ShopMarks: View {
    let cards: [TFTShop.Card]
    let size: CGSize
    @ObservedObject private var dd = DDragon.shared

    var body: some View {
        ForEach(cards) { c in
            // 카드 폭·높이: OP.GG 상점 칸 비율(1920×1080 에서 폭 191·높이 148·간격 201.9). 이름 줄이 카드 왼쪽 아래
            let w = c.gap * size.width * 0.946, h = w * 0.775, em = 15 * h / 148
            let x = (c.box.minX - c.gap * 0.03) * size.width, bottom = (1 - c.box.minY) * size.height + c.box.height * size.height * 0.6
            ZStack(alignment: .topTrailing) {
                if c.inDeck {
                    RoundedRectangle(cornerRadius: 4).stroke(Color(red: 0.62, green: 0.4, blue: 1), lineWidth: 3)
                    Text("덱").font(.system(size: em, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, em * 0.333).padding(.vertical, em * 0.133)
                        .background(Color(red: 0.62, green: 0.4, blue: 1), in: RoundedRectangle(cornerRadius: em * 0.267))
                        .padding(4)
                } else { Color.clear }
                if let m = c.mark {
                    // OP.GG 칩: 어두운 반투명 바탕, 밝은 글자, 육각 시너지 아이콘. 아직 모자라면(n/N) 흐리게 + 파란 점선
                    HStack(spacing: em * 0.2) {
                        WebImage(url: dd.tftTraitIcon(m.trait)).colorMultiply(.white).padding(em * 0.15).frame(width: em * 1.2, height: em * 1.2)
                            .background(Color.white.opacity(0.15), in: Hex())
                        Text(m.up ? "\(m.count)" : "\(m.count)/\(m.next)").font(.system(size: em, weight: .heavy))
                            .foregroundStyle(OV.hex(0xE8EAF0))
                    }
                    .padding(.horizontal, em * 0.333).padding(.vertical, em * 0.133)
                    .background(Color(red: 10 / 255, green: 12 / 255, blue: 18 / 255).opacity(0.82), in: RoundedRectangle(cornerRadius: em * 0.267))
                    .overlay(RoundedRectangle(cornerRadius: em * 0.267).strokeBorder(m.up ? .clear : Color(red: 110 / 255, green: 177 / 255, blue: 1).opacity(0.6),
                                                                                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .opacity(m.up ? 1 : 0.78)
                    .padding(.top, c.inDeck ? em * 2 : 4).padding(.trailing, 4)
                }
            }
            .frame(width: w, height: h)
            .position(x: x + w / 2, y: bottom - h / 2)
        }
    }
}
