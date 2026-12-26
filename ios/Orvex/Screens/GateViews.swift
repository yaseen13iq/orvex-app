import SwiftUI

/// جمل بطاقة الاشتراكات كما يكتبها الموقع في كل مرحلة (تشمل التعديلات غير المحفوظة)
@MainActor
final class GateLines: ObservableObject {
    @Published var now: JSON = .null
    @Published var phases: [JSON] = []
    @Published var styles: [JSON] = []
    private var task: Task<Void, Never>?
    func load(_ delay: Double = 0.45) {
        task?.cancel()
        task = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
            if Task.isCancelled { return }
            guard let r = try? await API.shared.post("/gate/lines", ["ops": ConfigStore.shared.opsJSON]), !Task.isCancelled else { return }
            withAnimation(.snappy) { self?.now = r["now"]; self?.phases = r["phases"].arr; self?.styles = r["styles"].arr }
        }
    }
}

/// الفتح والإغلاق الفوري (يُحفظ مباشرة دون لمس التعديلات الأخرى)
@MainActor
enum GateOps {
    static var store: ConfigStore { ConfigStore.shared }
    static var canNow: Bool { store.canPath(P("gate", "state")) || Session.shared.can("gate.schedule") }
    private static var auto: Bool { store.cfg["gate"]["schedule"]["enabled"].isTrue && Session.shared.can("gate.schedule") }
    private static func ready(_ st: String) -> [([Seg], JSON)] {
        let t = store.meta["v3"]["gate"]["lib"][st][0]
        return [(P("gate", "state"), .string(st))] + (t.isI18n ? [(P("gate", "text"), t)] : [])
    }
    static func open() async -> Bool {
        var ops = ready("open")
        if auto {
            let sc = store.cfg["gate"]["schedule"], now = (Date().timeIntervalSince1970 * 1000).rounded() - 1000
            ops = [(P("gate", "schedule", "openAt"), .number(now))]
            if let c = sc["closeAt"].double, c <= now { ops.append((P("gate", "schedule", "closeAt"), .null)) }
        }
        return await store.direct(ops, what: "فتح الاشتراكات الآن", done: "فُتحت الاشتراكات.")
    }
    static func close() async -> Bool {
        let end = store.cfg["gate"]["schedule"]["closedState"].str == "closed" ? "closed" : "full"
        var ops = ready(end)
        if auto {
            let sc = store.cfg["gate"]["schedule"], now = (Date().timeIntervalSince1970 * 1000).rounded() - 1000
            ops = [(P("gate", "schedule", "closeAt"), .number(now))]
            if (sc["openAt"].double ?? 0) <= 0 || (sc["openAt"].double ?? 0) >= now { ops.append((P("gate", "schedule", "openAt"), .number(now - 1000))) }
        }
        return await store.direct(ops, what: "إغلاق الاشتراكات الآن", done: "أُغلقت الاشتراكات.")
    }
    static func stateName(_ s: String) -> String { Defs.gateStates.first { $0.0 == s }?.1 ?? "—" }
    static func tone(_ s: String) -> String { s == "open" ? "ok" : s == "soon" ? "warn" : s == "full" ? "bad" : "mute" }

    /// مواعيد سريعة، الساعة السابعة مساءً بتوقيت بغداد
    static func quickDates() -> [(String, Date)] {
        var c = Calendar(identifier: .gregorian); c.timeZone = Fmt.baghdad
        let now = Date(), p = c.dateComponents([.year, .month, .day, .weekday], from: now)
        func mk(_ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: p.year, month: m, day: d, hour: 19)) ?? now }
        let m = p.month ?? 1, d = p.day ?? 1, toFri = (6 - (p.weekday ?? 1) + 7) % 7
        return [("أول الشهر القادم", mk(m + 1, 1)), ("غدًا", mk(m, d + 1)), ("الجمعة القادمة", mk(m, d + (toFri == 0 ? 7 : toFri))), ("بعد أسبوع", mk(m, d + 7))]
    }
}

// MARK: - حالة الاشتراكات
struct GateView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var lines = GateLines()
    @AppStorage("orvex.pvLang") private var pvLang = "ar"
    @State private var lang = "ar"
    @State private var phase = ""
    @State private var ask = ""
    let desc = ["open": "يمكن الاشتراك الآن", "soon": "للتشويق قبل الفتح", "full": "اكتمل العدد المطلوب", "closed": "مغلقة لوقت غير محدّد", "custom": "نص تكتبه بنفسك"]

    var g: JSON { store.v(P("gate")) }
    var sc: JSON { g["schedule"] }
    var auto: Bool { sc["enabled"].isTrue }
    var canTime: Bool { session.can("gate.schedule") }
    var canState: Bool { store.canPath(P("gate", "state")) }
    var canMore: Bool { store.canPath(P("gate", "smart")) }
    var at: Double { phase.isEmpty ? 0 : lines.phases.first { $0["k"].str == phase }?["at"].double ?? 0 }

    var body: some View {
        Page(title: "حالة الاشتراكات", intro: "حدّد موعد الفتح والإغلاق، ويكتب الموقع الجملة وحده ويغيّرها حسب اليوم والساعة عند كل زائر.", id: "gate") {
            if !store.loaded { LoadingView() } else {
                Spacer().frame(height: 6)
                SitePreview(view: "gate", at: at)
                if auto && !lines.phases.isEmpty { phaseChips }
                if canTime { modePicker }
                if auto { autoBody } else { manualBody }
                if canMore { sizeBody }
                if store.canPath(P("gate", "cta")) {
                    SectionTitle("باقي عناصر البطاقة")
                    Card { NavRow(value: AnyHashableRoute.form("gate-extra", P("gate")), title: "الأزرار والمقاعد والعدّاد", sub: "زر الاشتراك، وزر التذكير، والمقاعد، وسطر إضافي", icon: "rectangle.and.hand.point.up.left.fill", color: "indigo") }
                }
            }
        }
        .onAppear { lines.load(0) }
        .onChange(of: store.stamp) { _, _ in lines.load() }
        .onChange(of: store.rev) { _, _ in lines.load(0) }
        .confirmationDialog(ask == "open" ? "فتح الاشتراكات الآن؟" : "إغلاق الاشتراكات الآن؟", isPresented: Binding(get: { !ask.isEmpty }, set: { if !$0 { ask = "" } }), titleVisibility: .visible) {
            if ask == "open" { Button("فتح الآن") { Task { _ = await GateOps.open() } } } else { Button("إغلاق الآن", role: .destructive) { Task { _ = await GateOps.close() } } }
        } message: { Text(ask == "open" ? "تصبح مفتوحة للزوار فورًا" + (auto && sc["autoNotify"].isTrue ? "، ويبدأ إرسال التذكير للمنتظرين." : ".") : "تتغيّر الجملة في الموقع فورًا.") }
    }

    /// أزرار تعرض المعاينة في كل مرحلة
    var phaseChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                phaseChip("", "الآن")
                ForEach(Array(lines.phases.filter { ($0["at"].double ?? 0) > 0 }.enumerated()), id: \.offset) { _, x in phaseChip(x["k"].str, x["n"].str) }
            }.padding(.horizontal, 16)
        }.padding(.top, 12)
    }
    func phaseChip(_ k: String, _ n: String) -> some View {
        Button { phase = k; Haptics.tap() } label: {
            Text(n).font(.ox(13, phase == k ? .semibold : .regular)).foregroundStyle(phase == k ? C.onPrimary : C.ink2)
                .padding(.horizontal, 13).padding(.vertical, 8).background(phase == k ? C.primary : C.card, in: Capsule())
        }.buttonStyle(.plain)
    }

    var modePicker: some View {
        HStack(spacing: 10) {
            modeButton(true, "تلقائي حسب الموعد", "تختار التاريخ والساعة فقط", "calendar.badge.clock")
            modeButton(false, "يدوي", "تختار الحالة والنص بنفسك", "hand.tap.fill")
        }.padding(.horizontal, 16).padding(.top, 20)
    }
    func modeButton(_ on: Bool, _ t: String, _ s: String, _ i: String) -> some View {
        let sel = auto == on
        return Button { setMode(on) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Image(systemName: i).font(.system(size: 18, weight: .semibold)); Spacer(); Image(systemName: sel ? "checkmark.circle.fill" : "circle").foregroundStyle(sel ? C.ok : C.line) }
                Text(t).font(.ox(14.5, .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                Text(s).font(.ox(11.5)).foregroundStyle(C.mute).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .foregroundStyle(C.ink).padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(C.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(sel ? C.ink : .clear, lineWidth: 2))
        }.buttonStyle(.plain).accessibilityIdentifier(on ? "gate-auto" : "gate-manual").accessibilityAddTraits(sel ? .isSelected : [])
    }
    func setMode(_ on: Bool) {
        guard auto != on else { return }
        Haptics.tap(); phase = ""
        store.set(P("gate", "schedule", "enabled"), .bool(on))
        if on, (sc["openAt"].double ?? 0) <= 0 {
            let cd = g["countdown"]["at"].double ?? 0
            store.set(P("gate", "schedule", "openAt"), .number(cd > Date().timeIntervalSince1970 * 1000 ? cd : GateOps.quickDates()[0].1.timeIntervalSince1970 * 1000))
        }
        // عند الرجوع إلى اليدوي تبقى الجملة الظاهرة الآن كما هي
        if !on, canState, lines.now["state"].string != nil {
            store.set(P("gate", "state"), .string(lines.now["state"].str))
            if lines.now["text"].isI18n { store.set(P("gate", "text"), lines.now["text"]) }
        }
    }

    // MARK: التلقائي
    @ViewBuilder var autoBody: some View {
        if lines.now["manual"].isTrue {
            Spacer().frame(height: 14)
            Note(text: "غُيّرت الحالة يدويًا إلى «\(GateOps.stateName(lines.now["state"].str))»، وتبقى كذلك حتى الموعد القادم.", tone: "warn", icon: "hand.raised.fill")
            if canTime {
                Button { Task { await store.direct([(P("gate", "schedule", "manualAt"), 0)], what: "رجوع حالة الاشتراكات إلى التلقائي", done: "رجعت الحالة إلى الموعد التلقائي.") } } label: {
                    Text("الرجوع إلى التلقائي").font(.ox(14, .medium)).foregroundStyle(C.info).frame(maxWidth: .infinity).padding(.top, 10)
                }.buttonStyle(.plain)
            }
        }
        if canTime {
            SectionTitle("الموعد")
            Card {
                WhenRow(title: "موعد الفتح", path: P("gate", "schedule", "openAt"), optional: false)
                FlowLayout(spacing: 8) {
                    let q = GateOps.quickDates()
                    ForEach(q.indices, id: \.self) { i in
                        Button { setOpen(q[i].1) } label: { Text(q[i].0).font(.ox(13)).foregroundStyle(C.ink2).padding(.horizontal, 13).padding(.vertical, 8).background(C.fill, in: Capsule()) }.buttonStyle(.plain)
                    }
                }.padding(14)
                WhenRow(title: "موعد الإغلاق", help: closeBad ? "يجب أن يكون الإغلاق بعد الفتح." : nil, path: P("gate", "schedule", "closeAt"), emptyText: "اختياري. تبقى مفتوحة حتى تغلقها بنفسك.", suggest: { (sc["openAt"].date ?? Date()).addingTimeInterval(3 * 86400) })
            }
        } else if canState { stateCards }
        nowButtons
        if canMore {
            SectionTitle("الجملة")
            Card {
                HStack(spacing: 12) {
                    Text("عدد الأشخاص").font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                    Spacer()
                    Stepper(value: store.num(P("gate", "smart", "people"), 0), in: 0...5000) { Text(Fmt.n(g["smart"]["people"].double ?? 0)).font(.num(18, .semibold)).foregroundStyle(C.ink).frame(minWidth: 44) }.fixedSize()
                }.padding(.horizontal, 14).frame(minHeight: 58)
                ToggleRow(title: "كتابة عدد الأشخاص", isOn: store.flag(P("gate", "smart", "showPeople"), true))
                ToggleRow(title: "كتابة الساعة", isOn: store.flag(P("gate", "smart", "showTime"), true))
                ToggleRow(title: "كتابة موعد الإغلاق أثناء الفتح", isOn: store.flag(P("gate", "smart", "showClose"), true))
            }
            SectionTitle("أسلوب الكتابة")
            Card {
                let names = store.meta["v3"]["gate"]["styles"].arr
                ForEach(Array(names.enumerated()), id: \.offset) { _, x in
                    let t = lines.styles.first { $0["k"].str == x["k"].str }?["text"] ?? .null
                    TextChoice(title: x["n"].str, text: t[pvLang].string ?? t.ar, on: g["smart"]["style"].str == x["k"].str, ltr: pvLang == "en", ku: pvLang == "ku") { store.set(P("gate", "smart", "style"), x["k"]) }
                }
            }
            if !lines.phases.isEmpty {
                SectionTitle("كيف تتغيّر الجملة", trailing: "حسب توقيت الزائر")
                Card(padded: true) { timeline }
            }
            Spacer().frame(height: 14)
            Fold(title: "كتابة نص خاص بك بدل الجاهز", sub: ownUsed ? "تستخدم نصًا خاصًا الآن" : "اختياري لكل مرحلة") {
                LangSwitch(lang: $lang).padding(.bottom, 10)
                Card {
                    ForEach([("before", "قبل الموعد"), ("tomorrow", "قبل الفتح بيوم"), ("today", "يوم الفتح"), ("open", "وقت الفتح"), ("full", "بعد الإغلاق")], id: \.0) { k, n in
                        FieldView(path: P("gate", "smart", "own", k), field: Field(k, n, .long, placeholder: "فارغ: يبقى النص الجاهز")).environment(\.editLang, lang)
                    }
                }
                SectionFooter("تُملأ هذه الكلمات تلقائيًا: {الموعد} و{الساعة} و{العدد}.")
            }
        }
        if canTime {
            SectionTitle("خيارات الموعد")
            Card {
                ToggleRow(title: "عدّاد تنازلي حتى الفتح", isOn: store.flag(P("gate", "schedule", "countdown"), true))
                ToggleRow(title: "عدّاد تنازلي حتى الإغلاق", sub: "يظهر أثناء الفتح", isOn: store.flag(P("gate", "schedule", "countClose")))
                ToggleRow(title: "إرسال التذكير للمنتظرين عند الفتح", sub: "عبر بوت التيليجرام", isOn: store.flag(P("gate", "schedule", "autoNotify")))
                PickRow(title: "الحالة بعد الإغلاق", options: [("full", "اكتمل العدد"), ("closed", "مغلقة")], selection: store.pick(P("gate", "schedule", "closedState"), "full"))
            }
            if sc["autoNotify"].isTrue && session.status["cron"].isNull && session.can("system") {
                Spacer().frame(height: 10)
                Note(text: "الإرسال التلقائي يحتاج المهمة المجدولة (Cron) في إعدادات الموقع على Cloudflare، وهي غير مفعّلة حاليًا.", tone: "warn", icon: "exclamationmark.triangle.fill")
            }
        }
    }
    var closeBad: Bool { let o = sc["openAt"].double ?? 0, c = sc["closeAt"].double ?? 0; return c > 0 && c <= o }
    var ownUsed: Bool { let o = g["smart"]["own"]; return o.keys.contains { k in ["ar", "en", "ku"].contains { !o[k][$0].str.isEmpty } } }
    func setOpen(_ d: Date) {
        let v = d.timeIntervalSince1970 * 1000
        store.set(P("gate", "schedule", "openAt"), .number(v))
        if let c = sc["closeAt"].double, c > 0, c <= v { store.set(P("gate", "schedule", "closeAt"), .null) }
        Haptics.tap()
    }
    @ViewBuilder var nowButtons: some View {
        if canTime {
            let st = store.cfg["gate"]["schedule"]["enabled"].isTrue ? session.status["gate"]["state"].str : g["state"].str
            Spacer().frame(height: 14)
            HStack(spacing: 10) {
                if st != "open" { nowButton("فتح الآن", "lock.open.fill", "ok", "open") }
                if st == "open" || st == "soon" { nowButton("إغلاق الآن", "lock.fill", "bad", "close") }
            }.padding(.horizontal, 16)
        }
    }
    func nowButton(_ t: String, _ i: String, _ tone: String, _ k: String) -> some View {
        Button { ask = k } label: {
            Label(t, systemImage: i).font(.ox(15, .semibold)).foregroundStyle(C.tone(tone)).frame(maxWidth: .infinity).frame(height: 50).background(C.toneBG(tone), in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("now-" + k)
    }
    var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.phases.enumerated()), id: \.offset) { i, x in
                let on = x["on"].isTrue, last = i == lines.phases.count - 1
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(on ? C.ok : C.line).frame(width: 11, height: 11).padding(.top, 5)
                        if !last { Rectangle().fill(C.line).frame(width: 2).frame(maxHeight: .infinity) }
                    }.frame(width: 12)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(x["n"].str).font(.ox(14, .semibold)).foregroundStyle(C.ink)
                            if on { Pill(text: "الآن", tone: "ok") }
                        }
                        Text(x["text"][pvLang].string ?? x["text"].ar).font(.ox(13.5, lang: pvLang)).foregroundStyle(C.ink2).lineSpacing(2)
                    }.padding(.bottom, last ? 0 : 16)
                    Spacer(minLength: 0)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: اليدوي
    @ViewBuilder var manualBody: some View {
        if canState {
            stateCards
            let st = g["state"].str, lib = store.meta["v3"]["gate"]["lib"][st].arr
            if !lib.isEmpty {
                SectionTitle("نصوص جاهزة", trailing: "باللغات الثلاث")
                Card {
                    ForEach(Array(lib.enumerated()), id: \.offset) { _, x in
                        TextChoice(text: x[pvLang].string ?? x.ar, on: x["ar"].str == g["text"]["ar"].str, ltr: pvLang == "en", ku: pvLang == "ku") { store.set(P("gate", "text"), x) }
                    }
                }
            }
            SectionTitle("النص الظاهر للزائر")
            LangSwitch(lang: $lang).padding(.bottom, 10)
            Card { FieldView(path: P("gate", "text"), field: Field("text", "النص", .long)).environment(\.editLang, lang) }
        }
    }
    var stateCards: some View {
        VStack(spacing: 0) {
            SectionTitle("الحالة")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Defs.gateStates.indices, id: \.self) { i in
                    let st = Defs.gateStates[i], on = (auto ? lines.now["state"].str : g["state"].str) == st.0
                    Button { choose(st.0) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Circle().fill(st.0 == "custom" ? C.tiles["purple"]! : C.tone(GateOps.tone(st.0))).frame(width: 10, height: 10).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(st.1).font(.ox(15, .semibold)).foregroundStyle(C.ink)
                                Text(desc[st.0] ?? "").font(.ox(11.5)).foregroundStyle(C.mute).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(13).frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                        .background(C.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? C.ink : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("state-" + st.0).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            if auto { SectionFooter("الموعد التلقائي مفعّل. الحالة التي تختارها هنا تبقى حتى الموعد القادم.") }
        }
    }
    func choose(_ st: String) {
        Haptics.tap()
        store.set(P("gate", "state"), .string(st))
        let pre = store.meta["v3"]["gate"]["lib"][st][0]
        if pre.isI18n { store.set(P("gate", "text"), pre) } else if store.meta["presets"][st].isI18n, st != "custom" { store.set(P("gate", "text"), store.meta["presets"][st]) }
    }

    // MARK: الحجم
    @ViewBuilder var sizeBody: some View {
        SectionTitle("حجم البطاقة")
        Card {
            SliderRow(title: "الحجم", value: store.num(P("gate", "size"), 100), range: 50...150, step: 5)
            FlowLayout(spacing: 8) {
                ForEach([(60, "صغير جدًا"), (80, "صغير"), (100, "عادي"), (120, "كبير"), (140, "كبير جدًا")], id: \.0) { v, n in
                    let on = Int(g["size"].double ?? 100) == v
                    Button { store.set(P("gate", "size"), .number(Double(v))); Haptics.tap() } label: {
                        Text(n).font(.ox(13, on ? .semibold : .regular)).foregroundStyle(on ? C.onPrimary : C.ink2).padding(.horizontal, 13).padding(.vertical, 8).background(on ? C.primary : C.fill, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }.padding(14)
        }
        SectionFooter("ترتفع الصفحة وتنزل مع الحجم، وتبقى الأزرار سهلة الضغط.")
    }
}
