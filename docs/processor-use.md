# Processor use

Measured on 2026-12-26 on an Apple M1 Pro with macOS 27.2, using the release build and made-up agents. 100 % is one processor core.

| Situation | App |
| --- | --- |
| Panel closed, six agents working | 0.0 to 0.2 % |
| Panel open, six cars standing | 0.0 to 0.2 % |
| Panel open, six cars driving | 0.0 to 0.5 % |

Run `scripts/measure-cpu.sh` to measure again. It takes about a minute.

The colourful look also moves the land and the wind behind the cars, in the same way. Its app part has only been measured with the screen off: 0.2 %. Its WindowServer part has not been measured yet.

## What macOS does for us

WindowServer, the part of macOS that puts windows on the screen, moves the cars. Its work does not count as ours, but it uses the same battery. In three rounds it used 8 to 9 % with six standing cars and 23 to 24 % with six driving cars, so the movement costs about 14 % of a core while the panel is open. With the panel closed there is nothing to move.

This number includes every other window on the Mac. In a later run something else kept WindowServer at about 25 %, and the difference could not be seen.

## Why the cars are moved this way

| Way of drawing six driving cars | App | WindowServer |
| --- | --- | --- |
| One SwiftUI `Canvas` per car and road, 30 times a second | 26 % | not measured |
| One `Canvas` for all, in a view of its own | 14 to 18 % | 22 to 23 % |
| Pictures drawn once, moved by Core Animation (used now) | 0.0 to 0.2 % | 23 to 24 % |

Fewer frames helped the `Canvas` little: 15 a second still took 14 %.
