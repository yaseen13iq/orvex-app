import SwiftUI
import WebKit

/// معاينة حقيقية من الموقع نفسه، تتضمن التعديلات غير المحفوظة
@MainActor
final class PreviewModel: ObservableObject {
    @Published var html = ""
    @Published var loading = false
    @Published var error: String?
    private var task: Task<Void, Never>?

    func load(view: String, id: String = "", lang: String, theme: String, at: Double = 0, delay: Double = 0.4) {
        task?.cancel()
        task = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
            if Task.isCancelled { return }
            self?.loading = true
            let body: JSON = ["ops": ConfigStore.shared.opsJSON, "view": .string(view), "id": .string(id), "lang": .string(lang), "theme": .string(theme), "at": .number(at), "tz": .string(TimeZone.current.identifier)]
            do {
                let r = try await API.shared.post("/preview", body)
                if Task.isCancelled { return }
                self?.html = r["html"].str; self?.error = nil
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                self?.error = (error as? APIError)?.message ?? error.localizedDescription
            }
            self?.loading = false
        }
    }
}

/// متصفح صغير يعرض صفحة جاهزة. يحمّل النسخة الجديدة في الخلف ثم يبدّلها دون وميض.
struct WebBox: UIViewRepresentable {
    var html: String
    @Binding var height: CGFloat
    /// تعبير JavaScript يعيد ارتفاع المحتوى
    var measure = ""
    var zoom: CGFloat = 1
    var scroll = false
    /// ارتفاع الصفحة الكامل عندما يُعرض جزؤها الأعلى فقط (الباقي يُقصّ داخل الصندوق ولا يغطي ما تحته)
    var full: CGFloat? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.clipsToBounds = true
        box.isUserInteractionEnabled = scroll
        context.coordinator.attach(to: box)
        return box
    }
    func updateUIView(_ v: UIView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.show(html)
        context.coordinator.resize()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebBox
        private var front: WKWebView!, back: WKWebView!
        private var current = "", pending: WKNavigation?
        private var heights: [NSLayoutConstraint] = [], bottoms: [NSLayoutConstraint] = []
        init(_ p: WebBox) { parent = p }

        private func make() -> WKWebView {
            let cfg = WKWebViewConfiguration()
            cfg.allowsInlineMediaPlayback = true
            cfg.websiteDataStore = .nonPersistent()
            let w = WKWebView(frame: .zero, configuration: cfg)
            w.isOpaque = false; w.backgroundColor = .clear
            w.scrollView.backgroundColor = .clear
            w.scrollView.isScrollEnabled = parent.scroll
            w.scrollView.contentInsetAdjustmentBehavior = .never
            w.scrollView.showsVerticalScrollIndicator = false
            w.isUserInteractionEnabled = parent.scroll
            w.pageZoom = parent.zoom
            w.navigationDelegate = self
            w.alpha = 0
            return w
        }
        func attach(to box: UIView) {
            front = make(); back = make()
            for w in [back!, front!] {
                w.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(w)
                NSLayoutConstraint.activate([w.topAnchor.constraint(equalTo: box.topAnchor), w.leadingAnchor.constraint(equalTo: box.leadingAnchor), w.trailingAnchor.constraint(equalTo: box.trailingAnchor)])
                heights.append(w.heightAnchor.constraint(equalToConstant: 260)); bottoms.append(w.bottomAnchor.constraint(equalTo: box.bottomAnchor))
            }
            resize()
        }
        func resize() {
            if let f = parent.full {
                NSLayoutConstraint.deactivate(bottoms); for h in heights { h.constant = f }; NSLayoutConstraint.activate(heights)
            } else { NSLayoutConstraint.deactivate(heights); NSLayoutConstraint.activate(bottoms) }
        }
        func show(_ html: String) {
            guard !html.isEmpty, html != current else { return }
            current = html
            pending = back.loadHTMLString(html, baseURL: URL(string: API.shared.base))
        }
        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
            guard w === back, navigation === pending else { return }
            let y = front.scrollView.contentOffset
            swap(&front, &back)
            if parent.scroll, y.y > 0 { front.scrollView.setContentOffset(y, animated: false) }
            front.superview?.bringSubviewToFront(front)
            let old = back
            UIView.animate(withDuration: 0.22, animations: { self.front.alpha = 1 }, completion: { [weak self] _ in
                // قد تصل نسخة أحدث أثناء التبديل وتصبح هي الأمامية، فلا تُخفى
                if let old, old !== self?.front { old.alpha = 0 }
            })
            for d in [0.0, 0.5, 1.4] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.fit() } }
        }
        private func fit() {
            guard !parent.measure.isEmpty else { return }
            front.evaluateJavaScript("(function(){try{return " + parent.measure + "}catch(e){return 0}})()") { [weak self] r, _ in
                guard let self, let n = (r as? NSNumber)?.doubleValue, n > 20 else { return }
                let h = CGFloat(n) * self.parent.zoom
                if abs(h - self.parent.height) > 1 { withAnimation(.snappy(duration: 0.25)) { self.parent.height = h } }
            }
        }
        /// الروابط داخل المعاينة لا تنقل إلى صفحات أخرى
        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.navigationType == .other ? .allow : .cancel)
        }
    }
}

/// لغة المعاينة ومظهرها (مشتركان بين كل المعاينات)
struct PreviewControls: View {
    @AppStorage("orvex.pvLang") private var lang = "ar"
    @AppStorage("orvex.pvTheme") private var theme = "dark"
    var body: some View {
        HStack(spacing: 10) {
            Picker("لغة المعاينة", selection: $lang) { Text("عربي").tag("ar"); Text("كردي").tag("ku"); Text("English").tag("en") }
                .pickerStyle(.segmented).accessibilityIdentifier("pvLang")
            Button { theme = theme == "dark" ? "light" : "dark"; Haptics.tap() } label: {
                Image(systemName: theme == "dark" ? "moon.fill" : "sun.max.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(C.ink)
                    .frame(width: 40, height: 34).background(C.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }.buttonStyle(.plain).accessibilityLabel("مظهر المعاينة").accessibilityIdentifier("pvTheme")
        }
    }
}

struct SitePreview: View {
    /// gate أو plan أو occ
    var view: String
    var id = ""
    var at: Double = 0
    /// أقصى ارتفاع قبل زر «عرض كاملة»
    var limit: CGFloat = 420
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var m = PreviewModel()
    @AppStorage("orvex.pvLang") private var lang = "ar"
    @AppStorage("orvex.pvTheme") private var theme = "dark"
    @State private var h: CGFloat = 260
    @State private var open = false

    var measure: String {
        switch view {
        case "gate": return "Math.ceil(document.querySelector('.gate').getBoundingClientRect().bottom+window.scrollY+24)"
        case "occ": return "Math.min(640,Math.ceil(document.querySelector('.gate').getBoundingClientRect().bottom+window.scrollY+24))"
        default: return "Math.ceil(document.querySelector('main').getBoundingClientRect().bottom+window.scrollY)"
        }
    }
    var tall: Bool { h > limit + 40 }
    var body: some View {
        VStack(spacing: 10) {
            PreviewControls()
            ZStack {
                WebBox(html: m.html, height: $h, measure: measure, full: h)
                    .frame(height: tall && !open ? limit : h).allowsHitTesting(false)
                if let e = m.error, m.html.isEmpty { Text(e).font(.ox(13)).foregroundStyle(C.mute).padding(20) }
            }
            .background(theme == "dark" ? Color(hex: 0x0D0E12) : Color(hex: 0xF5F3EE))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(C.line))
            .overlay(alignment: .topLeading) { if m.loading { ProgressView().padding(8).background(.ultraThinMaterial, in: Circle()).padding(10) } }
            .accessibilityElement(children: .ignore).accessibilityLabel("معاينة من الموقع").accessibilityIdentifier("sitePreview")
            if tall {
                Button { withAnimation(.snappy) { open.toggle() } } label: {
                    Label(open ? "تصغير المعاينة" : "عرض المعاينة كاملة", systemImage: open ? "chevron.up" : "chevron.down").font(.ox(13.5, .medium)).foregroundStyle(C.info).frame(maxWidth: .infinity).frame(height: 34).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .onAppear { go(0) }
        .onChange(of: store.stamp) { _, _ in go(0.45) }
        .onChange(of: store.rev) { _, _ in go(0) }
        .onChange(of: lang) { _, _ in go(0) }
        .onChange(of: theme) { _, _ in go(0) }
        .onChange(of: at) { _, _ in go(0) }
        .onChange(of: id) { _, _ in go(0) }
    }
    func go(_ d: Double) { m.load(view: view, id: id, lang: lang, theme: theme, at: at, delay: d) }
}

/// معاينة الموقع كاملًا داخل التطبيق
struct FullPreviewView: View {
    @ObservedObject var store = ConfigStore.shared
    @StateObject private var m = PreviewModel()
    @AppStorage("orvex.pvLang") private var lang = "ar"
    @AppStorage("orvex.pvTheme") private var theme = "dark"
    @State private var h: CGFloat = 600
    var body: some View {
        VStack(spacing: 0) {
            PreviewControls().padding(.horizontal, 16).padding(.vertical, 10)
            ZStack {
                WebBox(html: m.html, height: $h, scroll: true).ignoresSafeArea(edges: .bottom)
                if m.html.isEmpty {
                    if let e = m.error { EmptyState(icon: "wifi.exclamationmark", title: "تعذّر فتح المعاينة", sub: e) } else { ProgressView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme == "dark" ? Color(hex: 0x0D0E12) : Color(hex: 0xF5F3EE))
        }
        .background(C.bg.ignoresSafeArea())
        .navigationTitle(store.dirtyCount > 0 ? "المعاينة قبل الحفظ" : "معاينة الموقع").navigationBarTitleDisplayMode(.inline)
        .onAppear { Session.shared.page = "preview"; go() }
        .onChange(of: lang) { _, _ in go() }
        .onChange(of: theme) { _, _ in go() }
        .onChange(of: store.rev) { _, _ in go() }
    }
    func go() { m.load(view: "page", lang: lang, theme: theme, delay: 0) }
}
