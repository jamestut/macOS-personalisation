import CryptoKit
import Foundation

private let identifier = "local.macos-personalisation"

/// Builds the configuration profile for the given items, which must all use profile settings.
func buildProfile(_ selection: [(item: Item, block: Block)], _ choices: Choices, date: Date) throws -> Data {
    // Keys are merged into one payload per domain. In testing, macOS applied
    // only one domain of a set-once payload that had several.
    var domains: [Mode: [String: [String: Any]]] = [:]
    var owners: [String: String] = [:]
    for (item, block) in selection {
        guard case .profile(let settings) = block.method else { continue }
        let mode: Mode = block.alwaysLocked ? .locked : choices.mode
        for (domain, keys) in settings {
            for (key, value) in keys {
                if let existing = domains[mode]?[domain]?[key], !(existing as AnyObject).isEqual(value) {
                    throw Failure("\"\(owners["\(domain) \(key)"] ?? "")\" and \"\(item.title)\" set \(domain) \(key) to different values.")
                }
                domains[mode, default: [:]][domain, default: [:]][key] = value
                owners["\(domain) \(key)"] = item.title
            }
        }
    }

    var payloads: [[String: Any]] = []
    for (domain, keys) in (domains[.once] ?? [:]).sorted(by: { $0.key < $1.key }) {
        // A legacy format, and the only one macOS has for values that are
        // applied once. A newer timestamp makes macOS apply them again.
        let once: [String: Any] = ["mcx_data_timestamp": date, "mcx_preference_settings": keys]
        payloads.append(payload("com.apple.ManagedClient.preferences", "once", domain,
                                ["PayloadContent": [domain: ["Set-Once": [once]]]]))
    }
    for (domain, keys) in (domains[.locked] ?? [:]).sorted(by: { $0.key < $1.key }) {
        payloads.append(payload(domain, "locked", domain, keys))
    }

    var profile = header("Configuration", identifier, "macOS personalisation")
    profile["PayloadScope"] = choices.scope == .all ? "System" : "User"
    profile["PayloadContent"] = payloads
    return try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
}

private func payload(_ type: String, _ kind: String, _ domain: String, _ content: [String: Any]) -> [String: Any] {
    let name = domain.trimmingCharacters(in: ["."])
    return content.merging(header(type, "\(identifier).\(kind).\(name)", "\(name) (\(kind))")) { $1 }
}

private func header(_ type: String, _ identifier: String, _ name: String) -> [String: Any] {
    ["PayloadType": type, "PayloadVersion": 1, "PayloadIdentifier": identifier,
     "PayloadUUID": stableUUID(identifier), "PayloadDisplayName": name]
}

/// The same identifier always gets the same UUID, so a new build replaces the installed profile.
private func stableUUID(_ name: String) -> String {
    var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
    bytes[6] = bytes[6] & 0x0F | 0x80 // version 8: custom
    bytes[8] = bytes[8] & 0x3F | 0x80
    return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)).uuidString }
}
