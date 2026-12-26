import SwiftUI

// MARK: - أقسام الصفحة الرئيسية
/// المحتوى أولًا، ثم مفتاح إظهار لكل جزء في الصفحة
struct HomeSectionsView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    struct Sec { let title: String; let icon: String; let color: String; let route: AnyHashableRoute; var perm = "content" }
    let secs: [Sec] = [
        Sec(title: "التعريف والأزرار", icon: "person.text.rectangle", color: "graphite", route: .form("intro", [])),
        Sec(title: "الأرقام", icon: "number", color: "blue", route: .list("counters", P("counters"))),
        Sec(title: "ما تشمله الباقات", icon: "checklist", color: "green", route: .form("included", P("included"))),
        Sec(title: "اختر هدفك", icon: "target", color: "red", route: .form("goals", P("goals"))),
        Sec(title: "خطوات المتابعة", icon: "list.number", color: "indigo", route: .form("steps", P("steps"))),
        Sec(title: "جدول المقارنة", icon: "tablecells", color: "teal", route: .form("compare", P("compare"))),
        Sec(title: "القاعة والموقع", icon: "mappin.and.ellipse", color: "orange", route: .form("gym", P("gym"))),
        Sec(title: "وضع التدريب", icon: "figure.strengthtraining.traditional", color: "purple", route: .form("train", P("train")), perm: "train"),
        Sec(title: "معرض النتائج", icon: "photo.on.rectangle", color: "pink", route: .form("gallery", P("gallery"))),
        Sec(title: "تحديثات المنصة", icon: "sparkles", color: "amber", route: .form("changelog", P("changelog"))),
        Sec(title: "عدّاد المتصفحين", icon: "person.2.wave.2", color: "steel", route: .form("visitors", P("visitors")), perm: "look"),
        Sec(title: "بطاقة المطوّر", icon: "signature", color: "graphite", route: .form("developer", P("developer"))),
    ]
    @State private var tab = "show"
    var layout: [JSON] { store.meta["layout"].arr }
    var groups: [(String, [JSON])] {
        var out: [(String, [JSON])] = []
        for it in layout {
            let g = it["g"].str
            if let i = out.firstIndex(where: { $0.0 == g }) { out[i].1.append(it) } else { out.append((g, [it])) }
        }
        return out
    }
    var body: some View {
        let edit = session.canAny(["content", "train"]), show = session.can("look")
        Page(title: "أقسام الصفحة الرئيسية", intro: "أظهر أي جزء في الصفحة أو أخفه، أو عدّل محتواه.", id: "sections") {
            if !store.loaded { LoadingView() } else {
                if edit && show {
                    Picker("", selection: $tab) { Text("إظهار وإخفاء").tag("show"); Text("تعديل المحتوى").tag("edit") }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.top, 8)
                }
                if show && (tab == "show" || !edit) {
                    ForEach(groups, id: \.0) { g in
                        SectionTitle(g.0)
                        Card { ForEach(g.1, id: \.self) { it in ToggleRow(title: it["n"].str, sub: it["d"].str, isOn: visible(it)).accessibilityIdentifier("part-" + it["k"].str) } }
                    }
                } else {
                    Spacer().frame(height: 14)
                    Card {
                        ForEach(secs.filter { session.can($0.perm) }, id: \.title) { s in NavRow(value: s.route, title: s.title, icon: s.icon, color: s.color) }
                    }
                }
            }
        }
    }
    /// كل جزء له مفتاح خاص به، أو يتبع خيارًا موجودًا في قسمه
    func visible(_ it: JSON) -> Binding<Bool> {
        let f = it["flag"].str
        if !f.isEmpty { return store.flag(f.split(separator: ".").map { .key(String($0)) }, true) }
        let p: [Seg] = [.key("layout"), .key("hide"), .key(it["k"].str)]
        return Binding(get: { !store.v(p).isTrue }, set: { show in
            // الخادم لا يقبل حذف المفتاح، فيُكتب «غير مخفي» إذا كان محفوظًا
            if !show { store.set(p, true) } else if store.cfg.at(p).isNull { store.set(p, nil) } else { store.set(p, false) }
        })
    }
}

// MARK: - اللغات والترجمة
struct LangsView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var r = Remote("/i18n")
    var items: [JSON] { r.data["items"].arr }
    var body: some View {
        Page(title: "اللغات والترجمة", intro: "الموقع بثلاث لغات: العربية والكردية السورانية والإنجليزية. أي نص تغيّره دون ترجمة يظهر هنا حتى لا تختلط اللغات.", id: "langs") {
            if session.can("look") {
                SectionTitle("لغة الزائر الجديد")
                Card { FieldView(path: P("ui", "lang"), field: Field("ui.lang", "اللغة", .choice([("ar", "العربية"), ("ku", "الكردية السورانية"), ("en", "الإنجليزية")]))) }
                SectionFooter("يستطيع الزائر تغييرها من زر اللغة، وتبقى محفوظة عنده.")
            }
            SectionTitle("نصوص تنقصها الترجمة", trailing: r.loaded && !items.isEmpty ? Fmt.n(items.count) : nil)
            RemoteBody(r: r) {
                if items.isEmpty { Card { HStack(spacing: 12) { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(C.ok); Text("كل النصوص مترجمة باللغات الثلاث.").font(.ox(15)).foregroundStyle(C.ink); Spacer() }.padding(16) } }
                else { VStack(spacing: 12) { ForEach(Array(items.prefix(80).enumerated()), id: \.offset) { _, x in row(x) } } }
            }
        }
        .task { await store.load(); await r.load() }
        .refreshable { await r.load() }
        .onChange(of: store.rev) { _, _ in Task { await r.load() } }
    }
    func row(_ x: JSON) -> some View {
        let p = pathFromJSON(x["p"]), i18n = store.v(p).isI18n || store.v(p).isNull
        return Card {
            VStack(alignment: .leading, spacing: 4) {
                Text(FieldNames.label(p)).font(.ox(12.5)).foregroundStyle(C.mute)
                Text(x["ar"].string ?? store.v(p)["ar"].str).font(.ox(15)).foregroundStyle(C.ink).lineLimit(4)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            if i18n, x["ku"].isTrue { TextBlock(title: "بالكردية", text: store.text(p, lang: "ku"), multiline: true, ku: true) }
            if i18n, x["en"].isTrue { TextBlock(title: "بالإنجليزية", text: store.text(p, lang: "en"), ltr: true, multiline: true) }
        }
    }
}

// MARK: - الصفحات الإضافية
struct PagesView: View {
    @ObservedObject var store = ConfigStore.shared
    var body: some View {
        Page(title: "الصفحات الإضافية", intro: "صفحات مستقلة يصل إليها الزائر من أسفل الموقع.", id: "pages") {
            Spacer().frame(height: 10)
            Card {
                let pages: [(String, String, String, String)] = [("about", "من أنا", "person.fill", "blue"), ("terms", "شروط الاشتراك", "doc.plaintext.fill", "graphite"), ("privacy", "سياسة الخصوصية", "lock.doc.fill", "teal")]
                ForEach(pages.indices, id: \.self) { i in
                    let p = pages[i]
                    NavRow(value: AnyHashableRoute.form("page-" + p.0, P("pages", p.0)), title: p.1, sub: "iraqfit.com/" + p.0, icon: p.2, color: p.3,
                           pill: store.v(P("pages", p.0, "enabled")).bool == false ? ("مخفية", "mute") : nil)
                }
            }
        }
    }
}

// MARK: - وضع الموقع
struct ModeView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    var body: some View {
        let mode = store.v(P("mode")).str
        let modes: [(String, String, String, String, String, String)] = [
            ("live", "يعمل", "الموقع متاح لجميع الزوار.", "checkmark.circle.fill", "ok", ""),
            ("maintenance", "صيانة", "تظهر للزائر صفحة صيانة مع موعد العودة إن حدّدته.", "wrench.and.screwdriver.fill", "warn", "mode.maintenance"),
            ("offline", "إيقاف", "تظهر للزائر صفحة خطأ بسيطة. استخدمه بحذر.", "pause.circle.fill", "bad", "mode.offline"),
        ]
        Page(title: "وضع الموقع", intro: "التغيير إجراء حسّاس، ولا يُطبَّق إلا بعد الضغط على «حفظ».", id: "mode") {
            if !store.loaded { LoadingView() } else {
                Spacer().frame(height: 10)
                Card {
                    ForEach(modes.indices, id: \.self) { i in
                        let m = modes[i]
                        if m.5.isEmpty || session.can(m.5) {
                            Button { store.set(P("mode"), .string(m.0)); Haptics.tap() } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: m.3).font(.system(size: 24)).foregroundStyle(C.tone(m.4)).frame(width: 32)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(m.1).font(.ox(16, .semibold)).foregroundStyle(C.ink)
                                        Text(m.2).font(.ox(12.5)).foregroundStyle(C.mute).lineSpacing(1)
                                    }
                                    Spacer()
                                    Image(systemName: mode == m.0 ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(mode == m.0 ? C.tone(m.4) : C.line)
                                }
                                .padding(14).contentShape(Rectangle())
                            }.buttonStyle(RowPress()).accessibilityIdentifier("mode-" + m.0)
                        }
                    }
                }
                if session.canAny(["mode.maintenance", "mode.offline"]) {
                    SectionTitle("الصفحات التي يراها الزائر")
                    Card {
                        if session.can("mode.maintenance") { NavRow(value: AnyHashableRoute.form("maintenance", P("maintenance")), title: "صفحة الصيانة", sub: "النص وعدّاد العودة", icon: "wrench.and.screwdriver.fill", color: "amber") }
                        if session.can("mode.offline") { NavRow(value: AnyHashableRoute.form("offline", P("offline")), title: "صفحة الإيقاف", sub: "النص ورمز الخطأ", icon: "pause.circle.fill", color: "red") }
                    }
                }
            }
        }
    }
}

// MARK: - البحث في نصوص الموقع
struct TextsView: View {
    @ObservedObject var store = ConfigStore.shared
    @State private var q = ""
    @State private var filter = "all"
    var body: some View {
        let ov = store.v(P("texts", "over")), hd = store.v(P("texts", "hide"))
        let keys = store.ui.keys.filter { k in
            let u = store.ui[k]
            if filter == "mod" && ov[k].isNull { return false }
            if filter == "hid" && !hd["ui." + k].isTrue { return false }
            if q.count < 2 { return true }
            let n = TextsView.norm(q)
            return TextsView.norm(u["oar"].str).contains(n) || TextsView.norm(u["oen"].str).contains(n) || TextsView.norm(ov[k]["ar"].str).contains(n)
        }
        Page(title: "نصوص الموقع", intro: "ابحث عن أي عبارة كما تظهر في الموقع، ثم عدّلها أو أخفِها.", id: "texts") {
            Picker("", selection: $filter) { Text("الكل").tag("all"); Text("المعدّلة").tag("mod"); Text("المخفية").tag("hid") }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.top, 8)
            SectionTitle(keys.count == 1 ? "عبارة واحدة" : "\(Fmt.n(keys.count)) عبارة", trailing: keys.count > 120 ? "يظهر أول 120 — استخدم البحث" : nil)
            Card { ForEach(Array(keys.prefix(120)), id: \.self) { k in UIWordRow(key: k) } }
        }
        .searchable(text: $q, prompt: "ابحث عن عبارة")
    }
    static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "[\\u064B-\\u065F\\u0670\\u0640]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression).replacingOccurrences(of: "ة", with: "ه").replacingOccurrences(of: "ى", with: "ي")
    }
}
struct UIWordRow: View {
    let key: String
    @ObservedObject var store = ConfigStore.shared
    var body: some View {
        let u = store.ui[key], op: [Seg] = [.key("texts"), .key("over"), .key(key)], ov = store.v(op)
        let hidden = store.v(P("texts", "hide"))["ui." + key].isTrue
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("الأصل: " + u["oar"].str).font(.ox(12)).foregroundStyle(C.mute).lineLimit(1)
                Spacer()
                if !ov.isNull { Pill(text: "معدّلة", tone: "info") }
                if hidden { Pill(text: "مخفية", tone: "warn") }
                Menu {
                    if !ov.isNull { Button { store.set(op, nil) } label: { Label("استعادة النص الأصلي", systemImage: "arrow.uturn.backward") } }
                    Button { let hp: [Seg] = [.key("texts"), .key("hide"), .key("ui." + key)]; if hidden { store.set(hp, nil) } else { store.set(hp, true) } } label: {
                        Label(hidden ? "إظهار العبارة" : "إخفاء العبارة", systemImage: hidden ? "eye" : "eye.slash")
                    }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(C.mute).frame(width: 32, height: 28) }
            }
            TextField("بالعربية", text: binding("ar", u), axis: .vertical).font(.ox(15)).foregroundStyle(C.ink)
            TextField(u["oku"].str.isEmpty ? "بالكردية" : u["oku"].str, text: kurdish, axis: .vertical).font(.ox(14, lang: "ku")).foregroundStyle(C.ink2)
            TextField("English", text: binding("en", u), axis: .vertical).font(.ox(14)).foregroundStyle(C.ink2).environment(\.layoutDirection, .leftToRight)
        }
        .opacity(hidden ? 0.55 : 1)
        .padding(14)
    }
    /// الخانة الفارغة تعني الترجمة الجاهزة الظاهرة بلون باهت
    var kurdish: Binding<String> {
        let op: [Seg] = [.key("texts"), .key("over"), .key(key)]
        return Binding(get: { store.v(op)["ku"].str }, set: { nv in
            let u = store.ui[key]
            var ov = store.v(op)
            if ov.isNull { ov = ["ar": .string(u["oar"].str), "en": .string(u["oen"].str)] }
            if nv.isEmpty { if var o = ov.object { o.remove("ku"); ov = .object(o) } } else { ov["ku"] = .string(nv) }
            if ov["ar"].str == u["oar"].str && ov["en"].str == u["oen"].str && nv.isEmpty { store.set(op, nil) } else { store.set(op, ov) }
        })
    }
    func binding(_ l: String, _ u: JSON) -> Binding<String> {
        let op: [Seg] = [.key("texts"), .key("over"), .key(key)]
        return Binding(get: {
            let ov = store.v(op)
            return ov.isNull ? u["o" + l].str : ov[l].str
        }, set: { nv in
            var ov = store.v(op)
            if ov.isNull { ov = ["ar": .string(u["oar"].str), "en": .string(u["oen"].str)] }
            ov[l] = .string(nv)
            if ov["ar"].str == u["oar"].str && ov["en"].str == u["oen"].str && ov["ku"].str.isEmpty { store.set(op, nil) } else { store.set(op, ov) }
        })
    }
}
