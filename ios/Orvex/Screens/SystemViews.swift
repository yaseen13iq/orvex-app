import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - الملفات
struct FilesView: View {
    @EnvironmentObject var session: Session
    @StateObject private var r = Remote("/files")
    @StateObject private var up = Uploader()
    @State private var kind = "all"
    @State private var importing = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var del: JSON?
    let kinds: [(String, String)] = [("all", "الكل"), ("image", "الصور"), ("video", "الفيديو"), ("audio", "الصوت"), ("doc", "المستندات"), ("app", "التطبيقات"), ("other", "أخرى")]
    var items: [JSON] { r.data["items"].arr.filter { kind == "all" || $0["kind"].str == kind } }
    var body: some View {
        Page(title: "الملفات", intro: "ارفع الصور والملفات، وانسخ رابطها المباشر لاستخدامه في الموقع.", id: "files") {
            if r.error != nil && !r.loaded {
                EmptyState(icon: "externaldrive.badge.xmark", title: "مخزن الملفات غير جاهز", sub: r.error)
            } else if !r.loaded { LoadingView() } else {
                let u = r.data["usage"], total = u["total"].double ?? 0, quota = max(1, u["quota"].double ?? 1)
                Spacer().frame(height: 6)
                Card(padded: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(Fmt.bytes(total)).font(.num(24)).foregroundStyle(C.ink)
                            Text("مستخدَم من \(Fmt.bytes(quota))").font(.ox(13)).foregroundStyle(C.mute)
                            Spacer()
                        }
                        ProgressView(value: min(1, total / quota)).tint(total / quota > 0.85 ? C.bad : C.ok)
                        Text("المتبقي: \(Fmt.bytes(u["free"].double ?? max(0, quota - total)))").font(.ox(12.5)).foregroundStyle(C.mute)
                    }
                }
                if session.can("files.upload") {
                    Spacer().frame(height: 12)
                    HStack(spacing: 10) {
                        uploadButton("من الملفات", "folder.badge.plus") { importing = true }
                        uploadButton("من الصور", "photo.badge.plus") { showPhotos = true }
                    }.padding(.horizontal, 16)
                    if !up.jobs.isEmpty {
                        SectionTitle("الرفع")
                        Card { ForEach(up.jobs) { j in UploadRow(j: j) } }
                    }
                }
                SectionTitle("الملفات", trailing: Fmt.n(items.count))
                Chips(options: kinds, selection: $kind).padding(.bottom, 10)
                Card {
                    if items.isEmpty { Text("لا توجد ملفات.").font(.ox(14)).foregroundStyle(C.mute).padding(16) }
                    ForEach(Array(items.enumerated()), id: \.offset) { _, f in FileRow(f: f) { del = f } }
                }
            }
        }
        .task { up.onDone = { _ in Task { await r.load() } }; await r.load() }
        .refreshable { await r.load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { res in
            if case .success(let urls) = res { for u in urls { Task { await up.upload(url: u) } } }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 10, matching: .any(of: [.images, .videos]))
        .onChange(of: photos) { _, list in
            for it in list {
                Task {
                    if let d = try? await it.loadTransferable(type: Data.self) {
                        let ut = it.supportedContentTypes.first ?? .jpeg
                        await up.upload(data: d, name: "صورة-\(Int(Date().timeIntervalSince1970)).\(ut.preferredFilenameExtension ?? "jpg")", type: ut.preferredMIMEType ?? "image/jpeg")
                    }
                }
            }
            photos = []
        }
        .confirmationDialog("حذف «\(del?["name"].str ?? "")»؟", isPresented: Binding(get: { del != nil }, set: { if !$0 { del = nil } }), titleVisibility: .visible) {
            Button("حذف نهائيًا", role: .destructive) { if let f = del { Task { await remove(f) } } }
        } message: { Text("سيتوقف رابط الملف عن العمل.") }
    }
    func uploadButton(_ t: String, _ i: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Label(t, systemImage: i).font(.ox(14.5, .medium)).foregroundStyle(C.ink).frame(maxWidth: .infinity).frame(height: 48).background(C.card, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("upload-" + t)
    }
    func remove(_ f: JSON) async {
        do { try await API.shared.post("/files/\(f["id"].str)/delete"); Toasts.shared.show("حُذف الملف."); await r.load() } catch { Toasts.shared.error(error) }
    }
}

struct UploadRow: View {
    let j: Uploader.Job
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(j.name).font(.ox(14, .medium)).foregroundStyle(C.ink).lineLimit(1)
                Spacer()
                Text(j.error != nil ? "تعذّر" : j.done ? "اكتمل" : Fmt.percent(j.progress)).font(.ox(13, .semibold)).foregroundStyle(j.error != nil ? C.bad : j.done ? C.ok : C.ink)
            }
            ProgressView(value: j.progress).tint(j.error != nil ? C.bad : C.ok)
            if let e = j.error { Text(e).font(.ox(12)).foregroundStyle(C.bad) }
            if j.done, !j.file["url"].str.isEmpty {
                Button { UIPasteboard.general.string = j.file["url"].str; Toasts.shared.show("نُسخ رابط الملف.") } label: { Label("نسخ الرابط", systemImage: "link").font(.ox(13)) }.buttonStyle(.plain).foregroundStyle(C.info)
            }
        }.padding(14)
    }
}

struct FileRow: View {
    let f: JSON
    var onDelete: () -> Void
    @EnvironmentObject var session: Session
    var icon: String { ["image": "photo", "video": "film", "audio": "waveform", "doc": "doc.text", "app": "app.badge"][f["kind"].str] ?? "doc" }
    var body: some View {
        HStack(spacing: 12) {
            if f["kind"].str == "image", let u = URL(string: f["url"].str) {
                AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { C.fill }
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(C.ink2).frame(width: 44, height: 44).background(C.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(f["name"].str).font(.ox(14.5, .medium)).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                Text("\u{200F}\(Fmt.bytes(f["size"].double ?? 0)) · \(Fmt.ago(f["at"].date))").font(.ox(12)).foregroundStyle(C.mute)
            }
            Spacer(minLength: 0)
            Menu {
                Button { UIPasteboard.general.string = f["url"].str; Toasts.shared.show("نُسخ رابط الملف.") } label: { Label("نسخ الرابط", systemImage: "link") }
                if let u = URL(string: f["url"].str) { ShareLink(item: u) { Label("مشاركة", systemImage: "square.and.arrow.up") } }
                if session.can("files.delete") { Divider(); Button(role: .destructive, action: onDelete) { Label("حذف", systemImage: "trash") } }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundStyle(C.mute).frame(width: 36, height: 36) }
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
}

// MARK: - التحكم بالتطبيق
struct AppControlView: View {
    @ObservedObject var store = ConfigStore.shared
    @State private var askStop = false
    var app: JSON { store.v(P("app")) }
    func put(_ k: String, _ v: JSON) {
        var a = app.isObject ? app : ["enabled": true, "message": "", "display": [:]]
        a[k] = v; store.set(P("app"), a)
    }
    var body: some View {
        let on = app["enabled"].bool ?? true
        Page(title: "التحكم بالتطبيق", intro: "أوقف التطبيق لكل المشرفين عند الحاجة، وحدّد مظهره الافتراضي. أنت لا تتأثر بالإيقاف.", id: "app-control") {
            SectionTitle("التشغيل")
            Card {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "pause.circle.fill").font(.system(size: 28)).foregroundStyle(on ? C.ok : C.bad)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(on ? "التطبيق يعمل للمشرفين" : "التطبيق متوقف للمشرفين").font(.ox(16, .semibold)).foregroundStyle(C.ink)
                        Text("يُطبَّق بعد الضغط على «حفظ»").font(.ox(12.5)).foregroundStyle(C.mute)
                    }
                    Spacer()
                }.padding(14)
                ActionRow(title: on ? "إيقاف التطبيق للمشرفين" : "تشغيل التطبيق", icon: on ? "stop.circle" : "play.circle", tone: on ? "bad" : "ok") { if on { askStop = true } else { put("enabled", true) } }
                TextBlock(title: "الرسالة التي تظهر لهم أثناء الإيقاف", text: Binding(get: { app["message"].text }, set: { put("message", .string($0)) }), multiline: true)
            }
            SectionTitle("المظهر الافتراضي للمشرفين")
            Card {
                ChoiceRow(title: "الوضع", options: [("system", "حسب إعداد الجهاز"), ("light", "فاتح"), ("dark", "داكن")],
                          selection: Binding(get: { app["display"]["scheme"].string ?? "system" }, set: { var d = app["display"]; if !d.isObject { d = [:] }; d["scheme"] = .string($0); put("display", d) }))
            }
            SectionFooter("يُطبَّق على المشرفين الذين لا يملكون صلاحية «تغيير مظهر التطبيق لنفسه».")
        }
        .confirmationDialog("إيقاف التطبيق لكل المشرفين؟", isPresented: $askStop, titleVisibility: .visible) {
            Button("إيقاف", role: .destructive) { put("enabled", false) }
        } message: { Text("اضغط «حفظ» بعدها لتطبيق الإيقاف. يمكنك إعادة تشغيله في أي وقت.") }
    }
}

// MARK: - حالة النظام
struct SystemView: View {
    @EnvironmentObject var session: Session
    @StateObject private var r = Remote("/system?bots=1")
    @StateObject private var errs = Remote("/errors")
    @State private var share: ShareItem?
    var body: some View {
        let d = r.data
        Page(title: "حالة النظام", intro: "الخدمات التي يعتمد عليها الموقع وحالتها الآن.", id: "system") {
            RemoteBody(r: r) {
                VStack(spacing: 0) {
                    SectionTitle("الخدمات")
                    Card {
                        InfoRow(title: "تخزين الإعدادات (KV)", value: d["kv"].isTrue ? "يعمل" : "لا يستجيب", tone: d["kv"].isTrue ? "ok" : "bad")
                        InfoRow(title: "قاعدة البيانات (D1)", value: d["d1"].isTrue ? "تعمل" : "لا تستجيب", tone: d["d1"].isTrue ? "ok" : "bad")
                        InfoRow(title: "المهمة المجدولة (Cron)", value: session.status["cron"].date.map { "آخر تشغيل " + Fmt.ago($0) } ?? "غير مفعّلة", tone: session.status["cron"].isNull ? "warn" : "ok")
                        InfoRow(title: "بوت التذكير", value: d["bots"]["notify"].isNull ? "—" : d["bots"]["notify"]["ok"].isTrue ? "مربوط" : "غير مربوط", tone: d["bots"]["notify"]["ok"].isTrue ? "ok" : "warn")
                    }
                    if session.status["cron"].isNull {
                        Spacer().frame(height: 10)
                        Note(text: "المهمة المجدولة غير مفعّلة، لذلك لن يعمل الفتح التلقائي ولا الإرسال في الخلفية. فعّلها من إعدادات الـWorker في Cloudflare من قسم Trigger Events.", tone: "warn", icon: "exclamationmark.triangle.fill")
                    }
                    SectionTitle("الموقع")
                    Card {
                        InfoRow(title: "إصدار الموقع", value: d["version"].str)
                        InfoRow(title: "رقم البناء", value: d["build"].str)
                        InfoRow(title: "آخر تعديل", value: Fmt.ago(d["updatedAt"].date))
                        InfoRow(title: "النسخ المحفوظة", value: Fmt.n(d["versions"]))
                    }
                    if session.isOwner {
                        SectionTitle("الصيانة")
                        Card {
                            ActionRow(title: "تنزيل نسخة احتياطية", icon: "arrow.down.doc") { do { share = ShareItem(url: try await API.shared.download(API.shared.url("/system/backup"))) } catch { Toasts.shared.error(error) } }
                            ActionRow(title: "إعادة ربط بوت التذكير", icon: "link") { do { try await API.shared.post("/system/webhooks"); Toasts.shared.show("أُعيد ربط بوت التذكير."); await r.load() } catch { Toasts.shared.error(error) } }
                        }
                        SectionFooter("يحتفظ الخادم أيضًا بنسخة احتياطية يومية تلقائيًا.")
                    }
                    SectionTitle("آخر الأخطاء في الموقع")
                    Card {
                        if errs.data["items"].arr.isEmpty { Text("لا توجد أخطاء.").font(.ox(14)).foregroundStyle(C.mute).padding(16) }
                        ForEach(Array(errs.data["items"].arr.prefix(15).enumerated()), id: \.offset) { _, e in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(e["msg"].str).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(C.ink2).lineLimit(3).environment(\.layoutDirection, .leftToRight)
                                Text("\u{200F}\(e["path"].str) · \(Fmt.ago(e["at"].date))").font(.ox(11.5)).foregroundStyle(C.mute)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                }
            }
        }
        .task { await r.load(); await errs.load(); await session.refreshStatus() }
        .refreshable { await r.load(); await errs.load() }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]) }
    }
}
