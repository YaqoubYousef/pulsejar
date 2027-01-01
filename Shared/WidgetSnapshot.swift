import Foundation

/// The few numbers the home screen widget shows. The app writes them, the widget only reads them,
/// so the database itself never leaves the app.
struct WidgetSnapshot: Codable, Equatable {
    struct AccountSummary: Codable, Equatable, Identifiable {
        var id: UUID
        var name: String
        var icon: String
        var currency: String
        var balanceMinor: Int64
        /// Money that came in and went out this month, transfers and debts included.
        var monthInMinor: Int64
        var monthOutMinor: Int64
    }

    /// First moment of the month the in and out amounts belong to.
    var monthStart: Date
    var accounts: [AccountSummary]
}

enum WidgetStore {
    private static let baseGroup = "group.com.personal.pulsejar.shared"

    /// The app group as it was really signed. SideStore adds the team ID to the name, so the
    /// provisioning profile inside the bundle is the only reliable place to find it.
    private static let group: String = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else {
            return baseGroup
        }
        return groups.first { $0.hasPrefix(baseGroup) } ?? baseGroup
    }()

    /// Nil when the app was installed without its app group.
    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns false when nothing changed or there is nowhere to write.
    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let fileURL, snapshot != load(), let data = try? JSONEncoder().encode(snapshot) else {
            return false
        }
        return (try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
