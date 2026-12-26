import SwiftUI

/// شريط قيمة: عنوان وقيمة وشريط سحب
struct SliderRow: View {
    var title: String
    var help: String? = nil
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double = 1
    var unit: String = "٪"
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                Spacer()
                Text(Fmt.n(value) + unit).font(.ox(15, .semibold)).foregroundStyle(C.ink2).contentTransition(.numericText())
            }
            Slider(value: Binding(get: { min(range.upperBound, max(range.lowerBound, value)) }, set: { v in let r = (v / step).rounded() * step; if r != value { value = r } }), in: range)
                .tint(C.ink).accessibilityLabel(title)
            if let h = help { Text(h).font(.ox(12)).foregroundStyle(C.mute) }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// اختيار من شرائح تلتف على أكثر من سطر، داخل بطاقة
struct PickRow: View {
    var title: String
    var help: String? = nil
    var options: [(String, String)]
    @Binding var selection: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
            FlowChips(options: options, selected: selection) { selection = $0 }
            if let h = help { Text(h).font(.ox(12)).foregroundStyle(C.mute) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }
}

/// موعد بالتاريخ والساعة. إذا كان اختياريًا يظهر زر لتحديده أو مسحه
struct WhenRow: View {
    var title: String
    var help: String? = nil
    var path: [Seg]
    var optional = true
    var emptyText = "غير محدّد"
    /// الموعد المقترح عند الإضافة
    var suggest: () -> Date = { Date().addingTimeInterval(86400) }
    @ObservedObject var store = ConfigStore.shared
    var body: some View {
        let d = store.v(path).date.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                Spacer()
                if d == nil {
                    Button { store.set(path, .number((suggest().timeIntervalSince1970 / 60).rounded() * 60_000)); Haptics.tap() } label: {
                        Text("تحديد موعد").font(.ox(14, .medium)).foregroundStyle(C.info)
                    }.buttonStyle(.plain).accessibilityIdentifier("set-" + title)
                } else if optional {
                    Button { store.set(path, .null); Haptics.tap() } label: { Text("مسح").font(.ox(14)).foregroundStyle(C.bad) }.buttonStyle(.plain)
                }
            }
            if let d {
                DatePicker("", selection: store.date(path), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden().environment(\.timeZone, Fmt.baghdad).environment(\.locale, Fmt.locale)
                Text(Fmt.date(d) + "، بتوقيت بغداد").font(.ox(12.5)).foregroundStyle(C.mute)
            } else { Text(emptyText).font(.ox(12.5)).foregroundStyle(C.mute) }
            if let h = help { Text(h).font(.ox(12.5)).foregroundStyle(C.bad) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// بطاقة اختيار نص جاهز
struct TextChoice: View {
    var title: String? = nil
    var text: String
    var on: Bool
    var ltr = false
    var ku = false
    var action: () -> Void
    var body: some View {
        Button { action(); Haptics.tap() } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(on ? C.ok : C.line).padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    if let t = title { Text(t).font(.ox(14.5, .semibold)).foregroundStyle(C.ink) }
                    Text(text).font(.ox(13.5, lang: ku ? "ku" : "")).foregroundStyle(title == nil ? C.ink : C.ink2).lineSpacing(2).multilineTextAlignment(.leading)
                        .environment(\.layoutDirection, ltr ? .leftToRight : .rightToLeft)
                }
                Spacer(minLength: 0)
            }
            .padding(14).contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// قسم يُفتح عند الحاجة
struct Fold<Content: View>: View {
    var title: String
    var sub: String? = nil
    @ViewBuilder var content: () -> Content
    @State private var open = false
    var body: some View {
        VStack(spacing: 0) {
            Card {
                Button { withAnimation(.snappy) { open.toggle() } } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.ox(15.5, .medium)).foregroundStyle(C.ink)
                            if let s = sub { Text(s).font(.ox(12.5)).foregroundStyle(C.mute).multilineTextAlignment(.leading) }
                        }
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(C.mute).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 56).contentShape(Rectangle())
                }.buttonStyle(RowPress()).accessibilityIdentifier("fold-" + title)
            }
            if open { VStack(spacing: 0) { content() }.padding(.top, 10).transition(.opacity) }
        }
    }
}

extension ConfigStore {
    /// قيمة نعم/لا مع افتراضي عندما لا تكون محفوظة
    func flag(_ p: [Seg], _ def: Bool = false) -> Binding<Bool> { Binding(get: { self.v(p).bool ?? def }, set: { self.set(p, .bool($0)) }) }
    func pick(_ p: [Seg], _ def: String = "") -> Binding<String> {
        Binding(get: { let s = self.v(p).str; return s.isEmpty ? def : s }, set: { self.set(p, .string($0)) })
    }
    func num(_ p: [Seg], _ def: Double) -> Binding<Double> { Binding(get: { self.v(p).double ?? def }, set: { self.set(p, .number($0)) }) }
}
extension Color {
    init?(css: String) { guard let h = Occ.parse(css) else { return nil }; self.init(hex: h) }
    /// ‎#RRGGBB
    var css: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func x(_ v: CGFloat) -> String { String(format: "%02X", Int((min(1, max(0, v)) * 255).rounded())) }
        return "#" + x(r) + x(g) + x(b)
    }
}
extension Occ {
    nonisolated static func parse(_ s: String) -> UInt32? { let t = s.replacingOccurrences(of: "#", with: ""); return t.count == 6 ? UInt32(t, radix: 16) : nil }
}
