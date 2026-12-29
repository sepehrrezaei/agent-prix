# Credits

This app reuses parts of the projects below. All are MIT licensed. The commit is the version each part was taken from, so later fixes can be brought over.

| Project | Commit | Copyright | What we use |
|---|---|---|---|
| [AgentPet](https://github.com/ntd4996/agentpet) | [`97d0553`](https://github.com/ntd4996/agentpet/tree/97d0553dd1f0779dfd06ad6fe11e8f0656150fec) | Copyright (c) 2026 Dat NT | Hook setup, event socket, session states and their tests |
| [nosynotch](https://github.com/ddkbs/nosynotch) | [`fe57a8e`](https://github.com/ddkbs/nosynotch/tree/fe57a8eb9602f7487cf3de2c5e10bca9428c6631) | Copyright (c) 2026 David Kubus | Claude Code status line reading and settings folders |
| [CodexBar](https://github.com/steipete/CodexBar) | [`4fe80b9`](https://github.com/steipete/CodexBar/tree/4fe80b9893462a85ea3a472f76afdcba2d913a27) | Copyright (c) 2026 Peter Steinberger | Small parts that read Codex and Antigravity limits |
| [agent-activity](https://github.com/shakkspear/agent-activity) | [`94dd5ee`](https://github.com/shakkspear/agent-activity/tree/94dd5ee3b2512eb12013c64ba1050ebbe49333bf) | Copyright (c) 2026 Zephyr Chen | Approach only, no code: an open file format for other tools |

## Copied code

Every file that holds copied code says so in its first lines, with the original file and commit. Add a row here in the same change.

| Our file | Original |
|---|---|
| `Sources/RaceCore/Events/UnixSocket.swift` | AgentPet [`EventSender.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/EventSender.swift), AgentPet [`EventSocketServer.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/EventSocketServer.swift) |
| `Sources/RaceCore/Events/UpdateSender.swift` | AgentPet [`EventSender.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/EventSender.swift) |
| `Sources/RaceCore/Events/UpdateServer.swift` | AgentPet [`EventSocketServer.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/EventSocketServer.swift) |
| `Sources/RaceCore/State/RaceStore.swift` | AgentPet [`SessionStore.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/SessionStore.swift) |
| `Tests/RaceCoreTests/RaceStoreTests.swift` | AgentPet [`SessionStoreTests.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Tests/AgentPetCoreTests/SessionStoreTests.swift) |
| `Tests/RaceCoreTests/UpdateServerTests.swift` | AgentPet `EventSocketServerTests.swift`, `HookAndSenderTests.swift`, `AcceptErrorActionTests.swift` (in [`Tests/AgentPetCoreTests`](https://github.com/ntd4996/agentpet/tree/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Tests/AgentPetCoreTests)) |
| `Sources/RaceConnectors/Antigravity/AntigravityLimits.swift` | CodexBar [`AntigravityProviderDescriptor.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Sources/CodexBarCore/Providers/Antigravity/AntigravityProviderDescriptor.swift), CodexBar [`CLIUsageCommand.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Sources/CodexBarCore/Host/Process/CLIUsageCommand.swift) |
| `Sources/RaceConnectors/Antigravity/AntigravityUsageReport.swift` | CodexBar [`AntigravityQuotaSummaryParser.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Sources/CodexBarCore/Providers/Antigravity/AntigravityQuotaSummaryParser.swift) |
| `Sources/RaceConnectors/Hooks/HookPayload.swift` | AgentPet [`ClaudeHookPayload.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/ClaudeHookPayload.swift), AgentPet [`AntigravityHookPayload.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/AntigravityHookPayload.swift) |
| `Sources/RaceConnectors/Hooks/HookPlan.swift` | AgentPet [`AgentHooks.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/AgentHooks.swift), AgentPet [`HookInstaller.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/HookInstaller.swift), NosyNotch [`HookInstaller.swift`](https://github.com/ddkbs/nosynotch/blob/fe57a8eb9602f7487cf3de2c5e10bca9428c6631/Sources/NosyNotch/HookInstaller.swift) |
| `Sources/RaceConnectors/Codex/CodexHookApproval.swift` | AgentPet [`CodexHookConfig.swift`](https://github.com/ntd4996/agentpet/blob/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Sources/AgentPetCore/CodexHookConfig.swift) |
| `Tests/RaceConnectorsTests/HookSetupTests.swift` | AgentPet `HookInstallerTests.swift`, `HookPreservationTests.swift`, `MultiAgentHookTests.swift`, `CodexHookConfigTests.swift` (in [`Tests/AgentPetCoreTests`](https://github.com/ntd4996/agentpet/tree/97d0553dd1f0779dfd06ad6fe11e8f0656150fec/Tests/AgentPetCoreTests)) |
| `Sources/RaceConnectors/ClaudeCode/ClaudeCodeLimits.swift` | NosyNotch [`Usage.swift`](https://github.com/ddkbs/nosynotch/blob/fe57a8eb9602f7487cf3de2c5e10bca9428c6631/Sources/NosyNotch/Usage.swift) |
| `Sources/RaceConnectors/ClaudeCode/StatusLine.swift` | NosyNotch [`HookInstaller.swift`](https://github.com/ddkbs/nosynotch/blob/fe57a8eb9602f7487cf3de2c5e10bca9428c6631/Sources/NosyNotch/HookInstaller.swift) |
| `Sources/RaceConnectors/Codex/CodexRateLimits.swift` | CodexBar [`UsageFetcher.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Sources/CodexBarCore/UsageFetcher.swift) |
| `Tests/RaceConnectorsTests/AntigravityLimitsTests.swift` | CodexBar [`AntigravityCLIUsageReportTests.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Tests/CodexBarTests/AntigravityCLIUsageReportTests.swift) |
| `Tests/RaceConnectorsTests/CodexLimitsTests.swift` | CodexBar [`CodexUsageFetcherFallbackTests.swift`](https://github.com/steipete/CodexBar/blob/4fe80b9893462a85ea3a472f76afdcba2d913a27/Tests/CodexBarTests/CodexUsageFetcherFallbackTests.swift) |

Take no code from clawd-on-desk: its AGPL licence would apply to this app too.

## Names of the services

Claude Code, Codex, Antigravity, Ollama, LM Studio and llama.cpp are names of other companies and projects. The app uses them only as plain text, to say which service a row is about. It shows none of their logos. None of them made this app or supports it.

## Font

Names and numbers in the colourful look use [Saira](https://github.com/Omnibus-Type/Saira), copyright 2020 The Saira Project Authors, under the [SIL Open Font License 1.1](Sources/RaceScreens/Fonts/OFL.txt). `Sources/RaceScreens/Fonts/Saira.ttf` is the unchanged file `Saira[wdth,wght].ttf` from [Google Fonts at `de113c5`](https://github.com/google/fonts/tree/de113c576b6e9ad48ff147030e50a91a1c41e5f5/ofl/saira). The licence is also inside the app, beside the font.

## MIT licence

This text applies to each MIT licensed project above, together with its copyright line.

> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.
