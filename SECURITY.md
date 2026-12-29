# Security

## Report a problem privately

Please do not open a public issue. Use [Report a vulnerability](https://github.com/sepehrrezaei/agent-prix/security/advisories/new), which only the maintainer can read. If that page does not open for you, open an issue that says only that you want to report something, without any details.

Say which version you use, what can happen, and how to see it. Do not send real keys, settings files or recordings.

One person maintains this project, so there is no promised time for an answer. Please give it a chance to be fixed before you write about it in public.

## Which versions get fixes

Only the newest one.

## What matters most here

- The app reads and changes the settings files of coding agents, which can hold keys.
- Those files then call the helper of the app each time an agent does something. The helper receives conversation text, and must drop it.
- A backup is protected only by the password that you choose.
- The app and the helper talk through a socket in `~/.agent-prix`, which only your own Mac user may open.
