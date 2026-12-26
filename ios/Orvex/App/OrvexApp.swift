import SwiftUI

@main
struct OrvexApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var session = Session.shared
    @StateObject var prefs = Prefs.shared
    @Environment(\.scenePhase) var phase

    init() {
        API.shared.confirmProvider = { _ in await Confirmer.shared.ask() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_IQ"))
                .environmentObject(session)
                .environmentObject(prefs)
                .preferredColorScheme(prefs.colorScheme)
                .tint(C.info)
                .task { await session.start() }
                .onOpenURL { url in if let h = url.host { Router.shared.open(h) } }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await session.resume() } }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let big = UIFont(name: "ReadexPro-Bold", size: 32) ?? .boldSystemFont(ofSize: 32)
        let small = UIFont(name: "ReadexPro-SemiBold", size: 17) ?? .boldSystemFont(ofSize: 17)
        let nav = UINavigationBar.appearance()
        nav.largeTitleTextAttributes = [.font: big]
        nav.titleTextAttributes = [.font: small]
        let tab = UITabBarItem.appearance()
        let tf = UIFont(name: "ReadexPro-Medium", size: 10.5) ?? .systemFont(ofSize: 10.5)
        tab.setTitleTextAttributes([.font: tf], for: .normal)
        tab.setTitleTextAttributes([.font: tf], for: .selected)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont(name: "ReadexPro-Medium", size: 13) ?? .systemFont(ofSize: 13)], for: .normal)
        return true
    }
}

/// التنقّل بين التبويبات والصفحات
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var tab = "home"
    @Published var homePath = NavigationPath()
    @Published var adminPath = NavigationPath()
    @Published var statsPath = NavigationPath()
    @Published var accountPath = NavigationPath()

    static let statsScreens: Set<String> = ["live", "speed"]
    static let adminScreens: Set<String> = ["waitlist", "cast", "casts", "bot", "users", "mods", "notify-send", "files", "app-updates", "app-control", "system", "history", "log"]
    static let accountScreens: Set<String> = ["inbox", "display", "security", "about"]

    /// عند تسجيل الخروج: كل التبويبات ترجع إلى بدايتها
    func reset() {
        tab = "home"
        homePath = NavigationPath(); adminPath = NavigationPath(); statsPath = NavigationPath(); accountPath = NavigationPath()
    }

    /// يفتح صفحة بالاسم (يستخدم للروابط والإشعارات والاختبارات)
    func open(_ dest: String) {
        switch dest {
        case "home", "site": tab = "home"; homePath = NavigationPath(); return
        case "stats": tab = "stats"; statsPath = NavigationPath(); return
        case "admin": tab = "admin"; adminPath = NavigationPath(); return
        case "account", "settings": tab = "account"; accountPath = NavigationPath(); return
        case "update": if let u = Session.shared.availableUpdate { Session.shared.pendingUpdate = u }; return
        case "schedule": open("gate"); return
        default: break
        }
        if dest.hasPrefix("form:"), let id = dest.split(separator: ":").last.map(String.init) {
            let r = AnyHashableRoute.form(id, formBase(id))
            if id == "bot" { tab = "admin"; adminPath = NavigationPath([r]) } else { tab = "home"; homePath = NavigationPath([r]) }
            return
        }
        if dest.hasPrefix("list:"), let id = dest.split(separator: ":").last.map(String.init) {
            tab = "home"; homePath = NavigationPath([AnyHashableRoute.list(id, listBase(id))]); return
        }
        if dest.hasPrefix("occ:"), let id = dest.split(separator: ":").last.map(String.init) {
            tab = "home"; homePath = NavigationPath([OccRoute(id: id)]); return
        }
        if Router.statsScreens.contains(dest) { tab = "stats"; statsPath = NavigationPath([dest]); return }
        if Router.adminScreens.contains(dest) { tab = "admin"; adminPath = NavigationPath([dest]); return }
        if Router.accountScreens.contains(dest) { tab = "account"; accountPath = NavigationPath([dest]); return }
        tab = "home"; homePath = NavigationPath([dest])
    }
    func formBase(_ id: String) -> [Seg] {
        switch id {
        case "gate-extra": return P("gate")
        case "vip", "included", "goals", "steps", "compare", "gym", "train", "changelog", "gallery", "developer", "visitors", "maintenance", "offline": return P(id)
        case "bot": return P("notify")
        case "page-about": return P("pages", "about")
        case "page-terms": return P("pages", "terms")
        case "page-privacy": return P("pages", "privacy")
        default: return []
        }
    }
    func listBase(_ id: String) -> [Seg] {
        switch id { case "plans": return P("plans"); case "counters": return P("counters"); case "faq": return P("faq"); default: return [] }
    }
}
