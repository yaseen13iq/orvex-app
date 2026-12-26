import SwiftUI
import Network

// MARK: - الجلسة
@MainActor
final class Session: ObservableObject {
    static let shared = Session()
    enum Phase: Equatable { case loading, login, ready, killed(String), offline(String) }

    @Published var phase: Phase = .loading
    @Published var me: JSON = .null
    @Published var app: JSON = .null
    @Published var unread = 0
    @Published var status: JSON = .null
    @Published var page = "home"
    @Published var pendingUpdate: JSON? = nil
    @Published var alert: JSON? = nil
    /// سبب الخروج من الحساب، يظهر في شاشة الدخول
    @Published var signedOut: String? = nil
    private var pingTask: Task<Void, Never>?
    private let net = NWPathMonitor()
    private var lastAlertId: Int = UserDefaults.standard.integer(forKey: "orvex.lastAlert")

    private var routed = false
    static let skippedKey = "orvex.skippedUpdateBuild"
    /// التحديث المتاح (إن وُجد) بصرف النظر عن «لاحقًا»
    var availableUpdate: JSON? { let u = app["update"]; if u.isObject, (u["build"].int ?? 0) > Bundle.main.build { return u }; return Optional<JSON>.none }
    /// آخر بناء اختار المستخدم تأجيله («لاحقًا»)
    static var skippedBuild: Int {
        max(UserDefaults.standard.integer(forKey: skippedKey), Int(Vault.get("skippedUpdateBuild") ?? "") ?? 0)
    }
    func skipUpdate(_ u: JSON) {
        // رقم البناء من التحديث المنشور نفسه (مصدره الخادم) أو من البطاقة
        let b = max(app["update"]["build"].int ?? 0, u["build"].int ?? 0)
        UserDefaults.standard.set(b, forKey: Session.skippedKey)
        Vault.set("skippedUpdateBuild", String(b))
        pendingUpdate = .none
    }
    /// فحص يدوي للتحديثات من الإعدادات
    func checkForUpdate() async -> JSON? {
        if let r = try? await API.shared.get("/app/boot") { app = r["app"] }
        return availableUpdate
    }

    var isOwner: Bool { me["role"].string == "owner" }
    var name: String { me["name"].string ?? me["username"].string ?? "" }
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }

    /// هل يملك المستخدم هذه الصلاحية؟ (المسؤول الرئيسي يملك كل شيء)
    func can(_ k: String) -> Bool {
        if isOwner { return true }
        // المسؤول الرئيسي يستطيع إخفاء أي قسم عن كل المشرفين دفعة واحدة
        if me["off"][k].isTrue { return false }
        let p = me["perms"]
        if p[k].isTrue { return true }
        if k.hasPrefix("mode.") && p["mode"].isTrue { return true }
        if k == "live" && p["stats"].isTrue { return true }
        return false
    }
    func canAny(_ ks: [String]) -> Bool { ks.contains { can($0) } }
    /// عناصر الواجهة التي أخفاها المسؤول الرئيسي عن المشرفين
    func shows(_ k: String) -> Bool { isOwner || !me["hide"][k].isTrue }
    static let adminPerms = ["waitlist.view", "waitlist.cast", "notify", "monitor", "app.notify", "files.view", "app.updates", "app.control", "system", "history.view", "log.view"]
    var showsAdmin: Bool { isOwner || canAny(Session.adminPerms) }
    var showsStats: Bool { canAny(["stats", "live", "speed"]) }

    init() {
        NotificationCenter.default.addObserver(forName: .orvexUnauthorized, object: nil, queue: .main) { [weak self] n in
            let why = n.object as? String
            Task { @MainActor in guard let s = self, s.phase != .login else { return }; s.signOutLocal(); s.signedOut = why }
        }
        NotificationCenter.default.addObserver(forName: .orvexKilled, object: nil, queue: .main) { [weak self] n in
            Task { @MainActor in self?.phase = .killed((n.object as? String) ?? "التطبيق متوقف مؤقتًا.") }
        }
        // عند عودة الإنترنت يكمل التطبيق وحده
        net.pathUpdateHandler = { [weak self] p in
            guard p.status == .satisfied else { return }
            Task { @MainActor in if let s = self, case .offline = s.phase { s.phase = .loading; await s.start() } }
        }
        net.start(queue: DispatchQueue(label: "orvex.net"))
    }

    func start() async {
        API.shared.reloadToken()
        guard API.shared.token != nil else { phase = .login; return }
        // فتح فوري من آخر بيانات محفوظة، ثم التحديث من الخادم
        if phase == .loading, let c = LocalCache.load("boot"), c["me"].isObject, c["app"]["enabled"].isTrue || c["me"]["role"].string == "owner" {
            me = c["me"]; app = c["app"]; unread = c["unread"].int ?? 0; status = c["status"]
            ConfigStore.shared.restore()
            Prefs.shared.applyAdmin(app["display"], canCustomize: can("app.customize"))
            phase = .ready
        }
        await boot()
    }
    /// عند الرجوع إلى التطبيق
    func resume() async {
        switch phase {
        case .ready: await refreshStatus(); await ConfigStore.shared.load(); await refreshBoot()
        case .login: if API.shared.token == nil { API.shared.reloadToken(); if API.shared.token != nil { phase = .loading; await start() } }
        case .offline, .killed: phase = .loading; await start()
        default: break
        }
    }
    /// يحدّث الصلاحيات وما يظهر للمشرف دون إعادة تشغيل التطبيق
    func refreshBoot() async {
        guard let r = try? await API.shared.get("/app/boot"), r["me"].isObject else { return }
        me = r["me"]; app = r["app"]; unread = r["unread"].int ?? unread
        cacheBoot()
        if !app["enabled"].isTrue && !isOwner { phase = .killed(app["message"].text.isEmpty ? "أوقف المسؤول التطبيق مؤقتًا." : app["message"].text); return }
        offerUpdate()
    }
    private func cacheBoot() { LocalCache.save("boot", ["me": me, "app": app, "unread": .number(Double(unread)), "status": status]) }
    private func offerUpdate() {
        let up = app["update"], b = up["build"].int ?? 0
        if ProcessInfo.processInfo.environment["ORVEX_NO_UPDATE"] == "1" { return }
        // لا تظهر البطاقة تلقائيًا مرة أخرى بعد «لاحقًا» إلا إذا كان التحديث إلزاميًا أو صدر بناء أحدث
        if up.isObject, b > Bundle.main.build, (up["mandatory"].isTrue && !isOwner) || b > Session.skippedBuild { if pendingUpdate == nil { pendingUpdate = up } }
    }

    func boot() async {
        do {
            let r = try await API.shared.get("/app/boot")
            me = r["me"]; app = r["app"]; unread = r["unread"].int ?? 0
            signedOut = nil
            Prefs.shared.applyAdmin(app["display"], canCustomize: can("app.customize"))
            if !app["enabled"].isTrue && !isOwner {
                phase = .killed(app["message"].text.isEmpty ? "أوقف المسؤول التطبيق مؤقتًا." : app["message"].text); return
            }
            offerUpdate()
            let first = phase != .ready
            phase = .ready
            if first || !routed, let r = ProcessInfo.processInfo.environment["ORVEX_ROUTE"], !r.isEmpty { Router.shared.open(r) }
            routed = true
            startPing()
            await refreshStatus()
            cacheBoot()
            Task { await ConfigStore.shared.load() }
        } catch let e as APIError {
            if e.status == 401 { if e.data["auth"].isTrue { signOutLocal(); signedOut = e.message } else { phase = .offline(e.message) } }
            else if e.status == 423 { phase = .killed(e.message) }
            else if phase == .ready { startPing() } // نعرض آخر بيانات محفوظة، والتحديث يكمل عند عودة الاتصال
            else { phase = .offline(e.message) }
        } catch is CancellationError {} catch { if phase != .ready { phase = .offline(error.localizedDescription) } }
    }

    func login(username: String, password: String) async throws {
        let r = try await API.shared.post("/login", ["username": .string(username), "password": .string(password), "client": "app", "deviceId": .string(Vault.deviceId), "device": .string(UIDevice.current.name)])
        guard let t = r["token"].string else { throw APIError(status: 0, message: "لم يصل رمز الدخول من الخادم.") }
        API.shared.token = t
        UserDefaults.standard.set(username, forKey: "orvex.lastUser")
        await boot()
    }

    func logout() async {
        _ = try? await API.shared.post("/logout")
        signOutLocal()
    }
    func signOutLocal() {
        pingTask?.cancel(); pingTask = nil
        API.shared.token = nil
        me = .null; status = .null; unread = 0; routed = false
        pendingUpdate = .none; alert = .none
        LocalCache.clear()
        Router.shared.reset()
        ConfigStore.shared.reset()
        phase = .login
    }

    // MARK: نبض الحضور (لمعرفة من يستخدم التطبيق الآن) والإشعارات
    func startPing() {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.ping()
                try? await Task.sleep(nanoseconds: 25_000_000_000)
            }
        }
    }
    func ping() async {
        guard phase == .ready else { return }
        let d = UIDevice.current
        var sys = utsname(); uname(&sys)
        let model = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        if let r = try? await API.shared.post("/ping", ["page": .string(page), "device": ["model": .string(model), "os": .string(d.systemVersion), "app": .string(Bundle.main.version), "build": .number(Double(Bundle.main.build)), "name": .string(d.name)]]) {
            unread = r["unread"].int ?? 0
            if let a = r["alert"].object, let id = a["id"]?.int, id != lastAlertId {
                lastAlertId = id; UserDefaults.standard.set(id, forKey: "orvex.lastAlert")
                alert = r["alert"]
            }
        }
    }
    func refreshStatus() async {
        if let s = try? await API.shared.get("/status") { status = s; unread = s["unread"].int ?? unread }
    }
}

// MARK: - الرسائل المؤقتة أسفل الشاشة
@MainActor
final class Toasts: ObservableObject {
    static let shared = Toasts()
    struct Item: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var kind: String = "ok"
        var actionTitle: String? = nil
        var action: (() -> Void)? = nil
        static func == (a: Item, b: Item) -> Bool { a.id == b.id }
    }
    @Published var items: [Item] = []
    func show(_ text: String, _ kind: String = "ok", action: String? = nil, _ fn: (() -> Void)? = nil) {
        let it = Item(text: text, kind: kind, actionTitle: action, action: fn)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { items = [it] }
        Haptics.notify(kind == "bad" ? .error : .success)
        Task { try? await Task.sleep(nanoseconds: UInt64(action == nil ? 3.5e9 : 8e9)); withAnimation { self.items.removeAll { $0.id == it.id } } }
    }
    func error(_ e: Error) {
        if e is CancellationError { return }
        if let a = e as? APIError, a.status == 499 { return }
        show((e as? APIError)?.message ?? e.localizedDescription, "bad")
    }
}

// MARK: - تأكيد الإجراءات الحسّاسة بكلمة المرور
@MainActor
final class Confirmer: ObservableObject {
    static let shared = Confirmer()
    @Published var asking = false
    private var cont: CheckedContinuation<String?, Never>?
    func ask() async -> String? {
        await withCheckedContinuation { c in cont = c; asking = true }
    }
    func finish(_ code: String?) {
        asking = false
        cont?.resume(returning: code); cont = nil
    }
}

enum Haptics {
    static func tap() { guard Prefs.useHaptics else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func notify(_ t: UINotificationFeedbackGenerator.FeedbackType) { guard Prefs.useHaptics else { return }; UINotificationFeedbackGenerator().notificationOccurred(t) }
}
