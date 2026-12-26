import SwiftUI

// MARK: - الرئيسية: حالة الموقع وكل ما يظهر فيه للزائر
struct HomeView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @State private var ask = ""
    let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var s: JSON { session.status }
    var body: some View {
        Page(title: "الرئيسية", intro: "مرحبًا \(session.firstName)", id: "home") {
            if session.stale { Note(text: "لا يوجد اتصال بالخادم. المعروض آخر بيانات محفوظة، وتتحدّث وحدها عند عودة الاتصال.", tone: "warn", icon: "wifi.exclamationmark").padding(.bottom, 12).accessibilityIdentifier("staleNote") }
            if session.shows("home.status") { hero }
            if session.shows("home.alerts"), !s["problems"].arr.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(s["problems"].arr.enumerated()), id: \.offset) { _, p in Note(text: p["t"].str, tone: "warn", icon: "exclamationmark.triangle.fill") }
                }.padding(.top, 12)
            }
            if session.shows("home.preview") { previewButtons }
            if !store.loaded { LoadingView() } else { tiles; groups }
        }
        .toolbar {
            if session.shows("home.search") {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: "search") { Image(systemName: "magnifyingglass") }.accessibilityLabel("البحث").accessibilityIdentifier("searchBtn")
                }
            }
        }
        .refreshable { await session.refreshBoot(); await session.refreshStatus(); await store.load(force: true) }
        .task { await store.load(); await session.refreshStatus() }
        .onReceive(timer) { _ in Task { await session.refreshStatus() } }
        .confirmationDialog(ask == "open" ? "فتح الاشتراكات الآن؟" : "إغلاق الاشتراكات الآن؟", isPresented: Binding(get: { !ask.isEmpty }, set: { if !$0 { ask = "" } }), titleVisibility: .visible) {
            if ask == "open" { Button("فتح الآن") { Task { _ = await GateOps.open() } } } else { Button("إغلاق الآن", role: .destructive) { Task { _ = await GateOps.close() } } }
        } message: { Text("يتغيّر الموقع للزوار فورًا.") }
    }

    // MARK: بطاقة الحالة
    var health: (String, Color) {
        switch s["health"].str {
        case "ok": return ("الموقع يعمل", Color(hex: 0x3DD68C))
        case "maintenance": return ("الموقع في وضع الصيانة", Color(hex: 0xF0B44C))
        case "down": return ("الموقع متوقف عن الزوار", Color(hex: 0xF0626A))
        case "warn": return ("الموقع يعمل، ويحتاج إلى انتباه", Color(hex: 0xF0B44C))
        default: return ("جارٍ التحقق من الموقع…", Color(hex: 0x8A919C))
        }
    }
    var next: (String, Date)? {
        guard let d = s["schedule"]["next"]["at"].date else { return nil }
        return (s["schedule"]["next"]["kind"].str == "close" ? "تُغلق" : "تُفتح", d)
    }
    var hero: some View {
        let h = health, st = s["gate"]["state"].str, dim = Color(hex: 0x9AA1AB)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(h.1).frame(width: 9, height: 9).overlay(Circle().stroke(h.1.opacity(0.25), lineWidth: 5))
                Text(h.0).font(.ox(13.5, .medium)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                if !s["version"].str.isEmpty { Text(s["version"].str).font(.num(11, .medium)).foregroundStyle(dim) }
            }
            HStack(spacing: 8) {
                Text("الاشتراكات").font(.ox(13)).foregroundStyle(dim)
                Text(st.isEmpty ? "—" : GateOps.stateName(st)).font(.ox(13, .semibold))
                    .foregroundStyle(st == "open" ? Color(hex: 0x3DD68C) : st == "soon" ? Color(hex: 0xF0B44C) : st == "full" ? Color(hex: 0xF59AA0) : .white)
            }.padding(.top, 20)
            Text(s["gate"]["texts"]["ar"].string ?? s["gate"]["text"].str).font(.ox(18, .semibold)).foregroundStyle(.white).lineSpacing(5).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("gateSentence")
            if let n = next {
                Label("\u{200F}\(n.0) \(Fmt.date(n.1))", systemImage: "clock").font(.ox(12.5)).foregroundStyle(dim).padding(.top, 10)
            }
            if session.canAny(["gate", "gate.state", "gate.schedule"]) {
                HStack(spacing: 10) {
                    if session.shows("home.quick"), GateOps.canNow, !st.isEmpty {
                        let open = st == "open"
                        Button { ask = open ? "close" : "open" } label: {
                            Label(open ? "إغلاق الآن" : "فتح الآن", systemImage: open ? "lock.fill" : "lock.open.fill").font(.ox(14.5, .semibold)).foregroundStyle(Color(hex: 0x0B0C0E))
                                .frame(maxWidth: .infinity).frame(height: 46).background(.white, in: Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("quickGate")
                    }
                    NavigationLink(value: "gate") {
                        Text("الموعد والنص").font(.ox(14.5, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 46).background(.white.opacity(0.12), in: Capsule())
                    }.buttonStyle(.plain).accessibilityIdentifier("heroGate")
                }.padding(.top, 18)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(C.hero, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 16)
    }
    var previewButtons: some View {
        HStack(spacing: 10) {
            NavigationLink(value: "preview") { small("معاينة الموقع", "iphone") }.buttonStyle(.plain).accessibilityIdentifier("previewBtn")
            Link(destination: URL(string: API.shared.base) ?? URL(string: "https://iraqfit.com")!) { small("فتح في Safari", "safari") }
        }.padding(.horizontal, 16).padding(.top, 10)
    }
    func small(_ t: String, _ i: String) -> some View {
        Label(t, systemImage: i).font(.ox(14, .medium)).foregroundStyle(C.ink).frame(maxWidth: .infinity).frame(height: 46).background(C.card, in: Capsule())
    }

    // MARK: المربعات
    struct Tile { var id: String; var title: String; var value: String; var icon: String; var color: String; var live = false }
    var tileList: [Tile] {
        var t: [Tile] = []
        let plans = store.v(P("plans")).arr
        if session.canAny(["gate", "gate.state", "gate.schedule"]) {
            let auto = store.v(P("gate", "schedule", "enabled")).isTrue
            t.append(Tile(id: "gate", title: "حالة الاشتراكات", value: auto ? "تلقائية حسب الموعد" : "يدوية", icon: "door.left.hand.open", color: "green"))
        }
        if session.can("plans") {
            let on = plans.filter { $0["enabled"].bool != false && Offer.isOn($0["offer"]) }.count
            t.append(Tile(id: "offers", title: "العروض", value: on == 0 ? "لا يوجد عرض الآن" : on == 1 ? "عرض واحد ظاهر" : on == 2 ? "عرضان ظاهران" : "\(Fmt.n(on)) عروض ظاهرة", icon: "percent", color: "orange", live: on > 0))
            let vis = plans.filter { $0["enabled"].bool != false }.count
            t.append(Tile(id: "plans", title: "الباقات والأسعار", value: vis == 1 ? "باقة ظاهرة" : vis == 2 ? "باقتان ظاهرتان" : "\(Fmt.n(vis)) باقات ظاهرة", icon: "tag.fill", color: "amber"))
        }
        if session.can("themes") {
            let a = Occ.active(), n = a == nil ? Occ.next() : nil
            t.append(Tile(id: "occasions", title: "المناسبات", value: a.map { Occ.name($0.id) + " تعمل الآن" } ?? n.map { Occ.name($0.id) + " " + Occ.soon($0.w) } ?? "لا توجد مناسبة", icon: "party.popper.fill", color: "pink", live: a != nil))
        }
        return t
    }
    @ViewBuilder var tiles: some View {
        let list = tileList
        if !list.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(list, id: \.id) { t in
                    NavigationLink(value: t.id) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack { IconTile(icon: t.icon, color: t.color, size: 36); Spacer(); if t.live { Circle().fill(C.ok).frame(width: 8, height: 8) } }
                            Spacer(minLength: 14)
                            Text(t.title).font(.ox(15, .semibold)).foregroundStyle(C.ink).lineLimit(1).minimumScaleFactor(0.85)
                            Text(t.value).font(.ox(12.5)).foregroundStyle(C.mute).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 2)
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 122, alignment: .leading)
                        .background(C.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }.buttonStyle(.plain).accessibilityIdentifier("tile-" + t.id)
                }
            }.padding(.horizontal, 16).padding(.top, 16)
        } else if !session.canAny(["content", "look", "texts", "mood", "train", "mode.maintenance", "mode.offline", "geo"]) {
            EmptyState(icon: "lock", title: "لا توجد أقسام مفتوحة لك هنا", sub: "اطلب من المسؤول الرئيسي منحك الصلاحيات التي تحتاجها.")
        }
    }

    // MARK: باقي أقسام الموقع
    @ViewBuilder var groups: some View {
        let mode = store.v(P("mode")).str
        if session.can("plans") {
            SectionTitle("الأسعار")
            Card {
                NavRow(value: AnyHashableRoute.form("vip", P("vip")), title: "باقة VIP", sub: "التدريب الشخصي داخل القاعة", icon: "crown.fill", color: "orange", pill: store.v(P("vip", "enabled")).bool == false ? ("مخفية", "mute") : nil)
                NavRow(value: "pricing", title: "العملة وشريط الاشتراك", sub: "الدينار والدولار والشريط السفلي", icon: "dollarsign.circle.fill", color: "teal")
            }
        }
        if session.canAny(["content", "look", "texts", "train"]) {
            SectionTitle("المحتوى")
            Card {
                if session.canAny(["content", "look"]) { NavRow(value: "sections", title: "أقسام الصفحة الرئيسية", sub: "تعديل كل قسم أو إخفاؤه", icon: "square.stack.3d.up.fill", color: "indigo") }
                else if session.can("train") { NavRow(value: AnyHashableRoute.form("train", P("train")), title: "وضع التدريب", sub: "بطاقة المدرّب الذكي", icon: "figure.strengthtraining.traditional", color: "purple") }
                if session.can("content") {
                    NavRow(value: "faq", title: "الأسئلة الشائعة", sub: Fmt.plural(max(1, store.v(P("faq")).arr.count), "سؤال واحد", "سؤالان", "أسئلة", "سؤالًا"), icon: "questionmark.bubble.fill", color: "teal")
                    NavRow(value: "pages", title: "الصفحات الإضافية", sub: "من أنا، والشروط، والخصوصية", icon: "doc.text.fill", color: "graphite")
                    NavRow(value: "links", title: "الروابط والتواصل", sub: "إنستغرام وواتساب والبريد", icon: "link", color: "steel")
                }
                if session.can("texts") { NavRow(value: "texts", title: "نصوص الموقع", sub: "تعديل أي عبارة أو إخفاؤها", icon: "character.cursor.ibeam", color: "purple") }
                NavRow(value: "langs", title: "اللغات والترجمة", sub: "العربية والكردية والإنجليزية", icon: "globe", color: "blue")
            }
        }
        if session.canAny(["look", "mood", "content"]) {
            SectionTitle("المظهر")
            Card {
                if session.can("look") { NavRow(value: "look", title: "المظهر الافتراضي للزوار", sub: "الوضع الداكن أو الفاتح واللون", icon: "paintpalette.fill", color: "pink") }
                if session.can("mood") { NavRow(value: "mood", title: "الترحيب حسب الوقت", sub: "عبارة وألوان تتغيّر بين الصباح والليل", icon: "sun.horizon.fill", color: "amber") }
                if session.can("content") { NavRow(value: "seo", title: "محركات البحث والحقوق", sub: "العنوان في Google وحقوق النشر", icon: "magnifyingglass", color: "graphite") }
            }
        }
        if session.canAny(["mode.maintenance", "mode.offline", "geo"]) {
            SectionTitle("التشغيل والحماية")
            Card {
                if session.canAny(["mode.maintenance", "mode.offline"]) {
                    NavRow(value: "mode", title: "وضع الموقع", sub: "تشغيل، أو صيانة، أو إيقاف", icon: "power", color: mode == "live" ? "green" : mode == "maintenance" ? "amber" : "red",
                           pill: mode == "live" ? ("يعمل", "ok") : mode == "maintenance" ? ("صيانة", "warn") : ("متوقف", "bad"))
                }
                if session.can("geo") {
                    let g = store.v(P("geo"))
                    NavRow(value: "geo", title: "حظر الدول والعناوين", sub: "منع الوصول من دول أو عناوين IP", icon: "shield.lefthalf.filled", color: "red",
                           trailing: g["enabled"].isTrue ? Fmt.plural(max(1, g["countries"].arr.count + g["ips"].arr.count), "قاعدة", "قاعدتان", "قواعد", "قاعدة") : "غير مفعّل")
                }
            }
        }
    }
}
