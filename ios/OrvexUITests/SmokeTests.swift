import XCTest

/// يفتح التطبيق على خادم محلي فيه بيانات تجريبية، ويمر على كل الشاشات ويصوّرها
final class SmokeTests: XCTestCase {
    let api = "http://127.0.0.1:8787"
    override func setUp() { continueAfterFailure = true }

    func app(route: String? = nil, noUpdate: Bool = true, dark: Bool = false) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchEnvironment["ORVEX_API"] = api
        if let r = route { a.launchEnvironment["ORVEX_ROUTE"] = r }
        if noUpdate { a.launchEnvironment["ORVEX_NO_UPDATE"] = "1" }
        if dark { a.launchArguments += ["-orvex.appearance", "dark"] }
        return a
    }
    func shot(_ a: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: a.screenshot()); s.name = name; s.lifetime = .keepAlways; add(s)
    }
    func log(_ m: String) { print("OrvexReport: " + m) }
    func check(_ ok: Bool, _ name: String) { log((ok ? "ok " : "FAIL ") + name) }

    func signIn(_ a: XCUIApplication, _ user: String, _ pass: String) {
        let u = a.textFields["username"]
        guard u.waitForExistence(timeout: 20) else { log("FAIL no login screen"); return }
        u.tap()
        if let v = u.value as? String, !v.isEmpty, v != "اسم المستخدم" { u.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        u.typeText(user)
        let p = a.secureTextFields["password"]; p.tap(); p.typeText(pass)
        a.buttons["loginBtn"].tap(); log("login " + user)
    }
    @discardableResult
    func ready(_ a: XCUIApplication, user: String = "joe", pass: String = "StrongPass1") -> Bool {
        let field = a.textFields["username"], tabs = a.tabBars.firstMatch
        for _ in 0..<60 {
            if tabs.exists { return true }
            if field.exists { signIn(a, user, pass); _ = tabs.waitForExistence(timeout: 15) }
            if a.buttons["laterBtn"].exists { a.buttons["laterBtn"].tap() }
            dismissAlert(a)
            usleep(500_000)
        }
        return tabs.exists
    }
    func dismissAlert(_ a: XCUIApplication) {
        let al = a.alerts.firstMatch
        if al.exists { if al.buttons["حسنًا"].exists { al.buttons["حسنًا"].tap() } else { al.buttons.firstMatch.tap() } }
    }
    func bad(_ a: XCUIApplication) -> Bool {
        a.staticTexts["الصفحة غير موجودة"].exists || a.staticTexts["تعذّر تحميل هذه الصفحة"].exists || a.staticTexts["غير متاح"].exists
    }
    /// يمرّر الصفحة بخطوات صغيرة حتى يظهر العنصر في الجزء الواضح من الشاشة
    func nudge(_ a: XCUIApplication, up: Bool) {
        let p = a.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.68 : 0.35)), q = a.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.35 : 0.68))
        p.press(forDuration: 0.05, thenDragTo: q, withVelocity: .default, thenHoldForDuration: 0.1)
    }
    @discardableResult
    func reveal(_ a: XCUIApplication, _ e: XCUIElement, _ max: Int = 14) -> Bool {
        func seen() -> Bool { guard e.exists else { return false }; let y = e.frame.midY, h = a.frame.height; return y > h * 0.16 && y < h * 0.8 && e.isHittable }
        for _ in 0..<max { if seen() { return true }; nudge(a, up: true) }
        for _ in 0..<(max * 2) { if seen() { return true }; nudge(a, up: false) }
        return seen()
    }
    /// المفتاح في أقصى اليسار لأن الواجهة من اليمين
    func flip(_ e: XCUIElement) { e.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.5)).tap() }
    func save(_ a: XCUIApplication, _ name: String) {
        let b = a.buttons["saveBtn"]
        guard b.waitForExistence(timeout: 6) else { log("FAIL no save bar: " + name); return }
        b.tap(); sleep(3); check(!b.exists, "saved: " + name)
    }
    /// طلب مباشر للخادم (لتجهيز حالة الاختبار)
    @discardableResult
    func call(_ path: String, _ body: [String: Any], token: String? = nil) -> [String: Any] {
        var r = URLRequest(url: URL(string: api + "/admin/api" + path)!); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let t = token { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        var out: [String: Any] = [:]; let s = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, _, _ in out = (d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]; s.signal() }.resume()
        _ = s.wait(timeout: .now() + 15); return out
    }

    func test1_LoginAndUpdate() throws {
        let a = app(noUpdate: false); a.launch()
        if a.textFields["username"].waitForExistence(timeout: 25) { shot(a, "01-login"); signIn(a, "joe", "StrongPass1") }
        sleep(4)
        if a.alerts.firstMatch.exists { shot(a, "02a-alert"); dismissAlert(a) }
        if a.buttons["downloadUpdate"].waitForExistence(timeout: 20) {
            sleep(1); shot(a, "02-update"); log("ok update card")
            if a.buttons["laterBtn"].exists { a.buttons["laterBtn"].tap(); sleep(2); check(!a.buttons["downloadUpdate"].exists, "later closes the card") } else { log("FAIL no later button") }
        } else { log("FAIL no update card") }
        XCTAssertTrue(ready(a))
        sleep(3); dismissAlert(a); shot(a, "03-home")
        a.swipeUp(); sleep(1); shot(a, "04-home-b"); a.swipeUp(); sleep(1); shot(a, "04-home-c")
        // بعد «لاحقًا» لا تظهر البطاقة عند الفتح التالي، ويبقى الحساب مفتوحًا
        sleep(2); XCUIDevice.shared.press(.home); sleep(2); a.terminate()
        let b = app(noUpdate: false); b.launch()
        XCTAssertTrue(b.tabBars.firstMatch.waitForExistence(timeout: 25)); log("ok stays signed in"); sleep(5)
        check(!b.buttons["downloadUpdate"].exists, "update card stays hidden")
        if b.buttons["laterBtn"].exists { b.buttons["laterBtn"].tap(); sleep(2) }
        b.terminate()
        // الفحص اليدوي من الحساب، ثم التنزيل داخل التطبيق
        let c = app(route: "account", noUpdate: false); c.launch()
        XCTAssertTrue(c.tabBars.firstMatch.waitForExistence(timeout: 25)); sleep(4); shot(c, "05-account")
        let chk = c.buttons["checkUpdate"]
        guard chk.waitForExistence(timeout: 5) else { log("FAIL check button"); return }
        chk.tap()
        let dl = c.buttons["downloadUpdate"]
        check(dl.waitForExistence(timeout: 10), "manual update check"); sleep(1)
        dl.tap(); usleep(300_000); shot(c, "06-update-loading")
        let open = c.buttons["openUpdate"]
        check(open.waitForExistence(timeout: 30), "update downloaded inside the app"); sleep(1); shot(c, "07-update-ready")
        if open.exists {
            open.tap(); sleep(3); shot(c, "08-update-share")
            c.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap(); sleep(1)
        }
    }

    func test2_Tabs() throws {
        let a = app(); a.launch()
        XCTAssertTrue(ready(a)); sleep(2)
        let names = ["الرئيسية", "الإدارة", "الإحصاءات", "الحساب"]
        let order = names.map { a.tabBars.buttons[$0].frame.midX }
        check(order == order.sorted(by: >) && order.allSatisfy { $0 > 0 }, "tab order from the right: \(names.joined(separator: " | "))")
        for (i, name) in names.enumerated() {
            let b = a.tabBars.buttons[name]
            if b.waitForExistence(timeout: 5) {
                b.tap(); sleep(2); shot(a, "1\(i)-tab-\(i)")
                a.swipeUp(); sleep(1); shot(a, "1\(i)-tab-\(i)-b")
            } else { log("FAIL tab \(name)") }
        }
        a.tabBars.buttons["الرئيسية"].tap(); sleep(1); a.swipeDown(); a.swipeDown()
        check(!a.staticTexts["آخر التعديلات"].exists, "no recent edits on home")
        let s = a.buttons["searchBtn"].firstMatch
        if s.waitForExistence(timeout: 5) {
            s.tap(); sleep(1)
            let f = a.searchFields.firstMatch
            if f.waitForExistence(timeout: 5) { f.tap(); f.typeText("عرض"); sleep(3); shot(a, "15-search") } else { log("FAIL search field") }
        } else { log("FAIL search button") }
    }

    func test3_Screens() throws {
        let routes = ["gate", "offers", "occasions", "occ:christmas", "preview", "plans", "pricing", "form:vip", "form:gate-extra", "sections", "langs", "form:intro", "list:counters", "form:goals", "form:gym", "form:train", "faq", "pages", "form:page-about", "links", "texts", "look", "mood", "seo", "mode", "form:maintenance", "geo",
                      "live", "speed", "waitlist", "cast", "casts", "bot", "users", "mods", "history", "log", "files", "app-updates", "app-control", "system", "inbox", "notify-send", "display", "security", "about"]
        let deep: Set<String> = ["gate", "offers", "occ:christmas", "mods", "app-updates", "sections"]
        for (i, r) in routes.enumerated() {
            let a = app(route: r); a.launch()
            guard ready(a) else { log("FAIL no tabs for \(r)"); continue }
            sleep(deep.contains(r) || r == "preview" ? 5 : 3); dismissAlert(a)
            log(bad(a) ? "FAIL screen \(r)" : "ok \(r)")
            let n = String(format: "2%02d-%@", i, r.replacingOccurrences(of: ":", with: "-"))
            shot(a, n)
            let more: [String] = r == "preview" ? [] : deep.contains(r) ? ["b", "c", "d", "e", "f"] : ["b"]
            for x in more { a.swipeUp(); sleep(1); shot(a, n + "-" + x) }
            a.terminate()
        }
    }

    func test4_EditAndSave() throws {
        // الاشتراكات: الرجوع إلى اليدوي واختيار حالة ونص جاهز
        var a = app(route: "gate"); a.launch(); XCTAssertTrue(ready(a)); sleep(5)
        if reveal(a, a.buttons["gate-manual"]) { a.buttons["gate-manual"].tap(); sleep(2); shot(a, "30-gate-manual") } else { log("FAIL gate mode") }
        if reveal(a, a.buttons["state-soon"]) { a.buttons["state-soon"].tap(); sleep(3); shot(a, "31-gate-soon") } else { log("FAIL state option") }
        save(a, "manual gate")
        for _ in 0..<4 { a.swipeDown(velocity: .fast) }
        if reveal(a, a.buttons["gate-auto"]) { a.buttons["gate-auto"].tap(); sleep(1); save(a, "auto gate") } else { log("FAIL back to auto") }
        a.terminate()
        // فتح وإغلاق من الرئيسية
        a = app(); a.launch(); XCTAssertTrue(ready(a)); sleep(3)
        for (i, want) in ["فتح الآن", "إغلاق الآن"].enumerated() {
            let q = a.buttons["quickGate"]
            guard q.waitForExistence(timeout: 8) else { log("FAIL quick gate"); break }
            check(q.label.contains(want), "quick button says " + want)
            q.tap(); sleep(1); if i == 0 { shot(a, "32-quick-confirm") }
            let ok = a.buttons.matching(NSPredicate(format: "label == %@", want)).allElementsBoundByIndex.last { $0.isHittable && $0.identifier != "quickGate" }
            if let ok { ok.tap() } else { log("FAIL confirm " + want) }
            sleep(4); shot(a, "33-home-after-\(i)")
        }
        a.terminate()
        // عرض على الباقة الأولى
        a = app(route: "offers"); a.launch(); XCTAssertTrue(ready(a)); sleep(5)
        let tab = a.buttons["offerPlan-0"]; if tab.exists { tab.tap(); sleep(2) } else { log("FAIL offer plan tab") }
        if reveal(a, a.buttons["kind-free"]) { a.buttons["kind-free"].tap(); sleep(1) } else { log("FAIL offer kind") }
        if reveal(a, a.buttons["free-3"]) { a.buttons["free-3"].tap(); sleep(2); shot(a, "34-offer-free") } else { log("FAIL free months") }
        let st = a.buttons["style-ticket"]
        if reveal(a, st) || st.exists { st.tap(); sleep(3); shot(a, "35-offer-style") } else { log("FAIL offer style") }
        save(a, "offer"); shot(a, "36-offer-saved")
        for _ in 0..<4 { a.swipeDown(velocity: .fast) }; sleep(1); shot(a, "37-offer-preview"); a.terminate()
        // مناسبة: تشغيل ثم إيقاف
        a = app(route: "occasions"); a.launch(); XCTAssertTrue(ready(a)); sleep(4)
        let play = a.buttons["occStart-newyear"]
        if reveal(a, play) {
            play.tap(); sleep(2); shot(a, "38-occ-start")
            a.buttons["btn-تشغيل الآن"].tap(); sleep(4); for _ in 0..<4 { a.swipeDown(velocity: .fast) }; shot(a, "39-occ-running")
            let stop = a.buttons["action-إيقافها الآن"]
            check(stop.exists, "occasion running")
            if stop.exists { stop.tap(); sleep(1); a.buttons["إيقاف"].firstMatch.tap(); sleep(3); check(!stop.exists, "occasion stopped") }
        } else { log("FAIL occasion row") }
        a.terminate()
        // إخفاء جزء من الصفحة ثم إظهاره
        a = app(route: "sections"); a.launch(); XCTAssertTrue(ready(a)); sleep(3)
        let part = a.switches["part-top.jump"]
        if reveal(a, part) { flip(part); sleep(1); check((part.value as? String) == "0", "section switch"); save(a, "hide section"); flip(part); save(a, "show section") } else { log("FAIL section switch") }
        a.terminate()
        // باقة
        a = app(route: "plans"); a.launch(); XCTAssertTrue(ready(a)); sleep(2)
        let first = a.buttons.matching(NSPredicate(format: "label CONTAINS %@", "اشتراك")).firstMatch
        if first.waitForExistence(timeout: 5) { first.tap(); sleep(2); shot(a, "3a-plan"); a.swipeUp(); a.swipeUp(); sleep(1); shot(a, "3b-plan-b") } else { log("FAIL plan row") }
    }

    func test5_Dark() throws {
        let a = app(dark: true); a.launch()
        XCTAssertTrue(ready(a)); sleep(3); shot(a, "40-dark-home")
        a.tabBars.buttons["الإدارة"].tap(); sleep(2); shot(a, "41-dark-admin")
        a.tabBars.buttons["الحساب"].tap(); sleep(2); shot(a, "42-dark-account"); a.terminate()
        for (i, r) in ["gate", "offers", "occasions", "mods", "update"].enumerated() {
            let b = app(route: r, dark: true); b.launch(); XCTAssertTrue(ready(b)); sleep(5); shot(b, "4\(i + 3)-dark-\(r)"); b.terminate()
        }
    }

    func test6_TeamAndVisibility() throws {
        var a = app(route: "users"); a.launch()
        XCTAssertTrue(ready(a)); sleep(2)
        let add = a.buttons["addUser"]
        if reveal(a, add) {
            add.tap(); sleep(2)
            let p = a.buttons["preset-editor"]
            if p.waitForExistence(timeout: 3) { p.tap() }
            sleep(1); shot(a, "50-user-new"); a.swipeUp(); sleep(1); shot(a, "51-user-new-b")
        } else { log("FAIL add user") }
        a.terminate()
        // إخفاء زر الفتح السريع عن المشرفين
        a = app(route: "mods"); a.launch(); XCTAssertTrue(ready(a)); sleep(4)
        let sw = a.switches["hide-home.quick"]
        if reveal(a, sw) { flip(sw); sleep(1); check((sw.value as? String) == "0", "visibility switch"); save(a, "visibility") } else { log("FAIL visibility switch") }
        let give = a.buttons["give-ali-plans"]
        if reveal(a, give, 20) { give.tap(); sleep(3); shot(a, "52-mods-give") } else { log("FAIL give chip") }
    }

    /// المشرف: يرى ما سُمح له به فقط، ولا يُسجَّل خروجه، ويعرف السبب إذا أُخرج
    func test7_Moderator() throws {
        var a = app(route: "account"); a.launch(); XCTAssertTrue(ready(a)); sleep(2)
        let out = a.buttons["action-تسجيل الخروج"]
        if reveal(a, out) { out.tap(); sleep(1); a.buttons.matching(NSPredicate(format: "label == %@", "تسجيل الخروج")).allElementsBoundByIndex.last { $0.isHittable && $0.identifier.isEmpty }?.tap() } else { log("FAIL sign out row") }
        check(a.textFields["username"].waitForExistence(timeout: 12), "signed out"); a.terminate()

        a = app(noUpdate: false); a.launch(); signIn(a, "sara", "SaraPass123"); sleep(5)
        if a.alerts.firstMatch.exists { dismissAlert(a); sleep(1) }
        if a.buttons["downloadUpdate"].waitForExistence(timeout: 12) { sleep(1); shot(a, "60-mod-update"); log("ok moderator sees update card"); a.buttons["laterBtn"].tap(); sleep(2) } else { log("FAIL moderator update card") }
        check(a.tabBars.firstMatch.waitForExistence(timeout: 15), "moderator signed in"); sleep(3); dismissAlert(a)
        shot(a, "61-mod-home"); a.swipeUp(); sleep(1); shot(a, "62-mod-home-b")
        check(!a.tabBars.buttons["الإدارة"].exists, "admin tab hidden when empty")
        check(!a.buttons["quickGate"].exists, "quick button hidden by owner")
        check(a.buttons["heroGate"].exists || a.buttons["tile-gate"].exists, "gate still reachable")
        a.tabBars.buttons["الحساب"].tap(); sleep(2); shot(a, "63-mod-account"); a.terminate()
        // الدخول من نفس الهاتف مرة ثانية لا يصطدم بحد الأجهزة، والحساب يبقى مفتوحًا
        a = app(); a.launch(); check(a.tabBars.firstMatch.waitForExistence(timeout: 20), "moderator stays signed in"); sleep(3)
        a.tabBars.buttons["الحساب"].tap(); sleep(1)
        let o2 = a.buttons["action-تسجيل الخروج"]
        if reveal(a, o2) { o2.tap(); sleep(1); a.buttons.matching(NSPredicate(format: "label == %@", "تسجيل الخروج")).allElementsBoundByIndex.last { $0.isHittable && $0.identifier.isEmpty }?.tap() }
        signIn(a, "sara", "SaraPass123"); check(a.tabBars.firstMatch.waitForExistence(timeout: 20), "same phone signs in again (limit 1 device)")
        // المسؤول يُخرجه من كل الأجهزة: يظهر السبب
        let t = call("/login", ["username": "joe", "password": "StrongPass1", "client": "app", "deviceId": "test-runner", "device": "Runner"])["token"] as? String
        var id = ""
        var r = URLRequest(url: URL(string: api + "/admin/api/users")!); r.setValue("Bearer " + (t ?? ""), forHTTPHeaderField: "Authorization")
        let s = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, _, _ in
            let j = d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            id = ((j?["items"] as? [[String: Any]])?.first { $0["username"] as? String == "sara" }?["id"] as? String) ?? ""; s.signal()
        }.resume(); _ = s.wait(timeout: .now() + 10)
        call("/users/\(id)/revoke", [:], token: t)
        a.tabBars.buttons["الرئيسية"].tap(); a.swipeDown(velocity: .slow)
        check(a.textFields["username"].waitForExistence(timeout: 40), "revoked session returns to login"); sleep(1); shot(a, "64-mod-revoked")
    }

    /// انقطاع الخادم لا يُخرج المستخدم: تظهر آخر بيانات محفوظة ثم يتحدّث التطبيق وحده
    func test8_Offline() throws {
        var a = app(); a.launch(); XCTAssertTrue(ready(a)); sleep(4); a.terminate()
        let d = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: api + "/__down?s=45")!) { _, _, _ in d.signal() }.resume(); _ = d.wait(timeout: .now() + 10)
        a = app(); a.launch()
        check(a.tabBars.firstMatch.waitForExistence(timeout: 15), "opens without the server")
        check(!a.textFields["username"].exists, "not signed out by an outage")
        let note = a.descendants(matching: .any)["staleNote"].firstMatch
        check(note.waitForExistence(timeout: 20), "outage note"); shot(a, "70-offline")
        sleep(35)
        for _ in 0..<8 { if !note.exists { break }; sleep(6) }
        check(!note.exists && a.tabBars.firstMatch.exists, "recovers by itself"); shot(a, "71-online")
    }
}
