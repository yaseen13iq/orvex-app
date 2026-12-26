import SwiftUI

/// حساب العرض كما يفعل الموقع
@MainActor
enum Offer {
    static func isOn(_ o: JSON) -> Bool {
        let t = Date().timeIntervalSince1970 * 1000, e = o["endsAt"].double ?? 0, s = o["startsAt"].double ?? 0
        return o["enabled"].isTrue && !(e > 0 && t >= e) && !(s > 0 && t < s)
    }
    static func kind(_ p: JSON) -> String {
        let g = p["offer"]
        if ["free", "price", "gift", "text"].contains(g["kind"].str) { return g["kind"].str }
        if (g["freeMonths"].double ?? 0) > 0 { return "free" }
        return (g["oldPriceIQD"].double ?? 0) > (p["priceIQD"].double ?? 0) ? "price" : "text"
    }
    static func months(_ n: Int) -> String { Fmt.plural(n, "شهر واحد", "شهرين", "أشهر", "شهرًا") }
    /// (الجملة، هل هي جاهزة للنشر؟)
    static func summary(_ p: JSON) -> (String, Bool)? {
        let g = p["offer"], k = kind(p), m = p["months"].int ?? 0, f = g["freeMonths"].int ?? 0
        if k == "free" { return f > 0 ? ("المشترك يدفع \(months(m)) ويحصل على \(months(m + f)).", true) : ("اختر عدد الأشهر المجانية.", false) }
        if k == "price" {
            let o = g["oldPriceIQD"].double ?? 0, c = p["priceIQD"].double ?? 0
            return o > c && c > 0 ? ("خصم \(Fmt.percent(1 - c / o))، ويوفّر المشترك \(Fmt.money(o - c)).", true) : ("اكتب السعر القديم أكبر من الجديد حتى تُحسب النسبة.", false)
        }
        if k == "gift" { return g["bonus"].ar.isEmpty && g["headline"].ar.isEmpty ? ("اكتب الهدية التي يحصل عليها المشترك.", false) : nil }
        return nil
    }
    static func style(_ g: JSON) -> String {
        let s = g["style"].str, v = ConfigStore.shared.meta["v3"]["offer"]
        return v["old"][s].string ?? (s.isEmpty ? "poster" : s)
    }
    static let swatch: [String: UInt32] = ["ember": 0xE0431F, "brass": 0xD8A24A, "jade": 0x17A97C, "ocean": 0x1E7FD6, "violet": 0x7C4DE0, "rose": 0xE23E6B, "cyan": 0x16A9BF, "lime": 0xA8D62A]
}

struct OffersView: View {
    var planId = ""
    @ObservedObject var store = ConfigStore.shared
    @State private var sel = ""
    @State private var lang = "ar"
    @State private var askStop = false
    var plans: [JSON] { store.v(P("plans")).arr }
    var idx: Int { plans.firstIndex { $0["id"].str == sel } ?? 0 }
    var p: JSON { idx < plans.count ? plans[idx] : .null }
    var g: JSON { p["offer"] }
    var v: JSON { store.meta["v3"]["offer"] }
    func seg(_ k: String) -> [Seg] { P("plans", idx, "offer", k) }

    var body: some View {
        Page(title: "العروض", intro: "اختر الباقة ثم نوع العرض، ويكتب الموقع كلام العرض وحده باللغات الثلاث.", id: "offers") {
            if !store.loaded { LoadingView() }
            else if plans.isEmpty { EmptyState(icon: "tag", title: "لا توجد باقات بعد", sub: "أضف باقة أولًا من «الباقات والأسعار».") }
            else {
                planTabs
                Spacer().frame(height: 14)
                Card {
                    ToggleRow(title: "العرض ظاهر في الموقع", sub: status, isOn: Binding(get: { g["enabled"].isTrue }, set: { enable($0) })).accessibilityIdentifier("offerOn")
                }
                Spacer().frame(height: 14)
                SitePreview(view: "plan", id: p["id"].str)
                kindBody
                SectionTitle("الشكل", trailing: v["styles"].arr.first { $0["k"].str == Offer.style(g) }?["n"].str)
                OfferGallery(planId: p["id"].str, style: Offer.style(g)) { s in
                    store.set(seg("style"), .string(s)); if !g["enabled"].isTrue { enable(true) }
                }
                SectionFooter("اسحب لترى الأشكال العشرة على باقتك نفسها، واضغط على الشكل الذي يعجبك.")
                colorBody
                timeBody
                Spacer().frame(height: 22)
                Fold(title: "تغيير كلام العرض", sub: "اختياري. يكتبه الموقع من الأرقام تلقائيًا") {
                    LangSwitch(lang: $lang).padding(.bottom, 10)
                    Card {
                        FieldView(path: seg("badge"), field: Field("badge", "الكلمة الصغيرة", placeholder: "عرض خاص")).environment(\.editLang, lang)
                        if Offer.kind(p) != "text" { FieldView(path: seg("headline"), field: Field("headline", "العنوان")).environment(\.editLang, lang) }
                        FieldView(path: seg("note"), field: Field("note", "السطر تحت العنوان", .long)).environment(\.editLang, lang)
                        if Offer.kind(p) != "gift" { FieldView(path: seg("bonus"), field: Field("bonus", "هدية إضافية")).environment(\.editLang, lang) }
                    }
                }
                if plans.count > 1 {
                    SectionTitle("كل الباقات")
                    Card {
                        ActionRow(title: "نقل الشكل والألوان والوقت إلى باقي الباقات", icon: "square.on.square") { copyStyle() }
                        if plans.contains(where: { $0["offer"]["enabled"].isTrue }) { ActionRow(title: "إيقاف كل العروض", icon: "stop.circle", tone: "bad") { askStop = true } }
                    }
                    SectionFooter("نوع العرض وتشغيله يبقى لكل باقة وحدها.")
                }
            }
        }
        .onAppear { if sel.isEmpty { sel = planId.isEmpty ? (plans.first { Offer.isOn($0["offer"]) } ?? plans.first)?["id"].str ?? "" : planId } }
        .confirmationDialog("إيقاف كل العروض؟", isPresented: $askStop, titleVisibility: .visible) {
            Button("إيقافها", role: .destructive) { for i in plans.indices where plans[i]["offer"]["enabled"].isTrue { store.set(P("plans", i, "offer", "enabled"), false) } }
        } message: { Text("تختفي من الموقع بعد الضغط على «حفظ»، وتبقى إعداداتها محفوظة.") }
    }

    var status: String {
        guard g["enabled"].isTrue else { return "متوقف" }
        let t = Date().timeIntervalSince1970 * 1000
        if let e = g["endsAt"].double, e > 0, t >= e { return "انتهى موعده، فلا يظهر للزائر" }
        if let s = g["startsAt"].double, s > 0, t < s { return "يبدأ " + Fmt.date(g["startsAt"].date) }
        return p["enabled"].bool == false ? "الباقة نفسها مخفية من الموقع" : "ظاهر الآن"
    }
    func enable(_ on: Bool) {
        store.set(seg("enabled"), .bool(on))
        if on, g["kind"].str.isEmpty {
            let k = Offer.kind(p) == "text" ? "free" : Offer.kind(p)
            store.set(seg("kind"), .string(k))
            if k == "free", (g["freeMonths"].double ?? 0) < 1 { store.set(seg("freeMonths"), 1) }
        }
    }
    var planTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(plans.enumerated()), id: \.offset) { i, x in
                    let on = i == idx, live = Offer.isOn(x["offer"])
                    Button { withAnimation(.snappy) { sel = x["id"].str }; Haptics.tap() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(x["title"].ar.isEmpty ? "باقة" : x["title"].ar).font(.ox(14.5, .semibold)).lineLimit(1)
                            HStack(spacing: 5) {
                                if live { Circle().fill(C.ok).frame(width: 7, height: 7) }
                                Text(live ? "عليها عرض" : x["offer"]["enabled"].isTrue ? "بموعد" : "بلا عرض").font(.ox(12)).opacity(0.7)
                            }
                        }
                        .foregroundStyle(on ? C.onPrimary : C.ink).padding(.horizontal, 16).padding(.vertical, 11)
                        .background(on ? C.primary : C.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }.buttonStyle(.plain).accessibilityIdentifier("offerPlan-\(i)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal, 16)
        }.padding(.top, 10)
    }

    // MARK: النوع
    @ViewBuilder var kindBody: some View {
        let k = Offer.kind(p)
        SectionTitle("نوع العرض")
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach([("free", "أشهر مجانية", "calendar.badge.plus"), ("price", "سعر أقل", "tag.fill"), ("gift", "هدية", "gift.fill"), ("text", "نص خاص بك", "textformat")], id: \.0) { x in
                let on = k == x.0 && (g["enabled"].isTrue || !g["kind"].str.isEmpty)
                Button { setKind(x.0) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: x.2).font(.system(size: 17, weight: .semibold)).frame(width: 24)
                        Text(x.1).font(.ox(14.5, .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(C.ink).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 58)
                    .background(C.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? C.ink : .clear, lineWidth: 2))
                }.buttonStyle(.plain).accessibilityIdentifier("kind-" + x.0).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(.horizontal, 16)
        Spacer().frame(height: 10)
        switch k {
        case "free":
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("كم شهرًا مجانيًا؟").font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                        Spacer()
                        Stepper(value: store.num(seg("freeMonths"), 0), in: 0...36) { Text(Fmt.n(g["freeMonths"].double ?? 0)).font(.num(18, .semibold)).foregroundStyle(C.ink).frame(minWidth: 30) }.fixedSize()
                    }
                    HStack(spacing: 8) {
                        ForEach([1, 2, 3, 4, 6], id: \.self) { n in
                            let on = g["freeMonths"].int == n
                            Button { store.set(seg("freeMonths"), .number(Double(n))); if !g["enabled"].isTrue { enable(true) }; Haptics.tap() } label: {
                                Text(Fmt.n(n)).font(.num(17, .semibold)).foregroundStyle(on ? C.onPrimary : C.ink).frame(maxWidth: .infinity).frame(height: 46).background(on ? C.primary : C.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }.buttonStyle(.plain).accessibilityIdentifier("free-\(n)")
                        }
                    }
                }.padding(14)
            }
        case "price":
            Card {
                NumberFieldRow(title: "السعر القديم", unit: "د.ع", value: store.number(seg("oldPriceIQD")), grouping: true)
                NumberFieldRow(title: "السعر الجديد", unit: "د.ع", value: store.number(P("plans", idx, "priceIQD")), grouping: true)
                NumberFieldRow(title: "السعر القديم", unit: "$", value: store.number(seg("oldPriceUSD")), grouping: true)
                NumberFieldRow(title: "السعر الجديد", unit: "$", value: store.number(P("plans", idx, "priceUSD")), grouping: true)
            }.id("price-\(idx)")
        case "gift":
            LangSwitch(lang: $lang).padding(.bottom, 10)
            Card { FieldView(path: seg("bonus"), field: Field("bonus", "ما الهدية؟")).environment(\.editLang, lang) }
        default:
            LangSwitch(lang: $lang).padding(.bottom, 10)
            Card { FieldView(path: seg("headline"), field: Field("headline", "كلام العرض")).environment(\.editLang, lang) }
        }
        if let s = Offer.summary(p) { Spacer().frame(height: 10); Note(text: s.0, tone: s.1 ? "ok" : "warn", icon: s.1 ? "checkmark.circle.fill" : "pencil.circle.fill") }
    }
    func setKind(_ k: String) {
        Haptics.tap()
        store.set(seg("kind"), .string(k))
        if k == "free", (g["freeMonths"].double ?? 0) < 1 { store.set(seg("freeMonths"), 1) }
        if !g["enabled"].isTrue { store.set(seg("enabled"), true) }
    }

    // MARK: اللون والتأثير
    @ViewBuilder var colorBody: some View {
        SectionTitle("اللون والتأثير")
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("اللون").font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                FlowLayout(spacing: 12) {
                    ForEach(Array(v["colors"].arr.enumerated()), id: \.offset) { _, x in
                        let k = x["k"].str, on = g["color"].str == k
                        if k == "hex" {
                            ColorPicker("", selection: Binding(get: { Color(css: g["hex"].str) ?? Color(hex: 0xE0431F) }, set: { c in
                                let h = c.css; if h != g["hex"].str || !on { store.set(seg("hex"), .string(h)); store.set(seg("color"), "hex") }
                            }), supportsOpacity: false).labelsHidden().frame(width: 38, height: 38)
                                .overlay(Circle().stroke(on ? C.ink : .clear, lineWidth: 2.5).padding(-4)).accessibilityLabel("لون من اختيارك")
                        } else {
                            Button { store.set(seg("color"), .string(k)); Haptics.tap() } label: {
                                Group {
                                    if let h = Offer.swatch[k] { Circle().fill(Color(hex: h)) }
                                    else { Circle().fill(LinearGradient(stops: [.init(color: .white, location: 0.5), .init(color: .black, location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)).overlay(Circle().stroke(C.line)) }
                                }.frame(width: 38, height: 38).overlay(Circle().stroke(on ? C.ink : .clear, lineWidth: 2.5).padding(-4))
                            }.buttonStyle(.plain).accessibilityLabel(x["n"].str).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }.padding(.vertical, 4)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            PickRow(title: "تأثير على العرض", options: opts("fx"), selection: store.pick(seg("fx"), "none"))
            PickRow(title: "تأثير على البطاقة كلها", options: opts("cardFx"), selection: store.pick(seg("cardFx"), "none"))
            ToggleRow(title: "تلوين البطاقة كلها بلون العرض", isOn: store.flag(seg("tint")))
            SliderRow(title: "سرعة الحركة", value: store.num(seg("speed"), 100), range: 40...250, step: 10)
        }
    }
    func opts(_ k: String) -> [(String, String)] {
        let own = ["sheen": "لمعة على البطاقة كلها", "lift": "بطاقة بارزة أكبر"]
        return v[k].arr.map { ($0["k"].str, own[$0["k"].str] ?? $0["n"].str) }
    }

    // MARK: الوقت
    @ViewBuilder var timeBody: some View {
        let has = (g["endsAt"].double ?? 0) > 0
        SectionTitle("الوقت")
        Card {
            WhenRow(title: "بداية العرض", path: seg("startsAt"), emptyText: "يبدأ فور الحفظ.")
            WhenRow(title: "نهاية العرض", help: has && (g["endsAt"].double ?? 0) <= Date().timeIntervalSince1970 * 1000 ? "مضى هذا الموعد، لذلك لا يظهر العرض." : nil, path: seg("endsAt"), emptyText: "يبقى حتى توقفه بنفسك.", suggest: { Date().addingTimeInterval(7 * 86400) })
            if has {
                ToggleRow(title: "عدّاد تنازلي لنهاية العرض", isOn: store.flag(seg("timer")))
                ToggleRow(title: "كتابة تاريخ النهاية", isOn: store.flag(seg("showEndsAt")))
            }
        }
    }
    func copyStyle() {
        let keys = ["style", "color", "hex", "fx", "cardFx", "tint", "speed", "timer", "showEndsAt", "startsAt", "endsAt", "badge"], src = g, i = idx
        for j in plans.indices where j != i { for k in keys where src.object?[k] != nil { store.set(P("plans", j, "offer", k), src[k]) } }
        Toasts.shared.show("انتقل الشكل والألوان والوقت. اضغط «حفظ» للنشر.")
    }
}

/// الأشكال العشرة على الباقة نفسها، من الموقع مباشرة
struct OfferGallery: View {
    var planId: String
    var style: String
    var pick: (String) -> Void
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var m = PreviewModel()
    @AppStorage("orvex.pvLang") private var lang = "ar"
    @AppStorage("orvex.pvTheme") private var theme = "dark"
    @State private var h: CGFloat = 230
    private let z: CGFloat = 0.72
    var styles: [JSON] { store.meta["v3"]["offer"]["styles"].arr }
    var width: CGFloat { (28 + CGFloat(styles.count) * 268 + CGFloat(max(0, styles.count - 1)) * 14 + 2) * z }
    var body: some View {
        ScrollViewReader { sp in
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .top) {
                    WebBox(html: m.html, height: $h, measure: "Math.ceil(document.querySelector('.pv-g').getBoundingClientRect().bottom)", zoom: z).frame(width: width, height: h).accessibilityHidden(true)
                    HStack(spacing: 14 * z) {
                        ForEach(Array(styles.enumerated()), id: \.offset) { _, x in
                            let on = style == x["k"].str
                            Button { pick(x["k"].str); Haptics.tap() } label: {
                                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.001))
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? C.info : .clear, lineWidth: 3))
                                    .overlay(alignment: .topLeading) { if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(.white, C.info).padding(8) } }
                            }.buttonStyle(.plain).frame(width: 268 * z).id(x["k"].str)
                                .accessibilityLabel("شكل " + x["n"].str).accessibilityIdentifier("style-" + x["k"].str).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }.padding(.horizontal, 14 * z).padding(.vertical, 6).frame(width: width, height: h, alignment: .leading)
                }
            }
            .environment(\.layoutDirection, lang == "en" ? .leftToRight : .rightToLeft)
            .background(theme == "dark" ? Color(hex: 0x0D0E12) : Color(hex: 0xF5F3EE))
            .overlay { if m.html.isEmpty { if let e = m.error { Text(e).font(.ox(13)).foregroundStyle(C.mute).padding() } else { ProgressView() } } }
            .onAppear { go(0); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sp.scrollTo(style, anchor: .center) } }
            .onChange(of: planId) { _, _ in go(0); sp.scrollTo(style, anchor: .center) }
        }
        .onChange(of: store.stamp) { _, _ in go(0.9) }
        .onChange(of: lang) { _, _ in go(0) }
        .onChange(of: theme) { _, _ in go(0) }
    }
    func go(_ d: Double) { m.load(view: "offers", id: planId, lang: lang, theme: theme, delay: d) }
}
