import SwiftUI

/// ما يظهر للمشرفين: مفتاح عام لكل قسم، ومن يملكه من المشرفين، وعناصر الشاشة الرئيسية
struct ModsView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var r = Remote("/users")
    @State private var busy: Set<String> = []
    @State private var perms: [String: Set<String>] = [:]
    var mods: [JSON] { r.data["items"].arr.filter { $0["role"].str != "owner" } }
    var hideItems: [JSON] { store.meta["v3"]["mods"]["hide"].arr }

    /// الإعداد الكامل مع الافتراضي (السجلات مخفية عن المشرفين)
    var cur: JSON {
        let m = store.v(P("app", "mods"))
        var off = JObject()
        for k in store.meta["v3"]["mods"]["off"].arr.compactMap(\.string) { off[k] = true }
        for (k, v) in m["off"].object?.pairs ?? [] { off[k] = v }
        return ["off": .object(off), "hide": m["hide"].isObject ? m["hide"] : .object(JObject())]
    }
    func put(_ group: String, _ k: String, _ v: Bool) {
        var c = cur, g = c[group].object ?? JObject()
        if group == "hide" && !v { g.remove(k) } else { g[k] = .bool(v) }
        c[group] = .object(g)
        store.set(P("app", "mods"), c)
    }

    var body: some View {
        Page(title: "ما يظهر للمشرفين", intro: "المفتاح يخفي القسم عن كل المشرفين في التطبيق ولوحة التحكم. وتحته أسماؤهم: اضغط على الاسم لتعطيه القسم أو تسحبه منه.", id: "mods") {
            if !store.loaded || (!r.loaded && r.error == nil) { LoadingView() } else {
                if mods.isEmpty { Spacer().frame(height: 10); Note(text: "لا يوجد مشرفون بعد. يمكنك ترتيب الأقسام الآن، وتنطبق على كل مشرف تضيفه لاحقًا.") }
                SectionTitle("الشاشة الرئيسية للمشرف")
                Card {
                    ForEach(hideItems, id: \.self) { x in
                        ToggleRow(title: x["n"].str, isOn: Binding(get: { !cur["hide"][x["k"].str].isTrue }, set: { put("hide", x["k"].str, !$0) })).accessibilityIdentifier("hide-" + x["k"].str)
                    }
                }
                ForEach(PermCatalog.groups, id: \.0) { g in
                    SectionTitle(g.0)
                    Card { ForEach(g.1, id: \.k) { p in row(p) } }
                }
                SectionFooter("المفاتيح تُطبَّق بعد الضغط على «حفظ». أما الأسماء فتُطبَّق فورًا.")
            }
        }
        .task { await store.load(); await r.load(); sync() }
        .refreshable { await r.load(); sync() }
    }
    func sync() { for u in mods { perms[u["id"].str] = Set(u["perms"].keys.filter { u["perms"][$0].isTrue }) } }
    func row(_ p: PermCatalog.Perm) -> some View {
        let on = !cur["off"][p.k].isTrue
        return VStack(alignment: .leading, spacing: 0) {
            ToggleRow(title: p.n, sub: on ? nil : "مخفي عن كل المشرفين", isOn: Binding(get: { on }, set: { put("off", p.k, !$0) })).accessibilityIdentifier("mod-" + p.k)
            if on, !mods.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(mods, id: \.self) { u in
                        let id = u["id"].str, has = perms[id]?.contains(p.k) == true, key = id + p.k
                        Button { Task { await flip(u, p.k) } } label: {
                            HStack(spacing: 6) {
                                if busy.contains(key) { ProgressView().controlSize(.mini) } else { Image(systemName: has ? "checkmark" : "plus").font(.system(size: 11, weight: .bold)) }
                                Text(u["name"].str).font(.ox(13, has ? .semibold : .regular))
                            }
                            .foregroundStyle(has ? C.ok : C.mute).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(has ? C.toneBG("ok") : C.fill, in: Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("give-\(u["username"].str)-\(p.k)").accessibilityAddTraits(has ? .isSelected : [])
                    }
                }.padding(.horizontal, 14).padding(.bottom, 12)
            }
        }
    }
    func flip(_ u: JSON, _ k: String) async {
        let id = u["id"].str, key = id + k
        guard !busy.contains(key) else { return }
        busy.insert(key); defer { busy.remove(key) }
        var s = perms[id] ?? []; let give = !s.contains(k)
        if give { s.insert(k) } else { s.remove(k) }
        var o = JObject(); for x in s.sorted() { o[x] = true }
        do {
            try await API.shared.post("/users/\(id)", ["perms": .object(o)])
            perms[id] = s; Haptics.tap()
            Toasts.shared.show((give ? "أُعطيت الصلاحية لـ" : "سُحبت الصلاحية من ") + u["name"].str + ".")
        } catch { Toasts.shared.error(error) }
    }
}
