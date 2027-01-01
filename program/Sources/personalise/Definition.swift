import Foundation
import TOMLDecoder

/// An error whose text is shown to the user as is.
struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

enum Scope: String { case user, all }
enum Mode: String { case once, locked }

struct Choices {
    let scope: Scope
    let mode: Mode
    /// Whether System Integrity Protection is completely off.
    let sipDisabled: Bool
}

/// How a block is applied. Each block does exactly one of these.
enum Method {
    /// Preference or payload domains and their keys.
    case profile([String: [String: Any]])
    case run(String)
    case runAsRoot(String)
}

struct Block {
    let scope: Scope?
    let mode: Mode?
    let alwaysLocked: Bool
    let prompts: String?
    let method: Method

    func matches(_ choices: Choices) -> Bool {
        if let scope, scope != choices.scope { return false }
        if let mode, mode != choices.mode { return false }
        if case .runAsRoot = method, choices.scope == .user { return false }
        return true
    }
}

struct Item {
    let title: String
    let selectedByDefault: Bool
    let setOnceGap: Bool
    let requiresSIPDisabled: Bool
    /// Titles of the items that are always applied together with this one.
    let requires: [String]
    let blocks: [Block]
    /// The folder of the module file. Commands run in it.
    let folder: URL

    /// The first block that fits the choices, or nil if the item is unavailable.
    func block(for choices: Choices) -> Block? {
        if requiresSIPDisabled, !choices.sipDisabled { return nil }
        return blocks.first { $0.matches(choices) }
    }
}

/// The newest `format` this program understands. Older ones only lack newer keys.
let supportedFormat: Int64 = 2

func loadDefinition(_ file: URL) throws -> [Item] {
    let root = Table(try parse(file), file.path)
    guard let format: Int64 = try root.value("format") else {
        throw Failure("\(file.path): \"format\" is missing.")
    }
    guard format <= supportedFormat else {
        throw Failure("\(file.path) uses format \(format), but this program only supports up to \(supportedFormat). Download a newer version of the program.")
    }
    guard format >= 1 else {
        throw Failure("\(file.path): unknown format \(format).")
    }
    try root.allowOnly(["format", "include"])
    guard let include: [String] = try root.value("include"), !include.isEmpty else {
        throw Failure("\(file.path): \"include\" must list at least one module file.")
    }
    let base = file.deletingLastPathComponent()
    var items: [Item] = []
    var titles: Set<String> = []
    for path in include {
        for item in try loadModule(URL(filePath: path, relativeTo: base).absoluteURL) {
            guard titles.insert(item.title).inserted else {
                throw Failure("\(path): there is more than one item called \"\(item.title)\".")
            }
            items.append(item)
        }
    }
    for item in items {
        if let missing = item.requires.first(where: { !titles.contains($0) }) {
            throw Failure("Item \"\(item.title)\" requires \"\(missing)\", which is not in the loaded modules.")
        }
    }
    return items
}

private func parse(_ file: URL) throws -> [String: Any] {
    let source: String
    do {
        source = try String(contentsOf: file, encoding: .utf8)
    } catch {
        throw Failure("Cannot read \(file.path): \(error.localizedDescription)")
    }
    do {
        return try [String: Any](TOMLTable(source: source))
    } catch {
        throw Failure("\(file.path): \(error)")
    }
}

private func loadModule(_ file: URL) throws -> [Item] {
    let root = Table(try parse(file), file.path)
    try root.allowOnly(["item"])
    let folder = file.deletingLastPathComponent()
    return try root.tables("item").map { try loadItem($0, folder) }
}

private func loadItem(_ unnamed: Table, _ folder: URL) throws -> Item {
    guard let title: String = try unnamed.value("title"), !title.isEmpty else {
        throw Failure("\(unnamed.place): every item needs a \"title\".")
    }
    let table = Table(unnamed.values, "\(unnamed.place), item \"\(title)\"")
    try table.allowOnly(["title", "default", "set_once_gap", "requires_sip_disabled", "requires", "apply"])
    return Item(
        title: title,
        selectedByDefault: try table.value("default") ?? false,
        setOnceGap: try table.value("set_once_gap") ?? false,
        requiresSIPDisabled: try table.value("requires_sip_disabled") ?? false,
        requires: try table.value("requires") ?? [],
        blocks: try table.tables("apply").map { try loadBlock($0, folder) },
        folder: folder)
}

private func loadBlock(_ table: Table, _ folder: URL) throws -> Block {
    try table.allowOnly(["scope", "mode", "always_locked", "prompts", "profile", "import", "run", "run_as_root"])

    var methods: [Method] = []
    var domains: [String: [String: Any]] = [:]
    if let profile: [String: Any] = try table.value("profile") {
        for (domain, keys) in profile {
            guard let keys = keys as? [String: Any] else {
                throw Failure("\(table.place): profile.\"\(domain)\" must be a table of keys.")
            }
            domains[domain] = try keys.mapValues { try plistValue($0, table.place) }
        }
    }
    if let imports: [String: Any] = try table.value("import") {
        for (domain, path) in imports {
            guard let path = path as? String else {
                throw Failure("\(table.place): import.\"\(domain)\" must be the path of a plist file.")
            }
            guard domains[domain] == nil else {
                throw Failure("\(table.place): \"\(domain)\" is in both \"profile\" and \"import\".")
            }
            domains[domain] = try loadPlist(URL(filePath: path, relativeTo: folder).absoluteURL)
        }
    }
    if !domains.isEmpty { methods.append(.profile(domains)) }
    if let script: String = try table.value("run") { methods.append(.run(script)) }
    if let script: String = try table.value("run_as_root") { methods.append(.runAsRoot(script)) }
    guard methods.count == 1, let method = methods.first else {
        throw Failure("\(table.place): each \"apply\" block needs exactly one of: profile settings (\"profile\" and \"import\"), \"run\", \"run_as_root\".")
    }

    let alwaysLocked: Bool = try table.value("always_locked") ?? false
    if alwaysLocked {
        guard case .profile = method else {
            throw Failure("\(table.place): \"always_locked\" only works with profile settings.")
        }
    }
    return Block(
        scope: try table.choice("scope"),
        mode: try table.choice("mode"),
        alwaysLocked: alwaysLocked,
        prompts: try table.value("prompts"),
        method: method)
}

private func loadPlist(_ file: URL) throws -> [String: Any] {
    do {
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
        if let dictionary = plist as? [String: Any] { return dictionary }
    } catch {
        throw Failure("Cannot read \(file.path): \(error.localizedDescription)")
    }
    throw Failure("\(file.path) is not a dictionary.")
}

/// Converts a parsed TOML value to one that a property list can hold.
private func plistValue(_ value: Any, _ place: String) throws -> Any {
    switch value {
    case let table as [String: Any]: return try table.mapValues { try plistValue($0, place) }
    case let array as [Any]: return try array.map { try plistValue($0, place) }
    case let date as OffsetDateTime: return Date(offsetDateTime: date)
    case is String, is Bool, is Int64, is Double: return value
    default: throw Failure("\(place): dates in profile settings need a time and a time zone, such as 2027-01-01T00:00:00Z.")
    }
}

/// A TOML table with type checks that say where the problem is.
private struct Table {
    let values: [String: Any]
    let place: String

    init(_ values: [String: Any], _ place: String) {
        self.values = values
        self.place = place
    }

    func allowOnly(_ allowed: Set<String>) throws {
        if let unknown = values.keys.filter({ !allowed.contains($0) }).sorted().first {
            throw Failure("\(place): unknown key \"\(unknown)\".")
        }
    }

    func value<T>(_ key: String) throws -> T? {
        guard let value = values[key] else { return nil }
        guard let typed = value as? T else {
            throw Failure("\(place): \"\(key)\" has the wrong type of value.")
        }
        return typed
    }

    func choice<T: RawRepresentable>(_ key: String) throws -> T? where T.RawValue == String {
        guard let name: String = try value(key) else { return nil }
        guard let choice = T(rawValue: name) else {
            throw Failure("\(place): \"\(name)\" is not a valid \"\(key)\".")
        }
        return choice
    }

    func tables(_ key: String) throws -> [Table] {
        guard let tables: [[String: Any]] = try value(key), !tables.isEmpty else {
            throw Failure("\(place): at least one [[\(key)]] is needed.")
        }
        return tables.map { Table($0, place) }
    }
}
