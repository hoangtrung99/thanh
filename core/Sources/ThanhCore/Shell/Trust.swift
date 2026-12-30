import Foundation
import Security

// Every program of the user can read what is recorded. So none may switch recording on: neither in settings.json, which all can
// write, nor in the place of thanh-ui.

/// In the login keychain: the user has switched recording on. macOS lets only the program that left it there read it without
/// a question, and this one never asks, so what others leave does not count. Nor does it after an update of a build that no team signed.
nonisolated struct RecordingMark: Sendable {
    var isThere: @Sendable () -> Bool
    var leave: @Sendable (Bool) -> Void

    static let inKeychain = RecordingMark(
        isThere: { find(kSecReturnData) != nil },
        leave: { isOn in
            // Not SecItemDelete: that one only takes away what is its own, and this may be from the version before.
            if let old = find(kSecReturnRef) { SecKeychainItemDelete(old as! SecKeychainItem) }
            guard isOn, let login else { return }
            var new = item
            (new[kSecUseKeychain], new[kSecValueData]) = (login, Data("on".utf8))
            SecItemAdd(new as CFDictionary, nil)
        })

    private static var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.hoangtrung.thanh", kSecAttrAccount: "recording"] }

    /// By its place: others can put a keychain of their own into the list where macOS looks.
    private static var login: SecKeychain? {
        var keychain: SecKeychain?
        SecKeychainSetUserInteractionAllowed(false)
        return SecKeychainOpen(URL.libraryDirectory.appending(path: "Keychains/login.keychain-db").path, &keychain) == errSecSuccess ? keychain : nil
    }

    private static func find(_ what: CFString) -> CFTypeRef? {
        guard let login else { return nil }
        var query = item, found: CFTypeRef?
        (query[kSecMatchSearchList], query[what]) = ([login], true)
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found : nil
    }
}

/// The certificate that a running program is signed with. Empty: it was built without one. Nil: not signed, or changed since.
nonisolated enum Signature {
    static let own: Data? = {
        var me: SecCode?
        return SecCodeCopySelf([], &me) == errSecSuccess ? me.flatMap(certificate) : nil
    }()

    static func of(_ process: pid_t) -> Data? {
        var code: SecCode?
        return SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: process] as CFDictionary, [], &code) == errSecSuccess ? code.flatMap(certificate) : nil
    }

    private static func certificate(_ code: SecCode) -> Data? {
        var file: SecStaticCode?, info: CFDictionary?
        guard SecCodeCheckValidity(code, [], nil) == errSecSuccess, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        let chain = (info as? [CFString: Any])?[kSecCodeInfoCertificates] as? [SecCertificate]
        return chain?.first.map { SecCertificateCopyData($0) as Data } ?? Data()
    }
}
