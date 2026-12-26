import Foundation
import Security

/// تخزين رمز الدخول في مكانين: سلسلة المفاتيح (Keychain)، وملف محمي داخل التطبيق.
/// إذا لم تُتح سلسلة المفاتيح مع شهادة التوقيع، أو تأخّر فتحها بعد إعادة تشغيل الجهاز، يبقى الرمز محفوظًا في الملف ولا يخرج المستخدم من حسابه.
enum Vault {
    private static let service = "com.orvex.admin"
    private static let lock = NSLock()
    private static let file: URL = {
        let fm = FileManager.default
        let dir = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        return dir.appendingPathComponent("orvex-vault.json")
    }()

    static func get(_ key: String) -> String? {
        if let s = keychain(key) {
            if readFile()[key] != s { writeFile(key, s) }
            return s
        }
        if let s = readFile()[key] { return s }
        return UserDefaults.standard.string(forKey: "vault." + key)
    }

    static func set(_ key: String, _ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "vault." + key)
        writeFile(key, value)
        guard let v = value else { return }
        var add = base
        add[kSecValueData as String] = Data(v.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func keychain(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var res: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &res) == errSecSuccess, let d = res as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    private static func readFile() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        guard let d = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
    }
    private static func writeFile(_ key: String, _ value: String?) {
        var all = readFile()
        if all[key] == value { return }
        all[key] = value
        lock.lock(); defer { lock.unlock() }
        guard let d = try? JSONEncoder().encode(all) else { return }
        try? d.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var u = file, rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? u.setResourceValues(rv)
    }

    /// معرّف ثابت لهذا الجهاز، حتى يستبدل الدخولُ الجديد الجلسةَ القديمة على الجهاز نفسه
    static var deviceId: String {
        if let d = get("device") { return d }
        let d = UUID().uuidString
        set("device", d)
        return d
    }
}

/// نسخة محلية من آخر بيانات وصلت، حتى يفتح التطبيق فورًا ثم يتحدّث
enum LocalCache {
    private static func url(_ k: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("orvex-\(k).json")
    }
    static func save(_ k: String, _ j: JSON) {
        let u = url(k)
        Task.detached(priority: .utility) { try? JSONCodec.encode(j).write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    static func load(_ k: String) -> JSON? {
        guard let d = try? Data(contentsOf: url(k)) else { return Optional<JSON>.none }
        return try? JSONCodec.parse(d)
    }
    static func clear() { for k in ["boot", "config"] { try? FileManager.default.removeItem(at: url(k)) } }
}
