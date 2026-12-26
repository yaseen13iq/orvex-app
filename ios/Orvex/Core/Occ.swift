import Foundation

/// المناسبات: قيمها الأصلية من الخادم وتعديلاتك فوقها، مع حساب موعدها القادم بتوقيت بغداد
@MainActor
enum Occ {
    struct When { var start: Date; var end: Date; var day: Date; var days: Int; var now: Bool; var hijri: Bool; var len: Int }
    static let gMonths = ["كانون الثاني", "شباط", "آذار", "نيسان", "أيار", "حزيران", "تموز", "آب", "أيلول", "تشرين الأول", "تشرين الثاني", "كانون الأول"]
    static let hMonths = ["محرّم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة", "رجب", "شعبان", "رمضان", "شوّال", "ذو القعدة", "ذو الحجة"]
    static let fxNames: [String: String] = ["none": "بدون", "snow": "تساقط الثلج", "stars": "نجوم متلألئة", "sparkles": "لمعات ملوّنة", "confetti": "قصاصات ملوّنة", "balloons": "بالونات", "hearts": "قلوب طائرة", "petals": "بتلات ورد", "lanterns": "فوانيس طائرة", "fireworks": "ألعاب نارية", "bats": "خفافيش"]
    static let ornNames: [String: String] = ["none": "بدون", "lanterns": "فوانيس معلّقة", "crescents": "هلال ونجوم", "lights": "أضواء زينة", "bunting": "رايات ملوّنة", "flags-iq": "أعلام العراق", "flags-ku": "أعلام كردستان", "hearts": "قلوب معلّقة", "snowflakes": "ندف ثلج", "web": "شبكة عنكبوت"]
    static let artNames: [String: String] = ["iraq": "علم العراق", "kurd": "علم كردستان", "nowruz": "شعلة نوروز", "crescent": "هلال", "lantern": "فانوس", "mosque": "مسجد", "tree": "شجرة الميلاد", "fireworks": "ألعاب نارية", "heart": "قلب", "pumpkin": "يقطينة", "snowflake": "ندفة ثلج", "sun": "شمس", "flower": "وردة", "tag": "بطاقة تخفيض", "book": "كتاب", "army": "درع", "pulse": "نبض", "gift": "هدية", "dumbbell": "دمبل", "star": "نجمة"]
    static let icons: [String: String] = ["iraq": "flag.fill", "kurd": "flag.fill", "nowruz": "flame.fill", "crescent": "moon.stars.fill", "lantern": "lightbulb.fill", "mosque": "moon.fill", "tree": "tree.fill", "fireworks": "party.popper.fill", "heart": "heart.fill", "pumpkin": "theatermasks.fill", "snowflake": "snowflake", "sun": "sun.max.fill", "flower": "camera.macro", "tag": "tag.fill", "book": "book.fill", "army": "shield.fill", "pulse": "waveform.path.ecg", "gift": "gift.fill", "dumbbell": "dumbbell.fill", "star": "star.fill"]
    static let palettes: [(String, String, String, String)] = [
        ("ألوان الموقع", "#E0431F", "#D8A24A", "#14171D"), ("أخضر", "#1F8A5B", "#E9B949", "#0E5236"), ("فيروزي", "#0F8A86", "#E9C46A", "#0A4F4D"), ("أحمر ملكي", "#C62839", "#1F7A52", "#0E3B2A"),
        ("بنفسجي ليلي", "#7B61FF", "#FFD166", "#1B1F3B"), ("وردي", "#E5486F", "#FF9EB5", "#5A1A2E"), ("أزرق هادئ", "#2A6F97", "#E9C46A", "#163A5A"), ("شتوي", "#5DADE2", "#D6EAF8", "#1B4F72"),
        ("علم العراق", "#CE1126", "#007A3D", "#141414"), ("علم كردستان", "#ED2024", "#278E43", "#FEBD11"),
    ]

    private static var store: ConfigStore { ConfigStore.shared }
    static var meta: JSON { store.meta["occ"] }
    static func path(_ id: String, _ p: [Seg] = []) -> [Seg] { [.key("occasions"), .key("list"), .key(id)] + p }
    static func isCustom(_ id: String) -> Bool { id.hasPrefix("c_") }
    static func customIds(_ c: JSON) -> [String] { c["occasions"]["custom"].arr.compactMap(\.string) }
    static func ids(_ c: JSON? = nil) -> [String] { meta["ids"].arr.compactMap(\.string) + customIds(c ?? store.draft) }
    static func preset(_ id: String) -> JSON { let p = meta["presets"][id]; return p.isObject ? p : meta["custom"] }
    static func raw(_ id: String, _ c: JSON? = nil) -> JSON { (c ?? store.draft)["occasions"]["list"][id] }
    /// القيمة الفعلية: تعديلك إن وُجد، وإلا الأصلية
    static func v(_ id: String, _ p: [Seg], _ c: JSON? = nil) -> JSON { let r = raw(id, c).at(p); return r.isNull ? preset(id).at(p) : r }
    static func isEdited(_ id: String) -> Bool { !raw(id).keys.isEmpty }
    static func name(_ id: String) -> String {
        let own = raw(id)["name"]["ar"].str
        if !own.isEmpty { return own }
        let n = preset(id)["name"].ar
        return n.isEmpty ? "مناسبة" : n
    }
    static func icon(_ id: String) -> String { icons[v(id, P("banner", "art")).str] ?? "star.fill" }

    /// المناسبة العاملة الآن في الموقع المنشور
    static func active() -> (id: String, manual: Bool, until: Date?)? {
        let o = store.cfg["occasions"], now = Date()
        let until = o["until"].double.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil }
        if let id = o["active"].string, !id.isEmpty, until == nil || until! > now { return (id, true, until) }
        var best: (String, Date)? = nil
        for id in ids(store.cfg) where raw(id, store.cfg)["auto"].isTrue {
            guard let w = when(id, store.cfg) else { continue }
            let from = w.start.addingTimeInterval(-86400 * (v(id, P("pre"), store.cfg).double ?? 0))
            if now >= from, now < w.end, best == nil || w.start < best!.1 { best = (id, w.start) }
        }
        return best.map { ($0.0, false, nil) }
    }
    /// أقرب مناسبة قادمة
    static func next() -> (id: String, w: When)? {
        ids(store.cfg).compactMap { id in when(id, store.cfg).map { (id: id, w: $0) } }.filter { !$0.w.now }.min { $0.w.start < $1.w.start }
    }

    // MARK: التاريخ
    private static var cache: [String: When?] = [:]
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private static let hijri: Calendar = { var c = Calendar(identifier: .islamicUmmAlQura); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    static func when(_ id: String, _ c: JSON? = nil) -> When? {
        let raw = JSON.object(JObject([("t", v(id, P("when", "t"), c)), ("m", v(id, P("when", "m"), c)), ("d", v(id, P("when", "d"), c)), ("len", v(id, P("when", "len"), c))]))
        let D = 86400.0, B = 3 * 3600.0
        let t = floor((Date().timeIntervalSince1970 + B) / D) * D
        let key = JSONCodec.string(raw) + id + String(Int(t))
        if let hit = cache[key] { return hit }
        if cache.count > 400 { cache = [:] }
        let m = raw["m"].int ?? 1, d = raw["d"].int ?? 1, len = max(1, min(60, raw["len"].int ?? 1)), type = raw["t"].str
        let y = utc.component(.year, from: Date(timeIntervalSince1970: t))
        var start: Double? = nil
        if type == "g" {
            for k in -1...1 where start == nil {
                if let s = utc.date(from: DateComponents(year: y + k, month: m, day: d))?.timeIntervalSince1970, s + Double(len) * D > t { start = s }
            }
        } else if type == "lastfri" {
            for k in -1...1 where start == nil {
                guard let first = utc.date(from: DateComponents(year: y + k, month: m + 1, day: 1)) else { continue }
                let last = first.addingTimeInterval(-D), dow = utc.component(.weekday, from: last) - 1
                let s = last.timeIntervalSince1970 - Double((dow + 2) % 7) * D
                if s + Double(len) * D > t { start = s }
            }
        } else {
            var x = t - Double(len + 1) * D
            while x < t + 400 * D {
                let p = hijri.dateComponents([.month, .day], from: Date(timeIntervalSince1970: x))
                if p.month == m, p.day == d, x + Double(len) * D > t { start = x; break }
                x += D
            }
        }
        guard let s = start else { cache[key] = .some(nil); return nil }
        // ليلة العيد: المناسبة تبدأ قبل يومها بيوم، فيُعرض اليوم نفسه
        let eve: [String: (Int, Int)] = ["christmas": (12, 24), "newyear": (12, 31), "nowruz": (3, 20)]
        let shift = eve[id].map { $0.0 == m && $0.1 == d && len > 1 ? D : 0 } ?? 0
        let r = When(start: Date(timeIntervalSince1970: s - B), end: Date(timeIntervalSince1970: s - B + Double(len) * D), day: Date(timeIntervalSince1970: s - B + shift + 12 * 3600), days: Int(((s - t) / D).rounded()), now: t >= s && t < s + Double(len) * D, hijri: type == "h", len: len)
        cache[key] = r
        return r
    }
    static func soon(_ w: When) -> String {
        if w.now { return "الآن" }
        if w.days <= 0 { return "اليوم" }
        if w.days == 1 { return "غدًا" }
        return "بعد " + Fmt.plural(w.days, "يوم", "يومين", "أيام", "يومًا")
    }
}
