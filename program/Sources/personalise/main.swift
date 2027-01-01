import Foundation

let version = "1.1.0"
let usage = """
    Usage: personalise [--settings <file>] [--allow-root]

    Asks what to personalise, creates a configuration profile, and runs the commands that a profile cannot replace.

      --settings <file>  Use this file instead of settings.toml next to the program.
      --allow-root       Allow running as root. "This user only" then means root.
      --version          Show the version.
      --help             Show this help.
    """

func parseArguments() throws -> (settings: URL, allowRoot: Bool) {
    let program = Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0])
    var settings = program.resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "settings.toml")
    var allowRoot = false
    var arguments = CommandLine.arguments.dropFirst()
    while let argument = arguments.popFirst() {
        switch argument {
        case "--settings":
            guard let path = arguments.popFirst() else { throw Failure("--settings needs a file.") }
            settings = URL(filePath: path).absoluteURL
        case "--allow-root": allowRoot = true
        case "--version": print(version); exit(0)
        case "--help", "-h": print(usage); exit(0)
        default: throw Failure("Unknown option \(argument).\n\n\(usage)")
        }
    }
    return (settings, allowRoot)
}

func isAdmin(_ user: passwd) -> Bool {
    var groups = [Int32](repeating: 0, count: 256)
    var count = Int32(groups.count)
    getgrouplist(user.pw_name, Int32(bitPattern: user.pw_gid), &groups, &count)
    return user.pw_uid == 0 || groups.prefix(Int(count)).contains(80) // 80 is the admin group.
}

func personalise() throws -> Int32 {
    let (settings, allowRoot) = try parseArguments()
    let isRoot = geteuid() == 0
    if isRoot, !allowRoot {
        throw Failure("Do not run this as root. It asks for your password when it needs it. Use --allow-root to run it for the root user anyway.")
    }
    guard let user = getpwuid(geteuid())?.pointee else { throw Failure("Cannot find the current user.") }
    let userName = String(cString: user.pw_name)
    if isRoot {
        // sudo can keep the calling user's home. The root user's settings must not go there.
        setenv("HOME", String(cString: user.pw_dir), 1)
        setenv("USER", userName, 1)
        setenv("LOGNAME", userName, 1)
    }
    let items = try loadDefinition(settings)

    var scope = Scope.user
    if isAdmin(user) {
        scope = try askChoice("Apply to:", [
            ("This user only (\(userName))", .user),
            ("All users on this Mac, including new ones   [needs admin]", .all),
        ])
    } else {
        print("\nApplying to this user only (\(userName)). \"All users\" needs an administrator account.")
    }
    let mode: Mode = try askChoice("Profile settings should be:", [
        ("Set once   \(scope == .all ? "users" : "you") can change them afterwards", .once),
        ("Locked     enforced while the profile is installed", .locked),
    ])
    let choices = Choices(
        scope: scope, mode: mode, sipDisabled: items.contains { $0.requiresSIPDisabled } && isSIPDisabled())

    var menu = Menu(items, choices, userName: userName)
    try menu.choose()
    let selection = menu.selection
    guard !selection.isEmpty else {
        print("Nothing is selected, so nothing was changed.")
        return 0
    }
    let usesProfile = selection.contains { if case .profile = $0.block.method { true } else { false } }
    let usesRoot = selection.contains { if case .runAsRoot = $0.block.method { true } else { false } }
    let profile = usesProfile ? try buildProfile(selection, choices, date: Date()) : nil

    menu.showSummary()
    confirm: while true {
        switch try ask("\nProceed? [y/N/v = view everything] ") {
        case "y", "yes": break confirm
        case "v": menu.showDetails(profile: profile)
        default:
            print("Cancelled. Nothing was changed.")
            return 1
        }
    }

    // Ask for the password first, so that a failed login changes nothing.
    if usesRoot, !isRoot {
        guard case .success = runInTerminal(["/usr/bin/sudo", "-v"]) else {
            throw Failure("Administrator access failed. Nothing was changed.")
        }
    }

    var failures = 0
    for (item, block) in selection {
        let (script, asRoot): (String, Bool)
        switch block.method {
        case .profile: continue
        case .run(let text): (script, asRoot) = (text, false)
        case .runAsRoot(let text): (script, asRoot) = (text, true)
        }
        print("\n\(item.title) ...")
        fflush(stdout)
        switch runScript(script, in: item.folder, asRoot: asRoot) {
        case .success: print("[ok] \(item.title)")
        case .failed(let reason):
            print("[FAILED] \(item.title): \(reason)")
            failures += 1
        case .interrupted:
            print("\nInterrupted at \"\(item.title)\". The items after it were not applied.")
            return 130
        }
    }

    if let profile {
        let folder = settings.deletingLastPathComponent().appending(path: "generated")
        let file = folder.appending(path: "personalisation.mobileconfig")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try profile.write(to: file, options: .atomic)
        } catch {
            throw Failure("Cannot save the profile: \(error.localizedDescription)")
        }
        print("\nProfile created: \(file.path)")
        if case .success = runInTerminal(["/usr/bin/open", file.path]) {
            _ = runInTerminal(["/usr/bin/open", "x-apple.systempreferences:com.apple.Profiles-Settings.extension"])
            print("Install it in System Settings, under General > Device Management.")
        } else {
            print("It could not be opened here. Open that file while logged in to the desktop to install it.")
            failures += 1
        }
    }
    print("\nFor everything to take effect, \(profile == nil ? "" : "install the profile, then ")log out and back in.")
    if failures > 0 { print("\(failures) step\(failures == 1 ? "" : "s") failed. See the messages above.") }
    return failures == 0 ? 0 : 1
}

do {
    exit(try personalise())
} catch {
    fflush(stdout)
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
