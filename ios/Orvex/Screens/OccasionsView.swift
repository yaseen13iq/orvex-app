import SwiftUI

// MARK: - المناسبات
struct OccasionsView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @State private var start: OccRoute?
    @State private var askStop = false
    @State private var busy = false
    var sorted: [String] {
        let ids = Occ.ids()
        func rank(_ id: String) -> Double { guard let w = Occ.when(id) else { return 9_999 }; return w.now ? -1 : Double(w.days) }
        return ids.sorted { rank($0) < rank($1) }
    }
    var body: some View {
        let act = Occ.active()
        Page(title: "المناسبات", intro: "بطاقة تهنئة صغيرة وزينة هادئة لكل مناسبة، لا تغيّر تصميم الموقع. كلها متوقفة حتى تشغّلها.", id: "occasions") {
            if !store.loaded { LoadingView() } else {
                Spacer().frame(height: 6)
                if let a = act {
                    Card {
                        HStack(spacing: 14) {
                            OccTile(id: a.id, size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(Occ.name(a.id) + " تعمل الآن").font(.ox(16, .semibold)).foregroundStyle(C.ink)
                                Text(a.manual ? (a.until.map { "تتوقف تلقائيًا " + Fmt.date($0.addingTimeInterval(-60), time: false) } ?? "تبقى حتى توقفها بنفسك") : "تعمل حسب تاريخها وتتوقف وحدها").font(.ox(12.5)).foregroundStyle(C.mute)
                            }
                            Spacer(minLength: 0)
                        }.padding(14)
                        NavRow(value: OccRoute(id: a.id), title: "تعديلها")
                        ActionRow(title: "إيقافها الآن", icon: "stop.circle", tone: "bad") { askStop = true }
                    }
                }
                SectionTitle("كل المناسبات", trailing: "الأقرب أولًا")
                Card {
                    ForEach(sorted, id: \.self) { id in row(id, act?.id == id) }
                }
                Spacer().frame(height: 14)
                PrimaryButton(title: "مناسبة جديدة", icon: "plus") { await create() }
                SectionTitle("إعدادات عامة")
                Card {
                    ToggleRow(title: "الحركة في كل المناسبات", sub: "عند الإيقاف تبقى البطاقة والزينة ثابتة", isOn: store.flag(P("occasions", "motion"), true))
                    ToggleRow(title: "زر للزائر لإيقاف المؤثرات", isOn: store.flag(P("occasions", "visitorToggle"), true))
                }
            }
        }
        .sheet(item: $start) { r in OccStartSheet(id: r.id) }
        .confirmationDialog("إيقاف المناسبة؟", isPresented: $askStop, titleVisibility: .visible) {
            Button("إيقاف", role: .destructive) { Task { await OccOps.stop() } }
        } message: { Text("يعود الموقع إلى شكله المعتاد فورًا.") }
    }
    func row(_ id: String, _ on: Bool) -> some View {
        let w = Occ.when(id)
        return HStack(spacing: 0) {
            NavigationLink(value: OccRoute(id: id)) {
                HStack(spacing: 12) {
                    OccTile(id: id, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Occ.name(id)).font(.ox(15.5, .medium)).foregroundStyle(C.ink).lineLimit(1)
                        Text(w.map { Fmt.date($0.day, time: false) + ($0.hijri ? " (تقريبي)" : "") } ?? "بلا تاريخ").font(.ox(12)).foregroundStyle(C.mute).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if on { Pill(text: "تعمل", tone: "ok") }
                    else if Occ.v(id, P("auto")).isTrue { Pill(text: "تلقائي", tone: "info") }
                    else if let w { Text(Occ.soon(w)).font(.ox(12.5)).foregroundStyle(w.now ? C.ok : C.mute) }
                }.padding(.leading, 14).padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(RowPress()).accessibilityIdentifier("occ-" + id)
            if !on {
                Button { if store.dirtyCount > 0 { Toasts.shared.show("احفظ تعديلاتك أولًا، ثم شغّل المناسبة.", "warn") } else { start = OccRoute(id: id) } } label: {
                    Image(systemName: "play.circle.fill").font(.system(size: 26)).foregroundStyle(C.ink2).frame(width: 52, height: 48)
                }.buttonStyle(.plain).accessibilityLabel("تشغيل " + Occ.name(id)).accessibilityIdentifier("occStart-" + id)
            } else { Spacer().frame(width: 14) }
        }
    }
    func create() async {
        let list = Occ.customIds(store.cfg)
        guard list.count < 30 else { Toasts.shared.show("الحد الأقصى 30 مناسبة مخصّصة.", "warn"); return }
        let id = OccOps.newId(); var c = Calendar(identifier: .gregorian); c.timeZone = Fmt.baghdad
        let p = c.dateComponents([.month, .day], from: Date())
        let ok = await store.direct([(P("occasions", "custom"), .array((list + [id]).map { .string($0) })), (Occ.path(id), ["when": ["t": "g", "m": .number(Double(p.month ?? 1)), "d": .number(Double(p.day ?? 1)), "len": 1]])], what: "إضافة مناسبة جديدة", done: "أُضيفت مناسبة جديدة.")
        if ok { Router.shared.homePath.append(OccRoute(id: id)) }
    }
}

@MainActor
enum OccOps {
    static func newId() -> String { "c_" + String((0..<6).map { _ in "abcdefghijkmnpqrstuvwxyz23456789".randomElement()! }) }
    static func stop() async { await ConfigStore.shared.direct([(P("occasions", "active"), ""), (P("occasions", "until"), 0)], what: "إيقاف المناسبة", done: "أُوقفت المناسبة.") }
}

struct OccTile: View {
    var id: String
    var size: CGFloat = 40
    @ObservedObject var store = ConfigStore.shared
    var body: some View {
        let a = Color(css: Occ.v(id, P("a")).str) ?? C.mute, c = Color(css: Occ.v(id, P("c")).str) ?? .black
        Image(systemName: Occ.icon(id)).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [a, c], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

/// تشغيل مناسبة: حتى أوقفها، أو حتى يوم محدد
struct OccStartSheet: View {
    let id: String
    @ObservedObject var store = ConfigStore.shared
    @Environment(\.dismiss) var dismiss
    @State private var byDate = false
    @State private var until = Date().addingTimeInterval(86400)
    var body: some View {
        let w = Occ.when(id), cur = Occ.active()
        VStack(spacing: 0) {
            OccTile(id: id, size: 60).padding(.top, 30)
            Text("تشغيل " + Occ.name(id)).font(.ox(20, .bold)).foregroundStyle(C.ink).padding(.top, 14)
            if let w { Text(Fmt.date(w.day, time: false) + (w.hijri ? " (تقريبي حسب رؤية الهلال)" : "")).font(.ox(13.5)).foregroundStyle(C.mute).padding(.top, 4) }
            if let c = cur, c.id != id { Note(text: "ستحلّ محل «\(Occ.name(c.id))» التي تعمل الآن.", tone: "warn", icon: "exclamationmark.triangle.fill").padding(.top, 14) }
            Card {
                TextChoice(title: "حتى أوقفها بنفسي", text: "تبقى ظاهرة في الموقع بلا موعد نهاية.", on: !byDate) { byDate = false }
                TextChoice(title: "حتى يوم محدّد", text: "تتوقف وحدها بعد نهاية هذا اليوم.", on: byDate) { byDate = true }
                if byDate {
                    DatePicker("آخر يوم", selection: $until, in: Date()..., displayedComponents: .date).font(.ox(15)).environment(\.timeZone, Fmt.baghdad).environment(\.locale, Fmt.locale).padding(.horizontal, 14).frame(minHeight: 54)
                }
            }.padding(.top, 18)
            Spacer(minLength: 16)
            PrimaryButton(title: "تشغيل الآن", icon: "play.fill") { await go() }
            Button("إلغاء") { dismiss() }.font(.ox(15)).foregroundStyle(C.mute).padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity)
        .background(C.bg.ignoresSafeArea())
        .presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { if let w { until = max(Date(), w.end.addingTimeInterval(-3600)) } }
    }
    func go() async {
        var c = Calendar(identifier: .gregorian); c.timeZone = Fmt.baghdad
        let end = c.startOfDay(for: until).addingTimeInterval(86400).timeIntervalSince1970 * 1000
        if await store.direct([(P("occasions", "active"), .string(id)), (P("occasions", "until"), .number(byDate ? end : 0))], what: "تشغيل مناسبة " + Occ.name(id), done: "بدأت مناسبة «\(Occ.name(id))» في الموقع.") { dismiss() }
    }
}

// MARK: - تعديل مناسبة
struct OccasionEditView: View {
    let id: String
    @ObservedObject var store = ConfigStore.shared
    @Environment(\.dismiss) var dismiss
    @State private var lang = "ar"
    @State private var start: OccRoute?
    @State private var askStop = false
    @State private var askReset = false
    @State private var askDelete = false

    // القيمة المعروضة هي تعديلك أو الأصلية، والكتابة تحفظ التعديل فقط
    func v(_ p: Any...) -> JSON { Occ.v(id, seg(p)) }
    func seg(_ p: [Any]) -> [Seg] { p.map { .key(String(describing: $0)) } }
    func put(_ p: [Seg], _ x: JSON?) {
        let full = Occ.path(id, p)
        if let x, Occ.preset(id).at(p) == x, store.cfg.at(full).isNull { store.set(full, nil) } else { store.set(full, x) }
    }
    func sel(_ p: Any...) -> Binding<String> { let s = seg(p); return Binding(get: { Occ.v(id, s).str }, set: { put(s, .string($0)) }) }
    func on(_ p: Any...) -> Binding<Bool> { let s = seg(p); return Binding(get: { Occ.v(id, s).isTrue }, set: { put(s, .bool($0)) }) }
    func num(_ p: Any...) -> Binding<Double> { let s = seg(p); return Binding(get: { Occ.v(id, s).double ?? 0 }, set: { put(s, .number($0)) }) }
    func words(_ p: Any...) -> Binding<String> {
        let s = seg(p) + [.key(lang)]
        return Binding(get: { Occ.raw(id).at(s).str }, set: { t in if t.isEmpty { put(s, nil) } else { put(s, .string(t)) } })
    }
    func hint(_ p: Any...) -> String {
        let s = seg(p), o = Occ.preset(id).at(s)[lang].str
        if !o.isEmpty { return o }
        let ar = Occ.v(id, s)["ar"].str
        return lang == "ku" ? (Kurdish.auto(ar).isEmpty ? "بدون ترجمة: يظهر النص العربي" : Kurdish.auto(ar)) : lang == "en" ? "بدون ترجمة: يظهر النص العربي" : ""
    }

    var body: some View {
        let act = Occ.active(), running = act?.id == id
        Page(title: Occ.name(id), intro: when, id: "occasions") {
            if !store.loaded { LoadingView() } else {
                Spacer().frame(height: 6)
                SitePreview(view: "occ", id: id, limit: 460)
                Spacer().frame(height: 14)
                if running { PrimaryButton(title: "إيقاف المناسبة", icon: "stop.fill", tone: "bad") { askStop = true } }
                else { PrimaryButton(title: "تشغيل المناسبة", icon: "play.fill") { if store.dirtyCount > 0 { Toasts.shared.show("احفظ تعديلاتك أولًا، ثم شغّل المناسبة.", "warn") } else { start = OccRoute(id: id) } } }
                dateBody
                cardBody
                colorsBody
                ornBody
                SectionTitle("هذه المناسبة")
                Card {
                    if Occ.isEdited(id) && !Occ.isCustom(id) { ActionRow(title: "إرجاعها إلى إعداداتها الأصلية", icon: "arrow.uturn.backward", tone: "warn") { askReset = true } }
                    ActionRow(title: "نسخها إلى مناسبة جديدة", icon: "plus.square.on.square") { await duplicate() }
                    if Occ.isCustom(id) { ActionRow(title: "حذف المناسبة", icon: "trash", tone: "bad") { askDelete = true } }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $start) { r in OccStartSheet(id: r.id) }
        .confirmationDialog("إيقاف المناسبة؟", isPresented: $askStop, titleVisibility: .visible) { Button("إيقاف", role: .destructive) { Task { await OccOps.stop() } } } message: { Text("يعود الموقع إلى شكله المعتاد فورًا.") }
        .confirmationDialog("إرجاع «\(Occ.name(id))» إلى الأصل؟", isPresented: $askReset, titleVisibility: .visible) { Button("إرجاع", role: .destructive) { store.set(Occ.path(id), nil); store.structural(Occ.path(id)) } } message: { Text("تُمسح تعديلاتك على هذه المناسبة بعد الضغط على «حفظ».") }
        .confirmationDialog("حذف «\(Occ.name(id))»؟", isPresented: $askDelete, titleVisibility: .visible) { Button("حذف", role: .destructive) { Task { await remove() } } } message: { Text("تُحذف المناسبة وكل إعداداتها.") }
    }
    var when: String {
        guard let w = Occ.when(id) else { return "حدّد تاريخ المناسبة." }
        return Fmt.date(w.day, time: false) + (w.hijri ? " (تقريبي)" : "") + "، " + Occ.soon(w)
    }

    @ViewBuilder var dateBody: some View {
        let t = v("when", "t").str, months = t == "h" ? Occ.hMonths : Occ.gMonths
        SectionTitle("الاسم والتاريخ")
        LangSwitch(lang: $lang).padding(.bottom, 10)
        Card {
            TextBlock(title: "اسم المناسبة" + FieldView.suffix(lang), placeholder: hint("name"), text: words("name"), ltr: lang == "en", ku: lang == "ku")
            ToggleRow(title: "تشغيلها تلقائيًا في تاريخها", sub: "تظهر وحدها كل سنة وتتوقف بعد انتهائها", isOn: on("auto"))
            if v("auto").isTrue { stepper("تبدأ قبل موعدها بـ", num("pre"), 0...30) }
            PickRow(title: "مكان الظهور", options: [("home", "الصفحة الرئيسية فقط"), ("all", "كل صفحات الموقع")], selection: sel("pages"))
        }
        Spacer().frame(height: 10)
        Fold(title: "تغيير التاريخ", sub: t == "h" ? "تاريخ هجري" : t == "lastfri" ? "آخر جمعة من الشهر" : "تاريخ ميلادي") {
            Card {
                PickRow(title: "نوع التاريخ", options: [("g", "ميلادي"), ("h", "هجري"), ("lastfri", "آخر جمعة من الشهر")], selection: sel("when", "t"))
                ChoiceRow(title: "الشهر", options: months.enumerated().map { (String($0.offset + 1), $0.element) }, selection: Binding(get: { String(v("when", "m").int ?? 1) }, set: { put(P("when", "m"), .number(Double($0) ?? 1)) }))
                if t != "lastfri" { stepper("اليوم", num("when", "d"), 1...(t == "h" ? 30 : 31), days: false) }
                stepper("المدة", num("when", "len"), 1...60)
            }
        }
    }
    func stepper(_ title: String, _ b: Binding<Double>, _ r: ClosedRange<Double>, days: Bool = true) -> some View {
        HStack {
            Text(title).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
            Spacer()
            Stepper(value: b, in: r) { Text(days ? (b.wrappedValue == 0 ? "يومه فقط" : Fmt.plural(Int(b.wrappedValue), "يوم واحد", "يومين", "أيام", "يومًا")) : Fmt.n(b.wrappedValue)).font(.ox(15, .semibold)).foregroundStyle(C.ink2) }.fixedSize()
        }.padding(.horizontal, 14).frame(minHeight: 56)
    }
    @ViewBuilder var cardBody: some View {
        SectionTitle("بطاقة التهنئة")
        Card {
            PickRow(title: "الشكل", options: [("slim", "شريط صغير"), ("chip", "شارة"), ("float", "عائمة أسفل الشاشة"), ("card", "بطاقة كبيرة"), ("none", "بدون بطاقة")], selection: sel("banner", "style"))
            if v("banner", "style").str != "none" {
                TextBlock(title: "العنوان" + FieldView.suffix(lang), placeholder: hint("banner", "title"), text: words("banner", "title"), ltr: lang == "en", ku: lang == "ku")
                TextBlock(title: "الرسالة" + FieldView.suffix(lang), placeholder: hint("banner", "text"), text: words("banner", "text"), ltr: lang == "en", multiline: true, ku: lang == "ku")
                if ["slim", "card"].contains(v("banner", "style").str) { ToggleRow(title: "إظهار الرسالة", sub: v("banner", "style").str == "slim" ? "بجانب العنوان، وتختفي على الهاتف" : nil, isOn: on("banner", "showText")) }
                ToggleRow(title: "إظهار الرسمة", isOn: on("banner", "showArt"))
                if v("banner", "showArt").isTrue { ChoiceRow(title: "الرسمة", options: Occ.meta["arts"].arr.map { ($0.str, Occ.artNames[$0.str] ?? $0.str) }, selection: sel("banner", "art")) }
            }
        }
        if v("banner", "style").str != "none" {
            Spacer().frame(height: 10)
            Fold(title: "خيارات البطاقة", sub: "الحجم والمكان والتاريخ والزر") {
                Card {
                    SliderRow(title: "الحجم", value: num("banner", "size"), range: 70...130, step: 5)
                    if v("banner", "style").str == "float" {
                        PickRow(title: "مكانها أسفل الشاشة", options: [("start", "اليمين"), ("center", "الوسط"), ("end", "اليسار")], selection: sel("banner", "fpos"))
                    } else {
                        ChoiceRow(title: "مكانها في الصفحة", options: [("top", "قبل صندوق الاشتراك"), ("after", "بعد صندوق الاشتراك"), ("plans", "فوق الأسعار"), ("bottom", "آخر الصفحة")], selection: sel("banner", "place"))
                        if v("banner", "style").str != "card" { PickRow(title: "المحاذاة", options: [("center", "الوسط"), ("start", "اليمين"), ("full", "بعرض الصفحة")], selection: sel("banner", "align")) }
                    }
                    ChoiceRow(title: "تختفي وحدها بعد", options: [("0", "لا تختفي"), ("5", "5 ثوانٍ"), ("10", "10 ثوانٍ"), ("20", "20 ثانية"), ("30", "30 ثانية"), ("60", "دقيقة")], selection: whole("banner", "hideAfter"))
                    ChoiceRow(title: "سطر التاريخ", options: [("none", "بدون"), ("date", "تاريخ المناسبة"), ("count", "عدّ تنازلي")], selection: sel("banner", "date"))
                    ToggleRow(title: "الزائر يستطيع إغلاقها", isOn: on("banner", "dismiss"))
                    ToggleRow(title: "زر داخل البطاقة", isOn: on("banner", "btn"))
                    if v("banner", "btn").isTrue {
                        TextBlock(title: "نص الزر" + FieldView.suffix(lang), placeholder: hint("banner", "btnText"), text: words("banner", "btnText"), ltr: lang == "en", ku: lang == "ku")
                        ChoiceRow(title: "وجهة الزر", options: links, selection: sel("banner", "btnLink"))
                        if v("banner", "btnLink").str.hasPrefix("http") { TextBlock(title: "الرابط", placeholder: "https://", text: sel("banner", "btnLink"), ltr: true, keyboard: .URL) }
                    }
                }
            }
        }
    }
    var links: [(String, String)] {
        let cur = v("banner", "btnLink").str, ig = store.v(P("links", "instagram")).str
        var o = [("#plans", "قسم الأسعار"), ("#vip", "قسم VIP"), ("#faq", "الأسئلة الشائعة"), ("#coach", "من أنا")]
        if !ig.isEmpty { o.append((ig, "حساب إنستغرام")) }
        o.append((cur.hasPrefix("http") && cur != ig ? cur : "https://", "رابط مخصّص"))
        return o
    }
    func whole(_ p: Any...) -> Binding<String> {
        let s = seg(p)
        return Binding(get: { String(Occ.v(id, s).int ?? 0) }, set: { put(s, .number(Double($0) ?? 0)) })
    }
    @ViewBuilder var colorsBody: some View {
        SectionTitle("الألوان")
        Card {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Occ.palettes, id: \.0) { p in
                        let on = v("a").str.uppercased() == p.1 && v("b").str.uppercased() == p.2 && v("c").str.uppercased() == p.3
                        Button { put(P("a"), .string(p.1)); put(P("b"), .string(p.2)); put(P("c"), .string(p.3)); Haptics.tap() } label: {
                            VStack(spacing: 6) {
                                HStack(spacing: 0) { ForEach([p.1, p.2, p.3], id: \.self) { x in Rectangle().fill(Color(css: x) ?? .gray) } }
                                    .frame(width: 66, height: 40).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(on ? C.ink : C.line, lineWidth: on ? 2.5 : 1))
                                Text(p.0).font(.ox(11, on ? .semibold : .regular)).foregroundStyle(on ? C.ink : C.mute).lineLimit(1)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(14)
            }
            color("اللون الأول", "a"); color("اللون الثاني", "b"); color("اللون الداكن", "c")
            ToggleRow(title: "تلوين أزرار الموقع بلون المناسبة", isOn: on("recolor"))
            SliderRow(title: "الإضاءة الخلفية", help: "توهّج خفيف بلوني المناسبة أعلى الصفحة", value: num("aura"), range: 0...100, step: 5)
            PickRow(title: "شريط تحت القائمة العلوية", options: [("none", "بدون"), ("accent", "بألوان المناسبة"), ("iq", "علم العراق"), ("ku", "علم كردستان")], selection: sel("ribbon"))
        }
    }
    func color(_ t: String, _ k: String) -> some View {
        ColorPicker(selection: Binding(get: { Color(css: v(k).str) ?? .gray }, set: { c in let h = c.css; if h != v(k).str.uppercased() { put(P(k), .string(h)) } }), supportsOpacity: false) {
            Text(t).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
        }.padding(.horizontal, 14).frame(minHeight: 54)
    }
    @ViewBuilder var ornBody: some View {
        SectionTitle("الزينة والمؤثرات")
        Card {
            PickRow(title: "زينة أعلى الصفحة", options: Occ.meta["orn"].arr.map { ($0.str, Occ.ornNames[$0.str] ?? $0.str) }, selection: sel("orn", "type"))
            if v("orn", "type").str != "none" {
                SliderRow(title: "عدد القطع", value: num("orn", "count"), range: 1...12, step: 1, unit: "")
                SliderRow(title: "حجم الزينة", value: num("orn", "size"), range: 50...180, step: 5)
                if !["lights", "bunting", "flags-iq", "flags-ku"].contains(v("orn", "type").str) {
                    PickRow(title: "الجهة", options: [("both", "الجانبان"), ("start", "اليمين"), ("end", "اليسار"), ("full", "على العرض كاملًا")], selection: sel("orn", "side"))
                }
                PickRow(title: "التمايل", options: [("none", "ثابتة"), ("calm", "هادئ"), ("normal", "عادي")], selection: sel("orn", "swing"))
                ToggleRow(title: "تظهر على الهاتف", isOn: on("orn", "mobile"))
            }
            PickRow(title: "مؤثر متحرك", options: Occ.meta["fx"].arr.map { ($0.str, Occ.fxNames[$0.str] ?? $0.str) }, selection: sel("fx", "type"))
            if v("fx", "type").str != "none" {
                SliderRow(title: "الكمية", value: num("fx", "amount"), range: 0...100, step: 5)
                SliderRow(title: "الحجم", value: num("fx", "size"), range: 40...220, step: 10)
                SliderRow(title: "السرعة", value: num("fx", "speed"), range: 20...220, step: 10)
                SliderRow(title: "الوضوح", value: num("fx", "opacity"), range: 10...100, step: 5)
                PickRow(title: "الطبقة", options: [("back", "خلف المحتوى"), ("front", "فوق المحتوى")], selection: sel("fx", "layer"))
                ChoiceRow(title: "المدة", options: [("0", "طول الوقت"), ("8", "8 ثوانٍ ثم تختفي"), ("15", "15 ثانية"), ("30", "30 ثانية"), ("60", "دقيقة")], selection: whole("fx", "duration"))
                ToggleRow(title: "يعمل على الهاتف", isOn: on("fx", "mobile"))
            }
            ToggleRow(title: "الحركة", sub: "عند الإيقاف تبقى كل العناصر ثابتة", isOn: on("motion"))
        }
    }

    func duplicate() async {
        guard store.dirtyCount == 0 else { Toasts.shared.show("احفظ تعديلاتك أولًا.", "warn"); return }
        let nid = OccOps.newId(), list = Occ.customIds(store.cfg)
        guard list.count < 30 else { Toasts.shared.show("الحد الأقصى 30 مناسبة مخصّصة.", "warn"); return }
        var it = OccasionEditView.merge(Occ.preset(id), Occ.raw(id))
        it["name"] = ["ar": .string("نسخة من " + Occ.name(id)), "en": .string("Copy of " + (Occ.v(id, P("name", "en")).str))]; it["auto"] = false
        if await store.direct([(P("occasions", "custom"), .array((list + [nid]).map { .string($0) })), (Occ.path(nid), it)], what: "نسخ مناسبة " + Occ.name(id), done: "أُنشئت نسخة جديدة.") { Router.shared.homePath.append(OccRoute(id: nid)) }
    }
    static func merge(_ a: JSON, _ b: JSON) -> JSON {
        guard var o = a.object, let n = b.object else { return b.isNull ? a : b }
        for (k, v) in n.pairs { o[k] = o[k].map { merge($0, v) } ?? v }
        return .object(o)
    }
    func remove() async {
        store.discard()
        let left = Occ.customIds(store.cfg).filter { $0 != id }
        var ops: [([Seg], JSON)] = [(P("occasions", "custom"), .array(left.map { .string($0) }))]
        if store.cfg["occasions"]["active"].str == id { ops += [(P("occasions", "active"), ""), (P("occasions", "until"), 0)] }
        if await store.direct(ops, what: "حذف مناسبة", done: "حُذفت المناسبة.") { dismiss() }
    }
}
