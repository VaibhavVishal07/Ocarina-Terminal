<div align="center">

<img src="docs/images/icon.png" width="104" alt="Ocarina">

# Ocarina Terminal

**A macOS terminal you don't have to learn.**

[Website](https://get-ocarina.vercel.app/) · [Download](https://github.com/VaibhavVishal07/Ocarina-Terminal/releases/latest)

</div>

<img src="docs/images/window.png" alt="The Ocarina window: pinned tabs and open tabs on the left, and the terminal on the right">

## Download

One build for Apple Silicon and Intel, on macOS 14 or later. Unzip it and drag
`Ocarina.app` into Applications. Releases are signed with a Developer ID and
notarised, so it opens on a double-click.

## What it does

**Tabs named for the work.** A Claude chat is named after what you asked for,
with the project underneath. Rename a tab yourself and Ocarina leaves it alone.

**Pin and drag.** Drag a tab to reorder it. Drag it to the top, or press ⌘D, and
it becomes a tile with an icon. Tabs can sit on the left or across the top, and
both side panels hide.

**Notes beside each chat.** Write decisions and checkpoints next to a Claude
conversation. They are stored with that conversation and return when you resume
it. The panel also shows the tokens used and when the allowance refreshes.

**Speak instead of typing.** Press ⇧⌘Space, talk, and press Return. macOS turns
the sound into words on the Mac. For the first few sentences Ocarina plays the
recording to each English accent the Mac has, and keeps the one that is most
sure. Misheard words are then corrected. In an agent's tab the words are sent;
in a plain shell they are typed and left for you to run.

**Your tabs come back.** Quit, crash or lose power, and the same tabs reopen.
Claude chats resume, and plain terminals show what was last on screen. Settings
has a "Start fresh" choice, which applies after a normal quit.

**Stays awake.** The Mac stays awake while Ocarina is open. Both
switches are at the foot of the tabs panel, and "Awake, Lid Shut" is off
until you turn it on. On battery it stops at 10%.

**Skills.** Describe a job and add one of 216 skills to Claude Code, with a short
guide to what a skill is and how to use it.

**Help when it goes wrong.** Pasting several lines shows them to you first. When
a command fails, "Explain this" asks Claude what broke.

## What leaves your Mac

Ocarina has no server and collects nothing. Sound is never sent anywhere. Two
things use the `claude` you already have, on your account: naming a tab, and
"Explain this". Correcting speech uses Apple's on-device model when it is turned
on, and `claude` when it is not; that sends the words, not the sound.

## Running it

```
swift build
swift test
swift run Ocarina
```

`swift run` is fine for development, but it runs unbundled: generic icon, no
Finder integration. For the real thing:

```
Scripts/make-app.sh          # release -> build/Ocarina.app
Scripts/make-app.sh debug    # a separate app -> build/Kazoo.app
open build/Ocarina.app
```

The debug build is a *separate app*, not the same one rebuilt: its own name,
bundle identifier and executable name. Sharing any of the three meant Launch
Services, the Dock and ⌘-Tab could not tell a test build from the installed one.

It is called Kazoo rather than "Ocarina Dev". The identifier was already
separate; the name was not. Every list that sorts by name — Privacy & Security
above all, where Screen Recording, Accessibility and Full Disk Access are each
granted per app — showed "Ocarina" and "Ocarina Dev" as two near-identical rows
under the same icon, and a grant toggled on one is indistinguishable from a
grant on the other. A test build has to be unmistakable in that list, which
means a name sharing no prefix with the real one.

A local build is signed against a designated requirement naming the bundle
identifier, rather than the one macOS derives on its own. Left to itself an
ad-hoc signature has no certificate to point at, so the requirement it derives
is the hash of that exact binary — which the next build changes. Anything
granted under Privacy & Security, Screen Recording most of all, is granted
against the requirement stored at the time, so every build read as an app the
Mac had never seen and asked again. Pinned to the identifier, one grant holds.

What ships needs no such override, and does not get one. A Developer ID
signature's derived requirement already names the identifier *and* the team,
neither of which a rebuild changes, so the grant holds for the same reason. It
is also the stronger of the two claims: the pinned requirement is satisfied by
anything ad-hoc signed under that identifier, this one only by builds carrying
the certificate.

```
OCARINA_SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" \
OCARINA_NOTARY_PROFILE=ocarina-notary Scripts/make-release.sh 1.0.0
```

Both variables unset, `make-release.sh` builds and signs ad-hoc as before, so
nothing about a local build depends on holding a certificate. Set, it adds the
Hardened Runtime — which notarisation will not proceed without, and which does
not come between `forkpty` and the login shell — submits the result to Apple,
staples the ticket it returns into the bundle, and only then makes the zip. The
notary profile is a keychain item written once by `xcrun notarytool
store-credentials`.

One behaviour differs between bundled and not. A binary run from a shell
inherits that shell's directory, so tabs opened where you were; an app launched
from Finder inherits `/`, and every new tab opened at the root of the disk and
was named for it. A session with no directory of its own starts at home.

## Keyboard shortcuts

| | |
|---|---|
| ⌘T / ⌘W | New tab / close tab |
| ⌘D | Pin or unpin the tab |
| ⇧⌘] / ⇧⌘[ | Next / previous tab |
| ⌘1 to ⌘9 | Go to that tab |
| ⇧⌘Space | Speak; again to send |
| ⇧⌘S | Save the selection to notes |
| ⌃⌘S | Show or hide tabs |
| ⌥⌘0 | Show or hide notes |
| ⌘K | Clear the terminal |
| ⌘V | Paste, with a look first when it is several lines |
| ⌘, | Settings |

## How it is built

Two targets. `OcarinaTerminalContext` works out what a terminal is doing and
what to call it, and draws nothing. `OcarinaUI` is the window.

```
Sources/OcarinaTerminalContext/
  Providers/               read Claude, Codex and Gemini sessions, and plain commands
  Session/                 the pty, the shell's environment, the process in front
  TabNamingEngine.swift    when a name may change

Sources/OcarinaUI/
  OcarinaModel             tabs, selection, pinning, what is saved
  OcarinaWindowView        the window; Glass.swift is what it is made of
  TabStripView, TabDrag    the tabs, on the left or across the top
  ChatNotes                notes and checkpoints, one file per chat
  SavedSession             what comes back after a quit or a crash
  VoiceInput               microphone, accents; SpeechCorrector fixes the words
  SleepGuard               awake, and awake with the lid closed
```

Saved tabs are in `~/Library/Application Support/Ocarina/Sessions`, and notes are
beside them in `Notes`.

## Licence

MIT. Use it, fork it, ship it, sell it — the only condition is that the
copyright line comes with you. The full text is in [LICENSE](LICENSE).

Two things in this repository are not covered by it, because they were not
mine to license. JetBrains Mono is bundled under the SIL Open Font
License and carries its own copyright line in
`Sources/OcarinaUI/Resources/Fonts/`, and SwiftTerm, which does the terminal
emulation, is MIT with its own notice in its own repository.
