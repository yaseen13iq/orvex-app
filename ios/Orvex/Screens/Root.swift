import SwiftUI

struct RootView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var confirmer = Confirmer.shared
    var body: some View {
        ZStack(alignment: .top) {
            switch session.phase {
            case .loading: SplashView()
            case .login: LoginView()
            case .ready: MainTabs()
            case .killed(let m): StopView(icon: "pause.circle", title: "التطبيق متوقف مؤقتًا", message: m, retry: true)
            case .offline(let m): StopView(icon: "wifi.exclamationmark", title: "تعذّر الاتصال بالخادم", message: m, retry: true)
            }
            ToastLayer()
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .sheet(isPresented: $confirmer.asking, onDismiss: { if confirmer.asking == false { confirmer.finish(nil) } }) { ConfirmSheet() }
        .sheet(item: Binding(get: { session.pendingUpdate.flatMap { $0.isObject ? UpdateItem(u: $0) : nil } }, set: { if $0 == nil, let u = session.pendingUpdate { if u["mandatory"].isTrue && !session.isOwner { session.pendingUpdate = .none } else { session.skipUpdate(u) } } })) { it in
            UpdateSheet(update: it.u).interactiveDismissDisabled(it.u["mandatory"].isTrue && !session.isOwner)
        }
        .alert(session.alert?["title"].str ?? "", isPresented: Binding(get: { session.alert != nil && session.pendingUpdate == nil && !confirmer.asking && session.phase == .ready }, set: { if !$0 { session.alert = nil } })) {
            Button("عرض الإشعارات") { session.alert = nil; Router.shared.open("inbox") }
            Button("حسنًا", role: .cancel) { session.alert = nil }
        } message: { Text(session.alert?["body"].str ?? "") }
    }
}
struct UpdateItem: Identifiable { let u: JSON; var id: String { "\(u["version"].str)-\(u["build"].int ?? 0)" } }

// MARK: - التبويبات: الرئيسية، الإدارة، الإحصاءات، الحساب
/// يظهر للمشرف ما يملك صلاحيته فقط: تبويب «الإدارة» أو «الإحصاءات» يختفي إذا لم يكن له فيه شيء
struct MainTabs: View {
    @EnvironmentObject var session: Session
    @ObservedObject var router = Router.shared
    var body: some View {
        TabView(selection: $router.tab) {
            Tab("الرئيسية", systemImage: "house", value: "home") {
                NavigationStack(path: $router.homePath) { HomeView().withDestinations() }.saveBar()
            }
            if session.showsAdmin {
                Tab("الإدارة", systemImage: "slider.horizontal.3", value: "admin") {
                    NavigationStack(path: $router.adminPath) { AdminView().withDestinations() }.saveBar()
                }
            }
            if session.showsStats {
                Tab("الإحصاءات", systemImage: "chart.bar", value: "stats") {
                    NavigationStack(path: $router.statsPath) { StatsView().withDestinations() }.saveBar()
                }
            }
            Tab("الحساب", systemImage: "person.crop.circle", value: "account") {
                NavigationStack(path: $router.accountPath) { AccountView().withDestinations() }.saveBar()
            }
            .badge(session.unread > 0 ? Text(verbatim: Fmt.n(session.unread)) : nil)
        }
        .onChange(of: router.tab) { _, _ in Haptics.tap() }
        .onChange(of: session.showsAdmin) { _, v in if !v, router.tab == "admin" { router.tab = "home" } }
        .onChange(of: session.showsStats) { _, v in if !v, router.tab == "stats" { router.tab = "home" } }
    }
}

extension View {
    func saveBar() -> some View { safeAreaInset(edge: .bottom, spacing: 0) { SaveBar() } }
}

// MARK: - الوجهات
struct UserRoute: Hashable { var id: String }
struct VersionRoute: Hashable { var id: Int }
struct CastRoute: Hashable { var id: String }
struct OccRoute: Hashable, Identifiable { var id: String }
/// عرض باقة محددة
struct OfferRoute: Hashable { var id: String }

struct DestinationsModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: String.self) { ScreenFor(id: $0) }
            .navigationDestination(for: AnyHashableRoute.self) { r in
                switch r {
                case .form(let id, let base): FormPage(def: Defs.form(id), base: base)
                case .list(let id, let path): ListPage(def: Defs.list(id), path: path)
                case .screen(let s): ScreenFor(id: s)
                case .offer(let p): OffersView(planId: ConfigStore.shared.v(p)["id"].str)
                }
            }
            .navigationDestination(for: UserRoute.self) { UserEditView(id: $0.id) }
            .navigationDestination(for: VersionRoute.self) { VersionDetailView(id: $0.id) }
            .navigationDestination(for: CastRoute.self) { CastDetailView(id: $0.id) }
            .navigationDestination(for: OccRoute.self) { OccasionEditView(id: $0.id) }
            .navigationDestination(for: OfferRoute.self) { OffersView(planId: $0.id) }
    }
}
extension View { func withDestinations() -> some View { modifier(DestinationsModifier()) } }

struct ScreenFor: View {
    let id: String
    var body: some View {
        switch id {
        // الموقع
        case "gate": GateView()
        case "offers": OffersView()
        case "occasions": OccasionsView()
        case "langs": LangsView()
        case "preview": FullPreviewView()
        case "plans": ListPage(def: Defs.list("plans"), path: P("plans"))
        case "pricing": FormPage(def: Defs.form("pricing"), base: [])
        case "sections": HomeSectionsView()
        case "faq": ListPage(def: Defs.list("faq"), path: P("faq"))
        case "pages": PagesView()
        case "links": FormPage(def: Defs.form("links"), base: [])
        case "seo": FormPage(def: Defs.form("seo"), base: [])
        case "look": FormPage(def: Defs.form("look"), base: [])
        case "mood": FormPage(def: Defs.form("mood"), base: [])
        case "texts": TextsView()
        case "mode": ModeView()
        case "geo": GeoView()
        // الإحصاءات
        case "live": LiveView()
        case "speed": SpeedView()
        // الإدارة
        case "waitlist": WaitlistView()
        case "cast": CastComposeView()
        case "casts": CastsView()
        case "bot": FormPage(def: Defs.form("bot"), base: P("notify"))
        case "users": UsersView()
        case "mods": ModsView()
        case "history": HistoryView()
        case "log": ActivityLogView()
        case "files": FilesView()
        case "app-updates": AppUpdatesView()
        case "app-control": AppControlView()
        case "system": SystemView()
        case "notify-send": SendNoteView()
        // الحساب
        case "inbox": InboxView()
        case "display": DisplayView()
        case "security": SecurityView()
        case "about": AboutView()
        case "search": SearchView()
        default: EmptyState(icon: "questionmark.circle", title: "الصفحة غير موجودة")
        }
    }
}

// MARK: - الشاشات العامة
struct SplashView: View {
    var body: some View {
        VStack(spacing: 18) {
            OrvexSymbol(size: 64)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(C.bg.ignoresSafeArea())
    }
}

struct StopView: View {
    var icon: String
    var title: String
    var message: String
    var retry = false
    @EnvironmentObject var session: Session
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon).font(.system(size: 46, weight: .light)).foregroundStyle(C.mute)
            Text(title).font(.ox(21, .bold)).foregroundStyle(C.ink)
            Text(message).font(.ox(15)).foregroundStyle(C.mute).multilineTextAlignment(.center).lineSpacing(3).padding(.horizontal, 30)
            if retry {
                PrimaryButton(title: "إعادة المحاولة", icon: "arrow.clockwise") { session.phase = .loading; await session.start() }.frame(maxWidth: 300).padding(.top, 8)
                Button("تسجيل الخروج") { session.signOutLocal() }.font(.ox(14)).foregroundStyle(C.mute)
            }
            Spacer()
            Text("تصميم وتطوير ياسين محمد").font(.ox(12)).foregroundStyle(C.mute)
        }
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(C.bg.ignoresSafeArea())
    }
}

/// تأكيد الإجراءات الحسّاسة
struct ConfirmSheet: View {
    @ObservedObject var c = Confirmer.shared
    @State private var code = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield").font(.system(size: 38, weight: .light)).foregroundStyle(C.ink).padding(.top, 26)
            Text("تأكيد إجراء حسّاس").font(.ox(20, .bold))
            Text("أدخل كلمة المرور (أو الرمز السري إن كنت قد حددته) لتأكيد هذا الإجراء.").font(.ox(14)).foregroundStyle(C.mute).multilineTextAlignment(.center).padding(.horizontal, 24)
            SecureField("كلمة المرور", text: $code).focused($focused).font(.ox(16))
                .padding(14).background(C.fill, in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20)
                .submitLabel(.done).onSubmit { if !code.isEmpty { c.finish(code) } }
                .accessibilityIdentifier("confirmCode")
            PrimaryButton(title: "تأكيد", disabled: code.isEmpty) { c.finish(code) }
            Button("إلغاء") { c.finish(nil) }.font(.ox(15)).foregroundStyle(C.mute)
            Spacer()
        }
        .presentationDetents([.medium])
        .presentationBackground(C.bg)
        .onAppear { code = ""; focused = true }
    }
}
