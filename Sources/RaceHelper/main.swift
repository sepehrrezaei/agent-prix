import Foundation
import RaceConnectors
import RaceCore

// Called by agent hooks, before every tool call. An agent must never wait for
// this command or fail because of it, so whatever happens it ends quickly, exits
// 0. It prints only the neutral answer that some services expect.

// A crash or a call that hangs also has to end as 0.
for signalNumber in [SIGALRM, SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] {
    signal(signalNumber) { _ in _exit(0) }
}
alarm(1)

if let command = HelperCommand(arguments: Array(CommandLine.arguments.dropFirst())), isatty(STDIN_FILENO) == 0 {
    let agent = RunningProcess.agent(above: getppid())
    let input = HookInput(
        payload: (try? FileHandle.standardInput.readToEnd()) ?? Data(),
        environment: ProcessInfo.processInfo.environment,
        process: agent,
        isShared: agent?.isOnItsOwn ?? false,
        receivedAt: Date()
    )
    if let answer = command.answer(to: input) { print(answer) }
    fflush(stdout)
    command.run(input: input)
}
exit(0)
