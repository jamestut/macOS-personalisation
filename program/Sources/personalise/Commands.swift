import Foundation

enum Outcome {
    case success
    case failed(String)
    case interrupted
}

/// Runs a program in the terminal's foreground, so that it can ask for a password itself.
/// Foundation's `Process` is avoided because it does not promise to keep the child in our process group.
func runInTerminal(_ arguments: [String]) -> Outcome {
    // Ctrl-C goes to the child. We then decide what to do from its result.
    signal(SIGINT, SIG_IGN)
    defer { signal(SIGINT, SIG_DFL) }

    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    var restored = sigset_t()
    sigemptyset(&restored)
    sigaddset(&restored, SIGINT)
    posix_spawnattr_setsigdefault(&attributes, &restored)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF))

    var argv = arguments.map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    var pid: pid_t = 0
    let error = posix_spawn(&pid, arguments[0], nil, &attributes, &argv, environ)
    guard error == 0 else { return .failed(String(cString: strerror(error))) }

    var status: Int32 = 0
    while waitpid(pid, &status, 0) == -1 {
        guard errno == EINTR else { return .failed(String(cString: strerror(errno))) }
    }
    let signalNumber = status & 0x7F
    let exitCode = (status >> 8) & 0xFF
    if signalNumber == SIGINT || exitCode == 128 + SIGINT { return .interrupted }
    if signalNumber != 0 { return .failed("stopped by signal \(signalNumber)") }
    return exitCode == 0 ? .success : .failed("exit code \(exitCode)")
}

/// Whether System Integrity Protection is completely off. A custom configuration counts as on.
func isSIPDisabled() -> Bool {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/csrutil")
    process.arguments = ["status"]
    process.standardOutput = output
    guard (try? process.run()) != nil else { return false }
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return text.trimmingCharacters(in: .whitespacesAndNewlines) == "System Integrity Protection status: disabled."
}

func runScript(_ script: String, in folder: URL, asRoot: Bool) -> Outcome {
    guard FileManager.default.changeCurrentDirectoryPath(folder.path) else {
        return .failed("cannot open \(folder.path)")
    }
    // -f skips startup files, -e stops at the first failure, and -u rejects unset variables.
    let shell = ["/bin/zsh", "-f", "-e", "-u", "-c", script]
    return runInTerminal(asRoot && geteuid() != 0 ? ["/usr/bin/sudo"] + shell : shell)
}
