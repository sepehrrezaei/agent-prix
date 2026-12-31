# Contributing

Thank you for helping. One person maintains this project in their free time, so an answer can take a while.

## Report a problem

Use the [bug report](https://github.com/sepehrrezaei/agent-prix/issues/new/choose). It asks for the versions of the app, macOS and the agent, and what you saw.

**Never put these into an issue or a pull request**, because everyone can read them:

- your settings files, such as `~/.claude/settings.json`, or a backup of them. They can hold keys
- raw recordings of an agent. They hold your prompts and file paths
- a picture that shows private project names

Report a security problem privately, see [SECURITY.md](SECURITY.md).

## Change something

[Publish local jobs or write a Swift connector](docs/connectors.md) to add a service to the race.

For a larger change, open an issue first, so that nobody works for nothing.

1. Fork the repository and make a branch.
2. Build and test. You need macOS 14 or newer and Xcode 26 or newer:

   ```bash
   ./scripts/check.sh
   ```

3. If you changed a window, the panel or connecting, also run `./scripts/e2e.sh`. It clicks through the app with made-up agents and cannot write to your own settings. Read [docs/end-to-end-tests.md](docs/end-to-end-tests.md) first, because it needs a permission.
4. Open a pull request against `main`. Say what changes for the user, and what you tested. The checks on GitHub may not run, so your own result matters.

## Rules of this project

- **The app changes only its own lines** in the settings of an agent, and can take them out again to the byte. A change there needs a test for it.
- **The app never guesses.** What a service does not report shows as "Unknown".
- **Nothing leaves the Mac.** No statistics, no account, no reading of logins or tokens. Conversation text stops in the helper.
- **An agent never waits for the app** and never fails because of it.
- `RaceCore` holds no screen code. A test checks that.
- No logos of other companies, also not in pictures. Their names in plain text are fine.
- Code from another project needs a licence that fits MIT, a note at the top of the file, and a row in [CREDITS.md](CREDITS.md). Code under the GPL or AGPL does not fit.
- Texts in the app are short and in plain English.

## Record what an agent sends

[docs/recorded-events.md](docs/recorded-events.md) says how, and which recordings are missing. Clean a recording with the script there, and then read the result yourself before you add it.

## Licence

What you contribute is under the [MIT licence](LICENSE) of this project.

Please be friendly and stay on the subject. The maintainer can remove comments and block people who are not.

## Before pushing

Use your GitHub no-reply address for commits. Check the author and committer with `git var GIT_AUTHOR_IDENT` and `git var GIT_COMMITTER_IDENT`. Check co-author lines too.

Run [Gitleaks](https://github.com/gitleaks/gitleaks) locally before committing and before pushing.

```bash
gitleaks git --pre-commit --staged --redact
gitleaks git --redact --log-opts="--all --full-history -m"
```

If you push a real credential, revoke it immediately and report it privately. Use the demo for screenshots and hide notification previews.

## Before merging

Keep work in draft until it is ready to check. **Checks** and **Privacy** run when you open a ready PR or mark a draft ready for review. Later pushes do not trigger either job.

If you push fixes, convert the PR to draft and mark it ready again to check the latest changes. Confirm both jobs passed for the latest commit before merging. Maintainers can also run each workflow from Actions by selecting the branch under **Run workflow**. End-to-end tests are manual.
