import Foundation

/// الترجمة الكردية الجاهزة: النص العربي نفسه هو المفتاح، فإذا تغيّر النص لا تظهر ترجمة قديمة
@MainActor
enum Kurdish {
    static func auto(_ ar: String) -> String {
        let d = ConfigStore.shared.ku
        guard d.isObject, !ar.isEmpty else { return "" }
        let t = norm(ar)
        if let x = d["x"][hash(t)].string { return x }
        var nums: [String] = [], u = "", rest = Substring(t)
        while let r = rest.range(of: "[0-9]+(?:[.,][0-9]+)*", options: .regularExpression) {
            u += rest[rest.startIndex..<r.lowerBound] + "#"; nums.append(String(rest[r])); rest = rest[r.upperBound...]
        }
        u += rest
        if !nums.isEmpty, let y = d["n"][hash(u)].string {
            var out = "", i = 0
            for c in y { if c == "#" { out += i < nums.count ? nums[i] : ""; i += 1 } else { out.append(c) } }
            return out
        }
        return ""
    }
    static func norm(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[\\u064B-\\u0652\\u0640]", with: "", options: .regularExpression)
        for (i, c) in "٠١٢٣٤٥٦٧٨٩".enumerated() { t = t.replacingOccurrences(of: String(c), with: String(i)) }
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[.،!؟\\s]+$", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// FNV-1a على وحدات UTF-16، بالأساس 36 (مطابق للموقع)
    static func hash(_ s: String) -> String {
        var h: UInt32 = 2166136261
        for u in s.utf16 { h ^= UInt32(u); h = h &* 16777619 }
        return String(h, radix: 36)
    }
}
