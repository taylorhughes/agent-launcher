# Agent Launcher for Mac

A small always-on-top panel on your desktop that lists your recent
coding-agent sessions (Claude Code and Codex) by latest activity, and starts new ones.

<img src="docs/images/session-activity.gif" width="350" alt="A calendar session starts working and moves to the top. A reading-list session then finishes and turns blue for unread.">

<details>
<summary>See the new-session menu</summary>

<img src="docs/images/new-session.png" width="350" alt="The Codex new-session menu offers Library, Cookbook, and No project.">

</details>

The panel refreshes local session metadata every five seconds. Click a title to open
that session in its desktop app.

## Build and run

Open `AgentLauncher.xcodeproj` and run, or:

```bash
xcodebuild -project AgentLauncher.xcodeproj -scheme AgentLauncher -configuration Debug -derivedDataPath build build
```

```bash
open -n build/Build/Products/Debug/AgentLauncher.app
```

The app has no Dock icon or menu bar. Drag a session row to move the panel anywhere, including past a screen edge. Drag its right edge to resize it.
The launcher remembers its position and width. Open the gear menu to quit.

The project uses a folder-synchronised group: any file added under `AgentLauncher/` is
built, with no project-file edit.

## What the panel does

- The collapsed panel always includes the four most recently used sessions, or all
  sessions if there are fewer. A launcher click and agent activity both count as use.
  Working sessions and recent unread sessions also appear in recency order.
  On discovery, unread activity from the past 24 hours qualifies automatically.
  An unread row that appears stays eligible until read. Marking a session unread
  while the launcher is watching also brings it back. The launcher remembers
  visits and unread eligibility across restarts.
- Show all: the panel grows to the full height of the screen and scrolls, as one
  list ordered by activity. Clicking a session, or Show less, shrinks it again.
- An expanded panel, or an open menu, closes itself 25 seconds after the pointer leaves
  it (`autoCollapseDelay`); moving or scrolling inside keeps it open.
- Each + button opens a draft in one of the five most recent folders or with **No project**.

These rules live in `Model/LauncherModel.swift` (`unreadWindow`, `collapsedRowTarget`).

## Local session data

`LocalBackend` opens drafts and sessions through the apps’ registered URL schemes.
`SessionReader` reads both indexes off the UI thread. Recent folders come from
unarchived sessions with existing directories. Linked Git worktrees use their main
checkout when available. The Codex + button opens `codex://threads/new?mode=codex` and adds a
`path` query item for a selected folder. **No project** omits that item.
For Claude, it uses a fresh empty directory under
`~/Library/Application Support/AgentLauncher/Scratch/` because Claude otherwise
reuses its last folder. Files created there are preserved.

- Claude Code uses the desktop app’s `claude-code-sessions` records and the live
  process registrations in `~/.claude/sessions`. Pending permission requests show
  amber. An active process reporting busy shows green. Metadata is cached by file
  modification time and size.
- Codex uses `~/.codex/state_5.sqlite` and the latest turn in
  `thread_history_1.sqlite`. An in-progress turn shows green while its writer lock is
  held. The index does not reliably distinguish a Codex approval prompt from other
  in-progress work.

Opening an unread session clears its launcher badge immediately. A read receipt ends
that override early. After 30 seconds the launcher shows the latest source state.
The leading status circle fills blue when a session is unread. Codex supplies a first-unread-turn receipt.
Claude stores its unread IDs under `epitaxy-unread-v1` in Chromium Local Storage.
The launcher reads that key, including pending log updates, each time the store changes.
A working session pulses green when read and blue when unread. Reduce Motion uses a steady halo. The time at right shows the age of the
last agent activity or launcher visit, whichever is more recent.

These formats belong to the installed desktop apps and can change between releases.

## Trying states

Debug builds use sample data with `AL_SAMPLE=1` or the nothing-active sample with
`AL_SAMPLE=empty`. Debug builds also read
`AL_STATE`, any of `expanded`, `menu-claude`, `menu-codex`, joined by commas
(`expand-soon` and `menu-soon` act three seconds after launch), `AL_SLOW=1` to slow the
animations ten times, and `AL_AUTOCOLLAPSE` for the auto-collapse delay in seconds:

```bash
open -n build/Build/Products/Debug/AgentLauncher.app --env AL_STATE=expanded,menu-codex
```

## Layout of the code

- `AgentLauncherApp.swift`: entry point; makes the model, the backend and the panel.
- `Model/`: `AgentSession`, `Agent`, `ProjectFolder`, and `LauncherModel`, which holds
  the data, the UI state and the rules above.
- `Backend/`: the live readers, app-opening actions and sample data.
- `Panel/PanelController.swift`: the floating window. It is only as tall as what it
  shows, so the rest of the screen stays clickable; it grows before the panel expands
  and shrinks after the animation.
- `Views/`: `LauncherView` (the whole window), `SessionRow`, `FooterBar`,
  `NewSessionMenu`, and `PanelChrome` (background, hover, status dot).

The agent icons in `Assets.xcassets` are the Claude and Codex desktop app icons.

## License

Apache License 2.0. See [LICENSE](LICENSE). The Claude and Codex names and icons belong
to their owners and are not covered by this license.
