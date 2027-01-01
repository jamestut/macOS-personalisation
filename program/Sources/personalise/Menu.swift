import Foundation

/// Reads one line. The end of input cancels the program.
func ask(_ prompt: String) throws -> String {
    print(prompt, terminator: "")
    fflush(stdout)
    guard let line = readLine() else {
        print()
        throw Failure("Cancelled. Nothing was changed.")
    }
    return line.trimmingCharacters(in: .whitespaces).lowercased()
}

func askChoice<T>(_ question: String, _ options: [(text: String, value: T)]) throws -> T {
    print("\n\(question)")
    for (index, option) in options.enumerated() { print("  \(index + 1)) \(option.text)") }
    while true {
        if let number = Int(try ask("> ")), options.indices.contains(number - 1) {
            return options[number - 1].value
        }
        print("Enter a number from 1 to \(options.count).")
    }
}

/// The items for the chosen scope and mode, grouped by how each is applied.
struct Menu {
    struct Entry {
        let item: Item
        /// nil if the item is unavailable.
        let block: Block?
        let section: Int
        let note: String
        var selected: Bool
    }

    let choices: Choices
    let headings: [String]
    private var entries: [Entry] = []
    /// For each item that selected items require, the title of one that requires it.
    private var neededBy: [String: String] = [:]

    init(_ items: [Item], _ choices: Choices, userName: String) {
        self.choices = choices
        headings = ["In the profile", "Run as you (\(userName))", "Run as root"]
        // An item is also unavailable if one that it requires is, directly or not.
        var unavailable = Set(items.filter { $0.block(for: choices) == nil }.map(\.title))
        var missing: [String: String] = [:]
        while let item = items.first(where: { !unavailable.contains($0.title) && !unavailable.isDisjoint(with: $0.requires) }) {
            unavailable.insert(item.title)
            missing[item.title] = item.requires.first { unavailable.contains($0) }
        }
        for item in items {
            let block = unavailable.contains(item.title) ? nil : item.block(for: choices)
            entries.append(Entry(
                item: item, block: block, section: Self.section((block ?? item.blocks[0]).method),
                note: missing[item.title].map { "   (needs \"\($0)\")" } ?? Self.note(item, block, choices),
                selected: block != nil && item.selectedByDefault))
        }
        entries = headings.indices.flatMap { section in entries.filter { $0.section == section } }
        updateNeeded()
    }

    /// Works out which items the selected ones require, directly or through another item.
    private mutating func updateNeeded() {
        neededBy = [:]
        var queue = entries.filter(\.selected).map(\.item)
        while let item = queue.popLast() {
            for title in item.requires where neededBy[title] == nil {
                neededBy[title] = item.title
                queue += entries.filter { $0.item.title == title }.map(\.item)
            }
        }
    }

    private func isChosen(_ entry: Entry) -> Bool {
        entry.selected || neededBy[entry.item.title] != nil
    }

    private func note(_ entry: Entry) -> String {
        entry.note + (neededBy[entry.item.title].map { "   (needed by \"\($0)\")" } ?? "")
    }

    private static func section(_ method: Method) -> Int {
        switch method {
        case .profile: 0
        case .run: 1
        case .runAsRoot: 2
        }
    }

    private static func note(_ item: Item, _ block: Block?, _ choices: Choices) -> String {
        guard let block else {
            if item.requiresSIPDisabled, !choices.sipDisabled { return "   (needs SIP turned off)" }
            let forAll = item.block(for: Choices(scope: .all, mode: choices.mode, sipDisabled: choices.sipDisabled)) != nil
            return forAll ? "   (needs \"All users\")" : "   (not available with these choices)"
        }
        var note = ""
        if choices.mode == .once {
            if block.alwaysLocked {
                note += " !"
            } else if choices.scope == .all, item.setOnceGap {
                note += " *"
            }
        }
        if case .run = block.method, choices.scope == .all { note += " (this user only)" }
        if let prompts = block.prompts { note += "   [\(prompts)]" }
        return note
    }

    var selection: [(item: Item, block: Block)] {
        entries.compactMap { entry in isChosen(entry) ? entry.block.map { (entry.item, $0) } : nil }
    }

    /// Shows the menu until the user presses Enter on an empty line.
    mutating func choose() throws {
        while true {
            show()
            let input = try ask("> ")
            if input.isEmpty { return }
            if let problem = change(input) { print("\n\(problem)") }
        }
    }

    private func show() {
        print("\nChoose what to apply (numbers or ranges to toggle, a = all, d = defaults, n = none, Enter = continue)")
        for section in headings.indices where entries.contains(where: { $0.section == section }) {
            print("\n  \(headings[section])")
            for (index, entry) in entries.enumerated() where entry.section == section {
                let number = String(repeating: " ", count: index < 9 ? 1 : 0) + String(index + 1)
                let box = entry.block == nil ? "[-]" : isChosen(entry) ? "[x]" : "[ ]"
                print("   \(number) \(box) \(entry.item.title)\(note(entry))")
            }
        }
        print()
        if entries.contains(where: { $0.note.hasPrefix(" !") }) {
            print("  ! This item cannot be set by a \"Set once\" profile. It will be locked while the profile is installed.")
        }
        if entries.contains(where: { $0.note.hasPrefix(" *") }) {
            print("  * Accounts created later may miss some or all of this. Choose Locked to cover them.")
        }
    }

    /// Applies the user's input, or changes nothing and returns what is wrong with it.
    private mutating func change(_ input: String) -> String? {
        switch input {
        case "a": for i in entries.indices { entries[i].selected = entries[i].block != nil }
        case "d": for i in entries.indices { entries[i].selected = entries[i].block != nil && entries[i].item.selectedByDefault }
        case "n": for i in entries.indices { entries[i].selected = false }
        default:
            var toggled: Set<Int> = []
            for word in input.split(whereSeparator: { $0 == " " || $0 == "," }) {
                let ends = word.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
                guard ends.count <= 2, let first = ends[0], let last = ends[ends.count - 1],
                      first >= 1, first <= last, last <= entries.count else {
                    return "\"\(word)\" is not a number or range from the list."
                }
                toggled.formUnion(first - 1...last - 1)
            }
            // A single unavailable item gets an explanation. In a range it is skipped.
            if toggled.count == 1, let index = toggled.first, entries[index].block == nil {
                return "\"\(entries[index].item.title)\" cannot be chosen\(entries[index].note.replacing("   ", with: " "))."
            }
            // The same goes for an item that stays on because another one needs it.
            if toggled.count == 1, let index = toggled.first, let other = neededBy[entries[index].item.title] {
                return "\"\(entries[index].item.title)\" is needed by \"\(other)\". Untick that first."
            }
            for index in toggled where entries[index].block != nil { entries[index].selected = !isChosen(entries[index]) }
        }
        updateNeeded()
        return nil
    }

    func showSummary() {
        print("\nSummary: \(choices.scope == .all ? "all users" : "this user only"), \(choices.mode == .once ? "set once" : "locked")")
        for section in headings.indices {
            let chosen = entries.filter { isChosen($0) && $0.section == section }
            if chosen.isEmpty { continue }
            print("  \(headings[section]):")
            for entry in chosen { print("    - \(entry.item.title)\(note(entry))") }
        }
    }

    /// Prints everything that will be installed or run, in full.
    func showDetails(profile: Data?) {
        if let profile {
            print("\n----- Profile -----\n\(String(decoding: profile, as: UTF8.self))")
        }
        for (item, block) in selection {
            let (script, user): (String, String)
            switch block.method {
            case .profile: continue
            case .run(let text): (script, user) = (text, "you")
            case .runAsRoot(let text): (script, user) = (text, "root")
            }
            print("\n----- \(item.title): runs as \(user) in \(item.folder.path) -----\n\(script.trimmingCharacters(in: .newlines))")
        }
    }
}
