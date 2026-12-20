import AppKit
import SwiftUI

if CommandLine.arguments.contains("--selftest") {
    OPGG.selfTest()
    TFTShop.selfTest()
    AugmentOCR.selfTest()
    League.selfTest()
    Updater.selfTest()
    // 자동 덱: 잠깐 바뀐 가까운 덱은 무시, 계속 바뀌면 그때 바꿈
    MainActor.assumeIsolated {
    let m = Model()
    assert(m.pickAutoDeck(best: "A") == "A")
    assert(m.pickAutoDeck(best: "B") == "A" && m.pickAutoDeck(best: "A") == "A", "한두 번 흔들림은 무시")
    for _ in 1..<Model.autoSwitchChecks { _ = m.pickAutoDeck(best: "B") }
    assert(m.pickAutoDeck(best: "B") == "B", "계속 가까우면 바꿈")
    assert(m.pickAutoDeck(best: nil) == "B", "시너지를 못 읽으면 그대로")
    print("auto deck self-test OK")
    }
    exit(0)
}

@MainActor final class Model: ObservableObject {
    @Published var lines: [String] = []
    @Published var augments: [AugmentHit] = []
    @Published var card: BuildPanel.Info?  // 롤 빌드가 있으면 글줄 대신 빌드·골드·정보 창으로
    @Published var gold: League.Gold?
    @Published var info: [String] = []     // 게임 정보 창 줄(회복·억제기·피해 유형)
    @Published var deckListOpen = false
    @Published var owned: [String: Int] = [:]  // 이번 판에 상점에서 산 챔피언 수 (판 것·회전초밥·전리품은 모름)
    // 산 챔피언이 많이 든 덱부터 (같으면 원래 순서 = 메타 순위)
    func decksByOwned(_ decks: [[String: Any]]) -> [[String: Any]] {
        func n(_ d: [String: Any]) -> Int { Set((d["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }).filter { owned[$0, default: 0] > 0 }.count }
        return decks.enumerated().sorted { (n($0.1), -$0.0) > (n($1.1), -$1.0) }.map(\.1)
    }
    // 덱 고르기 목록: 토글에 따라 산 챔피언이 든 덱만 / 많이 든 순
    func shownDecks() -> [[String: Any]] {
        let d = UserDefaults.standard
        var list = d.bool(forKey: "tftSortOwned") ? decksByOwned(deckList) : deckList
        if d.bool(forKey: "tftOnlyOwned") && !owned.isEmpty {
            list = list.filter { ($0["units"] as? [[String: Any]] ?? []).contains { owned[$0["key"] as? String ?? "", default: 0] > 0 } }
        }
        return list
    }
    @Published var deckExpanded = false    // 덱 창 ⌄ 펼침 (핵심 유닛 아이템). 레벨별 배치는 늘 보임
    // 덱 목록에서 누름: 바로 그 덱(최종 배치)으로 보여 주고, 다음 갱신 때 레벨별 배치·지금 단계로 채움
    func pin(_ d: [String: Any]) {
        pinnedDeck = d["id"] as? String
        deckListOpen = false
        tftDeck = ((d["name"] as? [String: Any])?["ko_KR"] as? String ?? "?", "final", TFTBoard.units(d, stage: "final"),
                   TFTBoard.traits(d, stage: "final"), d, [("최종", TFTBoard.units(d, stage: "final"), true, [])])
    }
    // 시너지 창(그림·색으로 보임): 화면에서 읽은 내 시너지와 가까운 덱. nil 이면 글줄(model.lines)로 보임
    @Published var synergy: (mine: [(key: String, count: Int)], near: [(deck: [String: Any], hit: Int, total: Int)])?
    @Published var deckBoardPick: String? { didSet { deckVariant = 0 } }
    @Published var deckVariant = 0  // 레벨 안 후보 (0 = 가장 많이 쓰인 배치)  // 덱 창 레벨 탭에서 누른 것 (nil = 지금 레벨)
    @Published var deckList: [[String: Any]] = []  // 덱 정보 창 이름을 누르면 펼치는 메타 덱 목록
    @Published var pinnedDeck: String?     // 눌러 고른 덱 id, nil 이면 자동(가까운 덱·1위 덱)
    // 자동으로 고른 덱 id. 화면 글자 인식이 흔들려 가까운 덱이 잠깐 바뀌어도 그대로 두고,
    // 다른 덱이 autoSwitchChecks 번(약 30초) 연속으로 가장 가까울 때만 바꾼다
    var autoDeck: String?, autoCandidate: String?, autoCount = 0
    static let autoSwitchChecks = 20
    func pickAutoDeck(best: String?) -> String? {
        guard let best else { return autoDeck }
        if autoDeck == nil || best == autoDeck { autoDeck = best; autoCandidate = nil; autoCount = 0; return autoDeck }
        if best == autoCandidate { autoCount += 1 } else { autoCandidate = best; autoCount = 1 }
        if autoCount >= Self.autoSwitchChecks { autoDeck = best; autoCandidate = nil; autoCount = 0 }
        return autoDeck
    }
    @Published var shop: [TFTShop.Card] = []  // TFT 상점 카드 표시 (덱 챔피언·시너지)
    // boards: 초반·중반·후반 배치 (current = 지금 레벨에 가장 가까운 것)
    @Published var tftDeck: (name: String, stage: String, units: [TFTBoard.Unit], traits: [TFTBoard.Trait], deck: [String: Any], boards: [(label: String, units: [TFTBoard.Unit], current: Bool, variants: [TFTBoard.Variant])])?  // TFT 덱 정보 창 배치도
}

// 설정 화면(SettingsView)과 오버레이가 함께 쓰는 값. UserDefaults 에 저장돼 다시 켜도 유지
enum Pref {
    static let defaults: [String: Any] = [
        "overlayOn": true, "showPanel": true, "showAugments": true,
        "opacity": 0.7, "scale": 1.0,
    ]
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    var window: NSWindow!
    var mainWindow: NSWindow?
    var panels: [String: NSPanel] = [:]  // 정보 창마다 클릭·끌기를 받는 작은 창 (전체 화면 층은 클릭 통과)
    var dragOffset: CGPoint?
    var status: NSStatusItem!
    var shown: Bool { UserDefaults.standard.bool(forKey: "overlayOn") }
    var scanAugments: Bool { shown && UserDefaults.standard.bool(forKey: "showAugments") }
    var buildCache: [String: (lines: [String], spells: [Int], data: [String: Any]?)] = [:]
    var spellsSetFor: String?  // 이 챔프 선택에서 스펠을 넣어 준 챔피언. 그 뒤 사용자가 바꾸면 덮어쓰지 않음
    var itemSetFor: String?    // 아이템 세트를 넣어 준 챔피언
    var decks: [String]?
    var rawDecks: [[String: Any]]?
    var idle = false  // 이번 갱신에서 게임 화면이 아니었음 → 다음 갱신까지 길게 쉼
    var decksAt = Date.distantPast  // OP.GG 통계는 계속 갱신되니 한 시간마다 다시 받음
    var champIds: [String: Int] = [:]
    var lolAugCache: [String: AugmentOCR.Keyed] = [:]
    var lastShop: [(key: String, x: CGFloat)] = []
    var pendingBuy: [(key: String, x: CGFloat)] = []  // 한 번 비어 보인 칸: 다음 읽기에서도 비어 있어야 구매로 셈 (글자 인식 한 번 놓침과 구별)
    var lastLevel = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.register(defaults: Pref.defaults)
        let frame = NSScreen.main?.frame ?? .zero
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true  // 클릭은 게임으로 그대로 통과
        window.level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)  // 롤 게임 창이 .screenSaver(1000) 층이라 같은 층이면 가려짐
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: OverlayView(model: model))

        for kind in PanelsView.kinds {
            // 눌러도 게임 창이 뒤로 가지 않도록 앞으로 나오지 않는(nonactivating) 창
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            p.level = window.level
            p.collectionBehavior = window.collectionBehavior
            let host = NSHostingController(rootView: PanelsView(model: model, kind: kind))
            host.sizingOptions = .preferredContentSize  // 창 크기가 내용을 따라감
            p.contentViewController = host
            p.identifier = NSUserInterfaceItemIdentifier(kind)
            p.delegate = self
            p.ignoresMouseEvents = true  // 평소엔 클릭이 게임으로 통과, Shift+Tab 조작 모드에서만 받음
            panels[kind] = p
        }
        layoutPanels()
        applyShown()
        UserDefaults.standard.set(false, forKey: "overlayInteract")
        // 게임 중 Shift+Tab 으로 조작 모드 전환 (OP.GG 와 같은 키). 다른 앱 키 입력을 보려면 손쉬운 사용 권한 필요
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        let isToggle = { (e: NSEvent) in e.keyCode == 48 && e.modifierFlags.contains(.shift) && !e.isARepeat }
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if isToggle(e) { Task { @MainActor in self?.toggleInteract() } }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard isToggle(e) else { return e }
            self?.toggleInteract()
            return nil
        }

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "◈"
        let menu = NSMenu()
        menu.addItem(withTitle: "Riftsight 열기", action: #selector(showMain), keyEquivalent: "")
        menu.addItem(withTitle: "오버레이 보이기/숨기기", action: #selector(toggle), keyEquivalent: "")
        menu.addItem(withTitle: "오버레이 조작 모드 (Shift+Tab)", action: #selector(toggleInteract), keyEquivalent: "")
        menu.addItem(withTitle: "TFT 등급표 열기", action: #selector(openTiers), keyEquivalent: "")
        menu.addItem(withTitle: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.prefix(4).forEach { $0.target = self }
        showMain()
        status.menu = menu

        Task {
            await DDragon.shared.load()  // 오버레이 카드 아이콘용
            await Updater.check()
            await syncTiers()  // 시즌·패치로 증강체가 바뀌었으면 등급표를 맞춰 둠
            await loop()
        }
    }

    // 본창(티어·메타 덱). 닫아도 앱은 메뉴바에 남아 오버레이를 계속 띄운다
    @objc func showMain() {
        if mainWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Riftsight"
            w.titleVisibility = .hidden  // OP.GG 앱처럼 제목 글자 없이
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MainView())
            w.center()
            w.delegate = self
            mainWindow = w
        }
        // 창이 열린 동안은 보통 앱처럼(Dock 아이콘·앞으로 나오기), 닫으면 다시 메뉴바 전용
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func toggleInteract() {
        let on = !UserDefaults.standard.bool(forKey: "overlayInteract")
        UserDefaults.standard.set(on, forKey: "overlayInteract")
        for p in panels.values { p.ignoresMouseEvents = !on }
        if !on { UserDefaults.standard.set(false, forKey: "overlaySettingsOpen") }
    }

    // OP.GG 처럼 화면 왼쪽 위 24px 여백부터 세로로 쌓는 순서
    static let stack = ["build", "gold", "info", "tft", "lines", "settings", "skill"]

    // 정보 창 왼쪽 위 위치 (저장값, 없으면 위 순서대로 앞 창들 아래에 12px 간격)
    func topLeft(_ kind: String) -> CGPoint {
        let d = UserDefaults.standard
        if d.object(forKey: "panel.\(kind).x") != nil { return CGPoint(x: d.double(forKey: "panel.\(kind).x"), y: d.double(forKey: "panel.\(kind).y")) }
        let f = NSScreen.screens.first?.frame ?? .zero
        // 스킬 안내는 OP.GG 처럼 화면 아래 가운데, 스킬 바 위
        if kind == "skill" { return CGPoint(x: f.midX - 90, y: f.minY + f.height * 0.28) }
        var y = f.maxY - 24
        for k in Self.stack.prefix(while: { $0 != kind }) where d.object(forKey: "panel.\(k).x") == nil {
            if let h = panels[k]?.frame.height, h > 4 { y -= h + 12 }  // 내용 없는 창(높이 0)은 건너뜀
        }
        return CGPoint(x: f.minX + 24, y: y)
    }

    func layoutPanels() {
        // 위 창(쌓는 순서상 앞)이 길어져 옮겨 둔 아래 창과 겹치면 아래 창을 그 밑으로 밀어냄 (저장된 위치는 안 바꿈)
        var placed: [NSRect] = []
        for k in Self.stack {
            guard let p = panels[k] else { continue }
            var tl = topLeft(k)
            if p.frame.height > 4 {
                for r in placed where NSRect(x: tl.x, y: tl.y - p.frame.height, width: p.frame.width, height: p.frame.height).intersects(r) { tl.y = min(tl.y, r.minY - 12) }
                placed.append(NSRect(x: tl.x, y: tl.y - p.frame.height, width: p.frame.width, height: p.frame.height))
            }
            p.setFrameTopLeftPoint(tl)
        }
    }

    func dragPanel(_ kind: String) {
        guard let p = panels[kind] else { return }
        let m = NSEvent.mouseLocation
        if dragOffset == nil { dragOffset = CGPoint(x: m.x - p.frame.minX, y: m.y - p.frame.maxY) }
        guard let o = dragOffset else { return }
        p.setFrameTopLeftPoint(CGPoint(x: m.x - o.x, y: m.y - o.y))
    }

    func endPanelDrag(_ kind: String) {
        dragOffset = nil
        guard let p = panels[kind] else { return }
        UserDefaults.standard.set(p.frame.minX, forKey: "panel.\(kind).x")
        UserDefaults.standard.set(p.frame.maxY, forKey: "panel.\(kind).y")
    }

    @objc func resetPanelPosition() {
        for (kind, p) in panels {
            UserDefaults.standard.removeObject(forKey: "panel.\(kind).x")
            UserDefaults.standard.removeObject(forKey: "panel.\(kind).y")
        }
        layoutPanels()
    }

    // 내용이 늘거나 줄면 아래 모서리 기준으로 바뀌므로 왼쪽 위를 다시 맞춘다
    func windowDidResize(_ n: Notification) {
        // 한 창 높이가 바뀌면 그 아래 쌓인 창들도 따라 움직임
        if let p = n.object as? NSPanel, let kind = p.identifier?.rawValue, panels[kind] === p, dragOffset == nil { layoutPanels() }
    }

    func windowWillClose(_ n: Notification) {
        if (n.object as? NSWindow) === mainWindow { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMain()
        return true
    }

    @objc func toggle() {
        UserDefaults.standard.set(!shown, forKey: "overlayOn")
        applyShown()
    }

    // 설정 화면에서 바꿔도 반영되도록 tick 마다 맞춘다
    func applyShown() {
        // 켤 때 화면 크기에 묶이지 않도록 지금 주 모니터(메뉴 막대 있는 쪽)에 맞춤
        if let f = NSScreen.screens.first?.frame, window.frame != f { window.setFrame(f, display: false) }
        if shown != window.isVisible { shown ? window.orderFrontRegardless() : window.orderOut(nil) }
        for p in panels.values where shown != p.isVisible { shown ? p.orderFrontRegardless() : p.orderOut(nil) }
    }

    @objc func openTiers() {
        Task {
            await syncTiers()
            NSWorkspace.shared.open(AugmentOCR.tftFile)
        }
    }

    // 등급표를 OP.GG 의 현재 증강체 목록에 맞춘다: 넣어 둔 등급은 유지, 새 증강체는 ?, 사라진 건 빼고 이전 파일은 .bak 로 남김
    func syncTiers() async {
        let augs = await OPGG.tftAugments()
        guard !augs.isEmpty else { return }  // OP.GG 응답이 없으면 등급표를 건드리지 않음
        let f = AugmentOCR.tftFile
        let old = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        let new = AugmentOCR.mergeTiers(old, augs)
        guard new != old else { return }
        try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !old.isEmpty { try? old.write(to: f.deletingPathExtension().appendingPathExtension("bak.txt"), atomically: true, encoding: .utf8) }
        try? new.write(to: f, atomically: true, encoding: .utf8)
    }

    func loop() async {
        while true {
            idle = false
            await tick()
            // 게임 화면이 아닐 때(로비·다른 앱 사용 중·게임 없음)는 덜 자주 확인해 CPU 절약
            try? await Task.sleep(for: .milliseconds(idle ? 5000 : 1500))
        }
    }

    func tick() async {
        applyShown()
        let g = await League.liveGame()
        // 단독 TFT 앱(Teamfight Tactics.app)은 2999 게임 정보를 열지 않아, 앱이 켜져 있으면 TFT 로 본다 (레벨은 모름)
        let tftApp = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.riotgames.league.teamfighttactics" }
        let isTFT = g?.mode == "TFT" || (g == nil && tftApp)
        if !isTFT { model.shop = [] }
        // TFT 가 앞에 없으면(다른 앱 사용 중) 화면을 읽지 않고 지난 표시를 그대로 둠
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if isTFT && g == nil && front != "com.riotgames.league.teamfighttactics" && front != Bundle.main.bundleIdentifier { idle = true; return }
        if isTFT {
            do {
                if Date().timeIntervalSince(decksAt) > 3600 { decks = nil; rawDecks = nil; model.deckList = []; decksAt = Date() }
                model.card = nil
                model.info = []
                model.gold = nil
                if rawDecks == nil {
                    rawDecks = await OPGG.rawMetaDecks()
                    if rawDecks?.isEmpty != false { decksAt = Date() - 3540 }  // 못 받았으면 한 시간 대신 1분 뒤 다시
                    await DDragon.shared.loadTFT()
                }
                if decks == nil { decks = OPGG.metaDecks(rawDecks ?? []) }
                // 화면 한 번 읽어 증강체와 왼쪽 시너지 목록을 함께 찾는다
                let lines = scanAugments ? await AugmentOCR.read(excluding: CGWindowID(window.windowNumber)) : []
                let dd = DDragon.shared, names = dd.tftNames
                // 왼쪽 시너지 목록에서 내 시너지와 개수 ("5 Ionic Spark", 이름 아래 "1 / 2")
                // 내 시너지는 "N레벨" 글자 줄보다 위 글자에서만 (그 아래는 상점 카드 — 카드에 적힌 시너지 이름을 세지 않게)
                let levelBox = lines.first { $0.0.replacingOccurrences(of: " ", with: "").hasSuffix("레벨") }?.1
                let mine = TFTShop.myTraits(levelBox.map { b in lines.filter { $0.1.minY > b.maxY } } ?? lines, key: dd.traitKey)
                let seen = Set(mine.keys)
                // 새 판: 화면 레벨이 줄면(다음 판 1~2레벨) 산 챔피언 기록을 비움
                let lvNow = lines.lazy.filter { $0.0.hasSuffix("레벨") }.compactMap { l in Int(l.0.replacingOccurrences(of: " ", with: "").dropLast(2)) }.first { (1...10).contains($0) }
                if let lvNow { if lvNow < lastLevel { model.owned = [:]; model.autoDeck = nil }; if lvNow != lastLevel { model.deckBoardPick = nil }; lastLevel = lvNow }  // 레벨이 오르면 탭도 지금 레벨로
                let shopNow = TFTShop.shop(lines, aspect: NSScreen.main.map { $0.frame.width / $0.frame.height } ?? 1.6, champ: dd.tftChampKey)
                trackPurchases(shopNow)
                if lvNow == nil && shopNow.isEmpty { idle = true }  // 레벨 글자·상점이 안 보이면 로비 등 게임 밖
                let advice = OPGG.closestDecks(seen: seen, decks: rawDecks ?? [], name: { names[$0] })
                model.lines = advice.lines.isEmpty ? (decks ?? []) : advice.lines
                let mineList: [(key: String, count: Int)] = mine.map { (key: $0.key, count: $0.value) }
                if mineList.isEmpty { model.synergy = nil } else { model.synergy = (mine: mineList, near: advice.near) }
                if model.deckList.isEmpty { model.deckList = rawDecks ?? [] }
                // 배치도: 가까운 덱(시너지를 못 읽었으면 1위 메타 덱)을 지금 레벨 단계로
                let autoId = model.pickAutoDeck(best: advice.best?["id"] as? String)
                if let deck = rawDecks?.first(where: { $0["id"] as? String == model.pinnedDeck && model.pinnedDeck != nil })
                    ?? (UserDefaults.standard.bool(forKey: "tftSortOwned") ? model.decksByOwned(rawDecks ?? []).first : nil)
                    ?? rawDecks?.first(where: { $0["id"] as? String == autoId && autoId != nil })
                    ?? rawDecks?.first {
                    let bu = await OPGG.buildUp(deckId: deck["id"] as? String ?? "")
                    // 단독 TFT 앱은 레벨을 안 알려 주므로 화면 왼쪽 아래 "7레벨" 글자에서 읽는다
                    let level = (g?.all["activePlayer"] as? [String: Any])?["level"] as? Int ?? lvNow
                    let stage = TFTBoard.stage(forLevel: level, buildUp: bu)
                    // 본창처럼 레벨마다 배치 탭 (current = 지금 레벨 단계). 빌드업이 없으면 최종 덱 하나
                    let boards: [(label: String, units: [TFTBoard.Unit], current: Bool, variants: [TFTBoard.Variant])] = bu.isEmpty
                        ? [("최종", TFTBoard.units(deck, stage: "final"), true, [])]
                        : bu.keys.sorted().map { l in ("Lv.\(l)", TFTBoard.units(deck, stage: "\(l)", buildUp: bu), "\(l)" == stage, bu[l]?.variants ?? []) }
                    // 이 갱신 도중에 다른 덱을 눌렀으면 예전 덱으로 덮지 않음
                    if let p = model.pinnedDeck, p != deck["id"] as? String { return }
                    model.tftDeck = ((deck["name"] as? [String: Any])?["ko_KR"] as? String ?? "?", stage, TFTBoard.units(deck, stage: stage, buildUp: bu), TFTBoard.traits(deck, stage: stage, buildUp: bu), deck, boards)
                    // 챔피언별 아이템 추천은 따로 뒤에서 받음: 챔피언마다 OP.GG 에 0.5초씩 물어 기다리면
                    // 처음 보는 덱마다 덱 창·상점 '덱' 표시가 4~5초 늦었음 (받은 건 캐시되어 다시 묻지 않음)
                    let keys = (deck["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }
                    Task { for k in keys { await DDragon.shared.loadBuilds(k) } }
                    // 상점: 최종 덱 챔피언만 '덱' 테두리, 레벨 8까지는 시너지 배지 (OP.GG 처럼 9부터 숨김).
                    // 레벨별 배치(buildUp)의 초반 대체 챔피언까지 넣으면 덱과 상관없어 보이는 챔피언도 '덱'으로 뜸
                    let deckKeys = Set((deck["units"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String })
                    model.shop = shopNow.map { s in
                        TFTShop.Card(key: s.key, box: s.box, gap: s.gap, inDeck: deckKeys.contains(s.key),
                                     mark: (level ?? 0) >= 9 ? nil : TFTShop.mark(s.key, mine: mine, champTraits: dd.tftChampTraits, levels: dd.tftTraitLevels))
                    }
                }
                model.augments = AugmentOCR.tftChoices(AugmentOCR.hits(AugmentOCR.tft(), lines))
                if !model.augments.isEmpty { idle = false }  // 증강 선택 화면은 상점이 가려도 자주 확인
                if scanAugments && AugmentOCR.denied { model.lines.append(Self.deniedLine) }
            }
        } else if let g {
            do {
                model.tftDeck = nil
                let b = await build(g.key, g.name, g.position)
                model.lines = b.lines
            model.synergy = nil
                let sp = League.skillPoints(g.all)
                model.card = b.data.map { .init(key: g.key, name: g.name, position: g.position, data: $0, level: sp.level, spent: sp.spent) }
                let dd = DDragon.shared
                (model.gold, model.info) = League.info(g.all, item: { dd.itemInfo[$0] }, champ: { dd.champInfo[$0] })
                // 소환사의 협곡(CLASSIC)엔 증강체가 없으니 화면 읽기는 그 밖의 모드(무작위 총력전 등)에서만
                model.augments = scanAugments && g.mode != "CLASSIC"
                    ? await AugmentOCR.scan(await lolAugments(g.key, mode: g.mode), excluding: CGWindowID(window.windowNumber)) : []
                if scanAugments && g.mode != "CLASSIC" && AugmentOCR.denied { model.info.append(Self.deniedLine) }
            }
        } else if let l = await League.loading() {
            let dd = DDragon.shared
            func keys(_ ids: [Int]) -> [String] { ids.compactMap { dd.champIdByKey[$0] } }
            model.card = nil
            model.augments = []
            model.synergy = nil
            model.lines = ["로딩 중", League.damageLine(mine: keys(l.mine), theirs: keys(l.theirs), { dd.champInfo[$0] })]
        } else if let c = await League.champSelect() {
            model.augments = []
            let b = await build(c.key, c.name, c.position)
            model.lines = b.lines
            model.synergy = nil
            model.card = b.data.map { .init(key: c.key, name: c.name, position: c.position, data: $0) }
            model.info = []
            model.gold = nil
            if spellsSetFor != c.key, b.spells.count == 2, await League.setSpells(League.arrange(b.spells, current: c.spells)) {
                spellsSetFor = c.key
            }
            // 그 챔피언·그 맵(협곡 11, 라인 없는 모드는 칼바람 12) 상점 추천에 OP.GG 빌드
            if itemSetFor != c.key, let d = b.data,
               await League.setItemSet(champId: c.champId, map: c.position.isEmpty ? 12 : 11,
                                       title: "Riftsight · \(c.name)" + (c.position.isEmpty ? " (무작위 총력전)" : ""), blocks: OPGG.itemBlocks(d)) {
                itemSetFor = c.key
            }
        } else {
            model.pinnedDeck = nil
            model.autoDeck = nil  // 다음 판은 새로 고름
            spellsSetFor = nil  // 다음 판 챔프 선택에서 다시 넣도록
            itemSetFor = nil
            model.tftDeck = nil
            model.owned = [:]
            model.card = nil
            model.info = []
            model.gold = nil
            model.lines = []
            model.synergy = nil
            model.augments = []
            idle = true  // 게임·챔프 선택 없음
        }
    }

    func trackPurchases(_ shop: [(key: String, box: CGRect, gap: CGFloat)]) {
        let now = shop.map { (key: $0.key, x: $0.box.minX) }
        guard let gap = shop.first?.gap else { pendingBuy = []; return }  // 상점이 안 보이면 지난 상점을 그대로 기억
        // 지난번 비어 보인 칸이 여전히 비어 있으면 산 것
        let confirmed = pendingBuy.filter { b in !now.contains { abs($0.x - b.x) < gap * 0.3 } }
        for b in confirmed { model.owned[b.key, default: 0] += 1 }
        let base = lastShop.filter { e in !confirmed.contains { $0.key == e.key && $0.x == e.x } }
        pendingBuy = TFTShop.bought(prev: base, now: now, gap: gap)
        // 비어 보인 칸은 다음 비교 때도 있던 것으로 두어, 한 번 놓친 글자가 다시 보여도 구매로 세지 않게
        lastShop = now + pendingBuy
    }

    static let deniedLine = "증강체  화면 기록 권한이 없어 읽지 못해요 — 허용 후 메뉴바 ◈ 종료·다시 실행"

    // 아수라장(KIWI)은 OP.GG 웹 아수라장 등급, 못 읽거나 다른 모드면 공식 무작위 총력전 성적
    func lolAugments(_ key: String, mode: String) async -> AugmentOCR.Keyed {
        if let hit = lolAugCache[key + mode] { return hit }
        var raw = mode == "KIWI" ? await OPGG.mayhemAugments(key: key) : [:]
        if raw.isEmpty {
            if champIds.isEmpty { champIds = await OPGG.championIds() }
            guard let id = champIds[key] else { return [:] }
            raw = await OPGG.lolAugments(championId: id)
        }
        let table = AugmentOCR.keyed(raw)
        if !table.isEmpty { lolAugCache[key + mode] = table }
        return table
    }

    func build(_ key: String, _ name: String, _ pos: String) async -> (lines: [String], spells: [Int], data: [String: Any]?) {
        guard !key.isEmpty else { return ([], [], nil) }
        let k = key + pos
        if let hit = buildCache[k] { return hit }
        let b = await OPGG.build(key: key, name: name, position: pos)
        if b.data != nil { buildCache[k] = b }  // 실패는 저장 안 함 → 다음 갱신에 다시 받음
        return b
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // 독 아이콘 없이 메뉴바에만
    app.run()
}
