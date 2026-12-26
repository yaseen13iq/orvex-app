import SwiftUI
import Compression
import UniformTypeIdentifiers

// MARK: - تنزيل ملف التحديث داخل التطبيق
@MainActor
final class UpdateDownloader: NSObject, ObservableObject {
    enum State: Equatable { case idle, loading(Double), ready(URL), failed(String) }
    static let shared = UpdateDownloader()
    @Published var state: State = .idle
    @Published var got: Double = 0
    @Published var total: Double = 0
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private(set) var key = ""
    private var name = "ORVEX.ipa"
    private var expected: Double = 0

    /// إذا سبق تنزيل هذا البناء يُستخدم الملف نفسه
    func prepare(_ u: JSON) {
        let k = "\(u["build"].int ?? 0)|\(u["url"].str)"
        if k == key { if case .ready(let f) = state, !FileManager.default.fileExists(atPath: f.path) { state = .idle }; return }
        task?.cancel(); task = nil
        key = k; got = 0; total = 0; expected = u["size"].double ?? 0
        name = "ORVEX-\(u["version"].str.isEmpty ? "update" : u["version"].str).ipa"
        state = .idle
    }
    func start(_ u: JSON) {
        prepare(u)
        if case .loading = state { return }
        guard let url = URL(string: u["url"].str) else { state = .failed("رابط التحديث غير صالح."); return }
        var r = URLRequest(url: url); r.timeoutInterval = 60
        if session == nil {
            let c = URLSessionConfiguration.default; c.waitsForConnectivity = true; c.timeoutIntervalForResource = 3600
            session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        }
        got = 0; total = expected; state = .loading(0)
        task = session?.downloadTask(with: r); task?.resume()
    }
    func cancel() { task?.cancel(); task = nil; state = .idle }
    fileprivate func progress(_ g: Double, _ t: Double) {
        guard case .loading = state else { return }
        got = g; if t > 0 { total = t }
        state = .loading(total > 0 ? min(1, g / total) : 0)
    }
    fileprivate func done(_ f: URL?, _ err: String?) {
        task = nil
        if let f { state = .ready(f); Haptics.notify(.success) } else if let err { state = .failed(err); Haptics.notify(.error) } else { state = .idle }
    }
    fileprivate var fileName: String { name }
}
extension UpdateDownloader: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData n: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite t: Int64) {
        Task { @MainActor in self.progress(Double(w), Double(t)) }
    }
    nonisolated func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo loc: URL) {
        // الملف المؤقت يُحذف بعد هذه الدالة مباشرة، لذلك يُنقل الآن
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let head = (try? FileHandle(forReadingFrom: loc)).flatMap { h -> Data? in defer { try? h.close() }; return try? h.read(upToCount: 2) }
        guard (200..<300).contains(code) else { Task { @MainActor in self.done(nil, code == 404 ? "ملف التحديث غير موجود. اطلب من المسؤول رفعه مجددًا." : "تعذّر تنزيل الملف (\(code)).") }; return }
        guard head == Data([0x50, 0x4B]) else { Task { @MainActor in self.done(nil, "الرابط لا يوصل إلى ملف IPA مباشرة.") }; return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("updates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(UUID().uuidString)
        do { try FileManager.default.moveItem(at: loc, to: tmp) } catch { Task { @MainActor in self.done(nil, "لا توجد مساحة كافية لحفظ الملف.") }; return }
        Task { @MainActor in
            let dest = dir.appendingPathComponent(self.fileName)
            try? FileManager.default.removeItem(at: dest)
            do { try FileManager.default.moveItem(at: tmp, to: dest); self.done(dest, nil) } catch { self.done(nil, "تعذّر حفظ الملف على الجهاز.") }
        }
    }
    nonisolated func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let e = error as NSError?, e.code != NSURLErrorCancelled else { return }
        Task { @MainActor in self.done(nil, "انقطع التنزيل. تحقّق من الإنترنت ثم أعد المحاولة.") }
    }
}

/// حفظ الملف في تطبيق «الملفات»
struct FileExporter: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController { UIDocumentPickerViewController(forExporting: [url], asCopy: true) }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
}

// MARK: - بطاقة التحديث الجديد
struct UpdateSheet: View {
    let update: JSON
    /// المسؤول يعاين البطاقة قبل النشر
    var preview = false
    @ObservedObject private var dl = UpdateDownloader.shared
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @State private var share: ShareItem?
    @State private var export: ShareItem?
    /// التحديث الإلزامي لا يوقف المسؤول الرئيسي عن العمل
    var must: Bool { update["mandatory"].isTrue && (preview || !Session.shared.isOwner) }
    func postpone() { if !preview { Session.shared.skipUpdate(update) }; dismiss() }
    var notes: [String] {
        (update["notes"].isArray ? update["notes"].arr.map(\.str) : update["notes"].str.split(separator: "\n").map(String.init))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-•·* ").union(.whitespaces)) }.filter { !$0.isEmpty }
    }
    var step: Int { switch dl.state { case .ready: return 2; default: return 1 } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if must { Note(text: "هذا التحديث إلزامي. ثبّته لتتابع استخدام التطبيق.", tone: "warn", icon: "exclamationmark.triangle.fill").padding(.top, 18) }
                    if !notes.isEmpty {
                        SectionTitle("ما الجديد")
                        Card(padded: true) {
                            VStack(alignment: .leading, spacing: 13) {
                                ForEach(notes.indices, id: \.self) { i in
                                    HStack(alignment: .firstTextBaseline, spacing: 11) {
                                        Circle().fill(C.ink).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                                        Text(notes[i]).font(.ox(15)).foregroundStyle(C.ink).lineSpacing(3)
                                    }
                                }
                            }
                        }
                    }
                    SectionTitle("طريقة التثبيت")
                    Card(padded: true) {
                        VStack(alignment: .leading, spacing: 16) {
                            stepRow(1, "تنزيل الملف", "يُنزَّل داخل التطبيق، ولا تحتاج إلى متصفح.")
                            stepRow(2, "فتحه في تطبيق التوقيع", "التطبيق الذي ثبّتَّ به أورفيكس أول مرة.")
                            stepRow(3, "التوقيع والتثبيت", "يُثبَّت فوق النسخة الحالية، ويبقى حسابك مفتوحًا.")
                        }
                    }
                }
                .padding(.top, 34).padding(.bottom, 24)
            }
            actions
        }
        .background(C.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .presentationDetents([.large]).presentationDragIndicator(must ? .hidden : .visible)
        .overlay(alignment: .topLeading) {
            if preview {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(C.ink).frame(width: 34, height: 34).background(C.fill, in: Circle()) }
                    .buttonStyle(.plain).padding(16).accessibilityLabel("إغلاق المعاينة").accessibilityIdentifier("closePreview")
            }
        }
        .onAppear { dl.prepare(update) }
        .sheet(item: $share) { s in ShareSheet(items: [s.url]).presentationDetents([.medium, .large]) }
        .sheet(item: $export) { s in FileExporter(url: s.url).ignoresSafeArea() }
    }

    var header: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x0B0C0E)).frame(width: 92, height: 92)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(C.line))
                OrvexSymbol(size: 50, color: .white)
            }
            Text("يتوفّر تحديث جديد").font(.ox(23, .bold)).foregroundStyle(C.ink).padding(.top, 18)
            HStack(spacing: 10) {
                Text(Bundle.main.version).font(.num(15, .medium)).foregroundStyle(C.mute)
                Image(systemName: "arrow.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(C.mute)
                Text(update["version"].str).font(.num(17)).foregroundStyle(C.ink)
            }.padding(.top, 8).accessibilityElement(children: .ignore).accessibilityLabel("من \(Bundle.main.version) إلى \(update["version"].str)")
            if let s = meta { Text(s).font(.ox(12.5)).foregroundStyle(C.mute).padding(.top, 6) }
        }.frame(maxWidth: .infinity)
    }
    var meta: String? {
        var p: [String] = []
        if let b = update["size"].double, b > 0 { p.append(Fmt.bytes(b)) }
        if let d = update["at"].date { p.append("نُشر " + Fmt.ago(d)) }
        return p.isEmpty ? nil : p.joined(separator: "، ")
    }
    func stepRow(_ n: Int, _ t: String, _ s: String) -> some View {
        let done = n < step, cur = n == step
        return HStack(alignment: .top, spacing: 13) {
            ZStack {
                Circle().fill(done ? C.ok : cur ? C.primary : C.fill).frame(width: 28, height: 28)
                if done { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                else { Text(Fmt.n(n)).font(.num(13, .semibold)).foregroundStyle(cur ? C.onPrimary : C.mute) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.ox(15, .semibold)).foregroundStyle(C.ink)
                Text(s).font(.ox(12.5)).foregroundStyle(C.mute).lineSpacing(1)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder var actions: some View {
        VStack(spacing: 6) {
            switch dl.state {
            case .idle:
                PrimaryButton(title: "تنزيل التحديث", icon: "arrow.down.circle.fill") { dl.start(update) }.accessibilityIdentifier("downloadUpdate")
                later
            case .loading(let p):
                VStack(spacing: 9) {
                    HStack {
                        Text("جارٍ التنزيل").font(.ox(14.5, .semibold)).foregroundStyle(C.ink)
                        Spacer()
                        Text(dl.total > 0 ? Fmt.percent(p) + "، " + Fmt.bytes(dl.got) + " من " + Fmt.bytes(dl.total) : Fmt.bytes(dl.got)).font(.ox(13)).foregroundStyle(C.mute).contentTransition(.numericText())
                    }
                    if dl.total > 0 { ProgressView(value: p).tint(C.ok) } else { ProgressView().progressViewStyle(.linear) }
                }.padding(.horizontal, 22).padding(.top, 6).accessibilityIdentifier("updateProgress")
                Button("إلغاء التنزيل") { dl.cancel() }.font(.ox(15)).foregroundStyle(C.mute).frame(height: 40)
            case .ready(let f):
                PrimaryButton(title: "فتح في تطبيق التوقيع", icon: "square.and.arrow.up") { share = ShareItem(url: f) }.accessibilityIdentifier("openUpdate")
                HStack(spacing: 26) {
                    Button("حفظ في الملفات") { export = ShareItem(url: f) }.font(.ox(15)).foregroundStyle(C.info).accessibilityIdentifier("saveUpdate")
                    if !must { Button("إغلاق") { dismiss() }.font(.ox(15)).foregroundStyle(C.mute) }
                }.frame(height: 40)
            case .failed(let e):
                Label(e, systemImage: "exclamationmark.circle.fill").font(.ox(13.5)).foregroundStyle(C.bad).multilineTextAlignment(.center).padding(.horizontal, 20).padding(.bottom, 4)
                PrimaryButton(title: "إعادة المحاولة", icon: "arrow.clockwise") { dl.start(update) }.accessibilityIdentifier("downloadUpdate")
                HStack(spacing: 26) {
                    if let u = URL(string: update["url"].str) { Button("فتح الرابط في Safari") { openURL(u) }.font(.ox(15)).foregroundStyle(C.info) }
                    if !must { Button("لاحقًا") { postpone() }.font(.ox(15)).foregroundStyle(C.mute).accessibilityIdentifier("laterBtn") }
                }.frame(height: 40)
            }
        }
        .padding(.top, 14).padding(.bottom, 10)
        .background(C.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(C.line).frame(height: 1) }
        .animation(.snappy, value: step)
    }
    @ViewBuilder var later: some View {
        if must { Spacer().frame(height: 6) }
        else {
            Button("لاحقًا") { postpone() }.font(.ox(15)).foregroundStyle(C.mute).frame(height: 40).accessibilityIdentifier("laterBtn")
        }
    }
}

// MARK: - قراءة الإصدار من داخل ملف IPA
enum IPAInfo {
    static func read(_ url: URL) -> (version: String, build: Int)? {
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd(), size > 22 else { return nil }
        func data(_ off: UInt64, _ n: Int) -> [UInt8]? { guard n >= 0, off < size, (try? h.seek(toOffset: off)) != nil, let d = try? h.read(upToCount: n) else { return nil }; return [UInt8](d) }
        func u16(_ b: [UInt8], _ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ b: [UInt8], _ i: Int) -> Int { u16(b, i) | u16(b, i + 2) << 16 }
        let tl = Int(min(size, 66_000))
        guard let tail = data(size - UInt64(tl), tl) else { return nil }
        var e = tail.count - 22
        while e >= 0, u32(tail, e) != 0x06054b50 { e -= 1 }
        guard e >= 0, let cd = data(UInt64(u32(tail, e + 16)), u32(tail, e + 12)) else { return nil }
        var p = 0
        while p + 46 <= cd.count, u32(cd, p) == 0x02014b50 {
            let nl = u16(cd, p + 28), xl = u16(cd, p + 30), cl = u16(cd, p + 32)
            guard p + 46 + nl <= cd.count else { return nil }
            let name = String(decoding: cd[(p + 46)..<(p + 46 + nl)], as: UTF8.self), parts = name.split(separator: "/")
            if parts.count == 3, parts[0] == "Payload", parts[1].hasSuffix(".app"), parts[2] == "Info.plist" {
                let m = u16(cd, p + 10), cs = u32(cd, p + 20), us = u32(cd, p + 24), lo = UInt64(u32(cd, p + 42))
                guard us > 0, us < 4_000_000, let lh = data(lo, 30), let raw = data(lo + 30 + UInt64(u16(lh, 26) + u16(lh, 28)), cs) else { return nil }
                return plist(m == 8 ? inflate(raw, us) : raw)
            }
            p += 46 + nl + xl + cl
        }
        return nil
    }
    private static func inflate(_ src: [UInt8], _ n: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n)
        let c = compression_decode_buffer(&out, n, src, src.count, nil, COMPRESSION_ZLIB)
        return Array(out.prefix(c))
    }
    private static func plist(_ b: [UInt8]) -> (version: String, build: Int)? {
        guard let d = try? PropertyListSerialization.propertyList(from: Data(b), format: nil) as? [String: Any], let v = d["CFBundleShortVersionString"] as? String, let n = Int((d["CFBundleVersion"] as? String) ?? "") else { return nil }
        return (v, n)
    }
}

// MARK: - نشر التحديثات (للمسؤول)
struct AppUpdatesView: View {
    @EnvironmentObject var session: Session
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var files = Remote("/files?kind=app")
    @StateObject private var installs = Remote("/app/installs")
    @StateObject private var up = Uploader()
    @State private var source = "file"
    @State private var fileId = ""
    @State private var link = ""
    @State private var version = ""
    @State private var build = ""
    @State private var auto = false
    @State private var notes = ""
    @State private var mandatory = false
    @State private var importing = false
    @State private var askClear = false
    @State private var preview: UpdateItem?
    @State private var size: Double = 0
    var current: JSON { store.v(P("app", "update")) }
    var published: Bool { (current["build"].int ?? 0) > 0 }
    var apps: [JSON] { files.data["items"].arr.filter { $0["name"].str.lowercased().hasSuffix(".ipa") } }
    var linkOK: Bool { link.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("https://") }
    var ready: Bool { (source == "file" ? !fileId.isEmpty : linkOK) && !version.isEmpty && (Int(build) ?? 0) > 0 }
    var draft: JSON { ["version": .string(version), "build": .number(Double(Int(build) ?? 0)), "notes": .string(notes), "mandatory": .bool(mandatory), "url": .string(source == "file" ? apps.first { $0["id"].str == fileId }?["url"].str ?? "" : link), "size": .number(size)] }

    var body: some View {
        Page(title: "تحديثات التطبيق", intro: "انشر نسخة جديدة، فتظهر للمشرفين بطاقة التحديث وينزّلون الملف من داخل التطبيق.", id: "app-updates") {
            SectionTitle("المنشور الآن")
            Card {
                if published {
                    InfoRow(title: "الإصدار", value: "\(current["version"].str) (بناء \(Fmt.n(current["build"])))", tone: "ok")
                    InfoRow(title: "نشره", value: "\(current["by"].str)، \(Fmt.ago(current["at"].date))")
                    ActionRow(title: "عرض البطاقة كما تظهر لهم", icon: "eye") { preview = UpdateItem(u: current) }
                    ActionRow(title: "سحب التحديث", icon: "xmark.circle", tone: "bad") { askClear = true }
                } else {
                    InfoRow(title: "نسختك الحالية", value: "\(Bundle.main.version) (بناء \(Fmt.n(Bundle.main.build)))")
                    InfoRow(title: "تحديث منشور", value: "لا يوجد")
                }
            }
            SectionTitle("نشر نسخة جديدة")
            Picker("", selection: $source) { Text("رفع الملف").tag("file"); Text("رابط مباشر").tag("link") }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 10).accessibilityIdentifier("updSource")
            Card {
                if source == "file" {
                    ActionRow(title: "اختيار ملف IPA ورفعه", icon: "square.and.arrow.up") { importing = true }
                    ForEach(up.jobs) { j in UploadRow(j: j) }
                    if !apps.isEmpty { ChoiceRow(title: "الملف", options: [("", "اختر ملفًا")] + apps.map { ($0["id"].str, $0["name"].str) }, selection: $fileId) }
                } else {
                    TextBlock(title: "الرابط المباشر لملف IPA", placeholder: "https://", text: $link, ltr: true, keyboard: .URL)
                }
            }
            if source == "file", files.error != nil { SectionFooter("مخزن الملفات غير مفعّل في الموقع. استخدم «رابط مباشر» بدلًا منه.") }
            else if source == "link" { SectionFooter("الرابط يجب أن يبدأ بـ https وأن يبدأ التنزيل عند فتحه مباشرة.") }
            Spacer().frame(height: 12)
            Card {
                TextBlock(title: "رقم الإصدار", placeholder: "2.2.0", text: $version, ltr: true, keyboard: .numbersAndPunctuation)
                TextBlock(title: "رقم البناء", placeholder: String(Bundle.main.build + 1), text: $build, ltr: true, keyboard: .numberPad)
                TextBlock(title: "ما الجديد (كل ميزة في سطر)", text: $notes, multiline: true)
                ToggleRow(title: "تحديث إلزامي", sub: "لا يستطيع المشرف متابعة العمل قبل التحديث", isOn: $mandatory)
            }
            SectionFooter(auto ? "قُرئ رقم الإصدار والبناء من الملف نفسه." : "يجب أن يكون رقم البناء أكبر من المثبّت لدى المشرفين حتى تظهر البطاقة.")
            Spacer().frame(height: 16)
            PrimaryButton(title: "نشر التحديث", icon: "paperplane.fill", disabled: !ready) { await publish() }
            if ready { Button { preview = UpdateItem(u: draft) } label: { Text("معاينة البطاقة قبل النشر").font(.ox(14.5, .medium)).foregroundStyle(C.info).frame(maxWidth: .infinity).frame(height: 46) }.buttonStyle(.plain) }

            let list = installs.data["items"].arr
            if !list.isEmpty {
                SectionTitle("من حدّث التطبيق؟")
                Card {
                    ForEach(Array(list.enumerated()), id: \.offset) { _, x in
                        let b = x["build"].int ?? 0, target = max(current["build"].int ?? 0, 0)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x["name"].str).font(.ox(15, .medium)).foregroundStyle(C.ink)
                                Text(x["version"].str.isEmpty ? "لم يفتح التطبيق بعد" : "\u{200F}\(x["version"].str)\(b > 0 ? " (بناء \(Fmt.n(b)))" : "")، \(Fmt.ago(x["seen"].date))").font(.ox(12.5)).foregroundStyle(C.mute)
                            }
                            Spacer()
                            if !x["version"].str.isEmpty, target > 0 { Pill(text: b >= target ? "محدّث" : "لم يحدّث", tone: b >= target ? "ok" : "warn") }
                        }.padding(.horizontal, 14).padding(.vertical, 11)
                    }
                }
            }
        }
        .task {
            up.onDone = { f in Task { await files.load(); fileId = f["id"].str; size = f["size"].double ?? size } }
            await store.load(); await files.load(); await installs.load()
        }
        .refreshable { await store.load(force: true); await files.load(); await installs.load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .item, .item]) { res in
            guard case .success(let u) = res else { return }
            if u.pathExtension.lowercased() != "ipa" { Toasts.shared.show("اختر ملفًا بصيغة IPA.", "warn"); return }
            if let i = IPAInfo.read(u) { version = i.version; build = String(i.build); auto = true } else { auto = false }
            Task { await up.upload(url: u) }
        }
        .sheet(item: $preview) { it in UpdateSheet(update: it.u, preview: true) }
        .confirmationDialog("سحب التحديث المنشور؟", isPresented: $askClear, titleVisibility: .visible) { Button("سحب", role: .destructive) { Task { await clear() } } } message: { Text("تختفي البطاقة عن المشرفين الذين لم يحدّثوا بعد.") }
    }
    func publish() async {
        var b: JSON = ["version": .string(version.trimmingCharacters(in: .whitespaces)), "build": .number(Double(Int(build) ?? 0)), "notes": .string(notes), "mandatory": .bool(mandatory)]
        if source == "file" { b["fileId"] = .string(fileId) } else { b["url"] = .string(link.trimmingCharacters(in: .whitespaces)); b["size"] = .number(0) }
        do {
            try await API.shared.post("/app/update", b)
            Toasts.shared.show("نُشر التحديث وأُرسل إشعار للفريق.")
            session.skipUpdate(b) // الناشر لديه الملف، فلا تظهر له البطاقة تلقائيًا
            await store.load(force: true); await session.refreshBoot(); await installs.load()
        } catch { Toasts.shared.error(error) }
    }
    func clear() async {
        do { try await API.shared.post("/app/update/clear"); Toasts.shared.show("سُحب التحديث."); await store.load(force: true); await session.refreshBoot() } catch { Toasts.shared.error(error) }
    }
}
