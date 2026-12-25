import Foundation

/// Title and picture of a copied link's page.
struct LinkPreview: Hashable {
    var title: String?
    /// File in blobs/: the page's picture, or its icon if it has none.
    var imageFile: String?

    /// Opening a private or one-time link could use it up or leak it, so those are never loaded.
    static func isAllowed(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme?.lowercased()),
              parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(), isPublic(host) else { return false }

        var fragment = URLComponents()
        fragment.percentEncodedQuery = parts.percentEncodedFragment
        let names = ((parts.queryItems ?? []) + (fragment.queryItems ?? [])).map { $0.name.lowercased() }
        if names.contains(where: { name in
            ["key", "code", "sig", "otp", "ticket", "invite"].contains(name)
                || ["token", "secret", "passw", "signature", "auth", "session", "credential", "apikey", "api_key", "api-key"]
                    .contains(where: name.contains)
        }) { return false }

        let words = parts.path.lowercased().split { !$0.isLetter && !$0.isNumber }
        return Set(words.map(String.init)).isDisjoint(with: [
            "reset", "verify", "verification", "confirm", "confirmation", "activate", "unsubscribe",
            "magic", "invite", "invitation", "login", "signin", "logout", "oauth", "sso", "password",
        ])
    }

    private static func isPublic(_ host: String) -> Bool {
        guard let last = host.split(separator: ".").last, host.contains("."), !host.contains(":") else { return false }
        if last.allSatisfy(\.isNumber) { return false } // IPv4 address
        return !["local", "localhost", "internal", "lan", "home", "corp", "test", "arpa"].contains(String(last))
    }
}
