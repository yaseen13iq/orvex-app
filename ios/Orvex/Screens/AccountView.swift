import SwiftUI

// MARK: - تبويب «الحساب»
struct AccountView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var prefs = Prefs.shared
    @State private var askLogout = false
    var body: some View {
        Page(title: "الحساب", id: "account") {
            Card {
                HStack(spacing: 14) {
                    Text(String(session.name.prefix(1)).uppercased()).font(.ox(24, .bold)).foregroundStyle(C.onPrimary).frame(width: 58, height: 58).background(C.primary, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(session.name).font(.ox(19, .bold)).foregroundStyle(C.ink)
                        Text("@" + session.me["username"].str).font(.ox(13.5)).foregroundStyle(C.mute)
                    }
                    Spacer()
                    Pill(text: session.isOwner ? "المسؤول الرئيسي" : "مشرف", tone: session.isOwner ? "info" : "mute")
                }.padding(16)
            }
            Spacer().frame(height: 14)
            Card {
                NavRow(value: "inbox", title: "الإشعارات", sub: "تنبيهات الفريق والتحديثات", icon: "bell.fill", color: "red", pill: session.unread > 0 ? (Fmt.n(session.unread), "bad") : nil)
                updateRow
            }
            SectionTitle("هذا الجهاز")
            Card {
                NavRow(value: "display", title: "المظهر والأيقونة", sub: "الوضع الداكن، والأرقام، والاهتزاز", icon: "paintbrush.fill", color: "indigo", trailing: ["system": "تلقائي", "light": "فاتح", "dark": "داكن"][prefs.effectiveAppearance])
                NavRow(value: "security", title: "كلمة المرور والأجهزة", sub: "الأجهزة التي دخلت بحسابك", icon: "lock.fill", color: "green")
            }
            Spacer().frame(height: 14)
            Card { NavRow(value: "about", title: "حول التطبيق", icon: "info.circle.fill", color: "blue", trailing: Bundle.main.version) }
            Spacer().frame(height: 14)
            Card { ActionRow(title: "تسجيل الخروج", icon: "rectangle.portrait.and.arrow.right", tone: "bad") { askLogout = true } }
        }
        .refreshable { await session.refreshBoot() }
        .confirmationDialog("تسجيل الخروج من التطبيق؟", isPresented: $askLogout, titleVisibility: .visible) {
            Button("تسجيل الخروج", role: .destructive) { Task { await session.logout() } }
        }
    }
    @State private var checking = false
    var updateRow: some View {
        let u = session.availableUpdate
        return Button {
            guard !checking else { return }
            checking = true
            Task {
                if let n = await session.checkForUpdate() { session.pendingUpdate = n } else { Toasts.shared.show("أنت تستخدم أحدث نسخة من التطبيق.") }
                checking = false
            }
        } label: {
            HStack(spacing: 12) {
                IconTile(icon: "arrow.down.app.fill", color: "graphite")
                VStack(alignment: .leading, spacing: 2) {
                    Text("تحديث التطبيق").font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                    Text(u == nil ? "نسختك \(Bundle.main.version)، اضغط للتحقق" : "يتوفّر الإصدار \(u!["version"].str)، ونسختك \(Bundle.main.version)").font(.ox(12.5)).foregroundStyle(C.mute)
                }
                Spacer(minLength: 8)
                if checking { ProgressView() } else if u != nil { Pill(text: "جديد", tone: "ok") }
            }.padding(.horizontal, 14).padding(.vertical, 11).frame(minHeight: 56).contentShape(Rectangle())
        }.buttonStyle(RowPress()).accessibilityIdentifier("checkUpdate")
    }
}

// MARK: - المظهر والأيقونة
struct DisplayView: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var icon = UIApplication.shared.alternateIconName ?? "AppIcon"
    static let icons: [(String, String)] = [("AppIcon", "الافتراضية"), ("IconObsidian", "أسود"), ("IconWhite", "أبيض"), ("IconSilver", "فضي"), ("IconSteel", "رمادي"), ("IconClassic", "كلاسيكية"), ("IconMist", "ضبابية"), ("IconOutline", "خطوط"), ("IconBlueprint", "مخطط")]
    var body: some View {
        Page(title: "المظهر والأيقونة", intro: "تخص هذا الجهاز فقط.", id: "display") {
            SectionTitle("المظهر")
            if prefs.locked {
                Note(text: "حدّد المسؤول الرئيسي مظهر التطبيق، ولا يمكن تغييره من هنا.", tone: "info", icon: "lock.fill")
            } else {
                Picker("المظهر", selection: $prefs.appearance) { Text("تلقائي").tag("system"); Text("فاتح").tag("light"); Text("داكن").tag("dark") }
                    .pickerStyle(.segmented).padding(.horizontal, 16).accessibilityIdentifier("appearance")
            }
            Spacer().frame(height: 14)
            Card {
                ToggleRow(title: "الأرقام الإنجليزية (123)", sub: "عند الإيقاف تظهر الأرقام العربية (١٢٣)", isOn: $prefs.westernDigits)
                ToggleRow(title: "الاهتزاز عند اللمس", isOn: $prefs.haptics)
            }
            SectionTitle("أيقونة التطبيق")
            Card(padded: true) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 12)], spacing: 14) {
                    ForEach(DisplayView.icons.indices, id: \.self) { i in
                        let ic = DisplayView.icons[i], on = icon == ic.0
                        Button { setIcon(ic.0) } label: {
                            VStack(spacing: 6) {
                                Image(ic.0 + "Preview").resizable().scaledToFit().frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(on ? C.info : C.line, lineWidth: on ? 2.5 : 1))
                                Text(ic.1).font(.ox(11, on ? .semibold : .regular)).foregroundStyle(on ? C.ink : C.mute)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    func setIcon(_ name: String) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(name == "AppIcon" ? nil : name) { err in
            Task { @MainActor in if err == nil { icon = name } else { Toasts.shared.show("تعذّر تغيير الأيقونة.", "bad") } }
        }
    }
}

// MARK: - كلمة المرور والأجهزة
struct SecurityView: View {
    @StateObject private var ses = Remote("/me/sessions")
    @State private var cur = ""
    @State private var next = ""
    var body: some View {
        let list = ses.data["sessions"].arr
        Page(title: "كلمة المرور والأجهزة", id: "security") {
            SectionTitle("أجهزتك", trailing: list.isEmpty ? nil : Fmt.n(list.count))
            Card {
                if list.isEmpty { Text(ses.loaded ? "لا توجد أجهزة." : "جارٍ التحميل…").font(.ox(14)).foregroundStyle(C.mute).padding(16) }
                ForEach(Array(list.enumerated()), id: \.offset) { _, s in DeviceRow(s: s) }
                if list.count > 1 {
                    ActionRow(title: "تسجيل الخروج من الأجهزة الأخرى", icon: "iphone.slash", tone: "warn") {
                        do { try await API.shared.post("/me/sessions/revoke", ["all": true]); await ses.load(); Toasts.shared.show("سُجّل الخروج من الأجهزة الأخرى.") } catch { Toasts.shared.error(error) }
                    }
                }
            }
            SectionFooter("يبقى حسابك مفتوحًا على هاتفك ما دمت تستخدم التطبيق.")
            SectionTitle("تغيير كلمة المرور")
            Card {
                SecretBlock(title: "كلمة المرور الحالية", text: $cur, id: "pwCurrent")
                SecretBlock(title: "كلمة المرور الجديدة (8 أحرف على الأقل)", text: $next, id: "pwNext", isNew: true)
            }
            Spacer().frame(height: 14)
            PrimaryButton(title: "تغيير كلمة المرور", icon: "key.fill", disabled: cur.isEmpty || next.count < 8) { await changePw() }
            SectionFooter("عند تغييرها يُسجَّل الخروج من أجهزتك الأخرى.")
        }
        .task { await ses.load() }
        .refreshable { await ses.load() }
    }
    func changePw() async {
        do { try await API.shared.post("/me/password", ["current": .string(cur), "next": .string(next)]); cur = ""; next = ""; Toasts.shared.show("تغيّرت كلمة المرور."); await ses.load() }
        catch { Toasts.shared.error(error) }
    }
}

/// جهاز دخل بالحساب: اسمه ومكانه وآخر ظهور
struct DeviceRow: View {
    let s: JSON
    var body: some View {
        let app = s["client"].str == "app", name = s["dname"].str, ver = s["appv"].str.split(separator: "-").first.map(String.init) ?? ""
        HStack(spacing: 12) {
            Image(systemName: app ? "iphone" : "globe").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink2).frame(width: 34, height: 34).background(C.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? (app ? "التطبيق" : "لوحة التحكم في المتصفح") : name).font(.ox(15, .medium)).foregroundStyle(C.ink).lineLimit(1)
                Text([s["country"].str.isEmpty ? "" : countryName(s["country"].str), ver.isEmpty ? "" : "الإصدار " + ver, Fmt.ago(s["last_seen"].date)].filter { !$0.isEmpty }.joined(separator: "، ")).font(.ox(12.5)).foregroundStyle(C.mute).lineLimit(1)
            }
            Spacer(minLength: 6)
            if s["current"].isTrue { Pill(text: "هذا الجهاز", tone: "ok") }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }
}

// MARK: - حول التطبيق
struct AboutView: View {
    var body: some View {
        Page(title: "حول التطبيق", id: "about") {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(hex: 0x0B0C0E)).frame(width: 104, height: 104)
                    OrvexSymbol(size: 58, color: .white)
                }.padding(.top, 20)
                OrvexWordmark(height: 16)
                Text("POWERING POSSIBILITIES").font(.num(10, .medium)).tracking(3).foregroundStyle(C.mute)
            }.frame(maxWidth: .infinity)
            Spacer().frame(height: 22)
            Card {
                InfoRow(title: "الإصدار", value: "\(Bundle.main.version) (بناء \(Fmt.n(Bundle.main.build)))")
                InfoRow(title: "الخادم", value: API.shared.base.replacingOccurrences(of: "https://", with: ""))
            }
            VStack(spacing: 5) {
                Text("تصميم وتطوير ياسين محمد").font(.ox(15, .semibold)).foregroundStyle(C.ink)
                Text("ORVEX © " + String(Calendar(identifier: .gregorian).component(.year, from: Date()))).font(.num(11, .medium)).foregroundStyle(C.mute)
            }.frame(maxWidth: .infinity).padding(.top, 26)
        }
    }
}
