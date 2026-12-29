import Darwin
import Foundation

/// A command in its own session, so that stopping it also stops everything it
/// started. Foundation's `Process` cannot do that. An interactive shell would
/// also be stopped by the Mac if it shared the Terminal that started the app.
///
/// Its error output is thrown away, because it can hold private text.
final class ChildProcess {
    private let id: pid_t
    private let output: Int32
    /// Nil when the command gets no input, or after it was closed.
    private var input: Int32?

    /// Nil when the command cannot start.
    init?(executable: String, arguments: [String], environment: [String: String], folder: String, takesInput: Bool) {
        var outputPipe: [Int32] = [-1, -1]
        guard pipe(&outputPipe) == 0 else { return nil }
        var inputPipe: [Int32] = [-1, -1]
        if takesInput {
            guard pipe(&inputPipe) == 0 else {
                outputPipe.forEach { close($0) }
                return nil
            }
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if takesInput {
            posix_spawn_file_actions_adddup2(&actions, inputPipe[0], STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        posix_spawn_file_actions_adddup2(&actions, outputPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir_np(&actions, folder)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // The command gets no other open file of the app.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))

        var argv = ([executable] + arguments).map { strdup($0) } + [nil]
        var envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }

        var id: pid_t = 0
        let result = posix_spawn(&id, executable, &actions, &attributes, &argv, &envp)
        close(outputPipe[1])
        if takesInput { close(inputPipe[0]) }
        guard result == 0 else {
            close(outputPipe[0])
            if takesInput { close(inputPipe[1]) }
            return nil
        }

        for file in [outputPipe[0], inputPipe[1]] where file >= 0 { _ = fcntl(file, F_SETFD, FD_CLOEXEC) }
        // Writing to a command that is gone must fail, not end the app.
        if takesInput { _ = fcntl(inputPipe[1], F_SETNOSIGPIPE, 1) }
        self.id = id
        output = outputPipe[0]
        input = takesInput ? inputPipe[1] : nil
    }

    func write(_ data: Data) {
        guard let input else { return }
        try? FileHandle(fileDescriptor: input, closeOnDealloc: false).write(contentsOf: data)
    }

    /// Waits for more output. Empty at the end of the output, nil when told to
    /// give up.
    func read(shouldGiveUp: () -> Bool) -> Data? {
        var hadExited = false
        while !shouldGiveUp() {
            var request = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
            let ready = poll(&request, 1, 50)
            if ready == 0 {
                // Something it left behind may still hold the output open.
                if hadExited { return Data() }
                hadExited = hasExited
            } else if ready > 0 {
                var buffer = [UInt8](repeating: 0, count: 65_536)
                let count = Darwin.read(output, &buffer, buffer.count)
                if count >= 0 { return Data(buffer.prefix(count)) }
                if errno != EINTR { return nil }
            } else if errno != EINTR {
                return nil
            }
        }
        return nil
    }

    /// Ends the command and everything it started. Call it once, always.
    ///
    /// - Returns: The exit code, or nil if the command had to be stopped.
    func stop() -> Int32? {
        // The end of its input asks a command to leave by itself.
        if let input { close(input) }
        input = nil
        defer { close(output) }

        if !waitForExit(seconds: 0.5) {
            kill(-id, SIGTERM)
            _ = waitForExit(seconds: 1)
        }
        // The process is not collected yet, so nobody else can have its number.
        kill(-id, SIGKILL)
        var status: Int32 = 0
        while waitpid(id, &status, 0) == -1, errno == EINTR {}
        return status & 0x7F == 0 ? (status >> 8) & 0xFF : nil
    }

    /// Looks without collecting the process.
    private var hasExited: Bool {
        var info = siginfo_t()
        return waitid(P_PID, id_t(id), &info, WEXITED | WNOHANG | WNOWAIT) == 0 && info.si_pid == id
    }

    private func waitForExit(seconds: Double) -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !hasExited {
            if ContinuousClock.now >= end { return false }
            usleep(10_000)
        }
        return true
    }
}
