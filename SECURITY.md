# Security

## Reporting a vulnerability

Please report it **privately**: on GitHub, open the repository's **Security** tab →
**Report a vulnerability** (a private security advisory). Do not open a public issue. You will
get an answer when the report has been read; Vedivox is maintained by one person, so allow some
days.

Include the Vedivox version (Settings → About), the macOS version and the steps to reproduce.
Never attach real recordings or transcripts.

## Trust model of the command socket

The `vedivox` CLI and the MCP server drive the running app through a Unix socket,
`~/Library/Application Support/Vedivox/command.sock`. Its file permissions keep other users
on the Mac out. Within your own user account it trusts everyone: Vedivox does not check which
program is on the other end — no signature check, no token. Any process running as you can
therefore do whatever the CLI can: start and stop a recording, import or transcribe a file
Vedivox can read, rename speakers, delete meetings. A program without its own microphone
permission could record through Vedivox this way.

What keeps that visible: a recording started through the socket shows a notification,
"Recording started from the command line" (the hotkey, the menu bar and the meeting
auto start do not), and while any recording runs, macOS shows its microphone indicator and
Vedivox its record icon in the menu bar. Turning off Vedivox's notifications in System Settings
hides the first signal.

This is a deliberate trade-off: a process running as you can already read your files,
including Vedivox's data directory, so a stricter socket would mostly add friction for scripts.

## Titles and summaries through Codex

Off until you agree to it in Settings → Agents. Vedivox starts `codex app-server` without a
shell, in an empty temporary folder, with only `PATH`, `HOME`, `USER`, `TMPDIR` and `CODEX_HOME`
set, and asks for an ephemeral thread with `isolatedDynamicTools`: no tools, no MCP servers, no
`AGENTS.md`, skills or other instructions of yours. The transcript is sent only after Codex
confirms that mode; a version that does not know it is refused, and so is a thread that starts
to do anything but answer. This was checked on Codex 0.180.0 against a local stand-in for the
service, which recorded the whole request and answered with tool calls; none ran.

The answer is data too. Vedivox checks its shape, drops items that point to no line, removes
control characters, escapes Markdown and links, builds the timecodes itself, and writes only the
title and description of that one meeting. What a transcript can still do is mislead the model
about what was said, so a generated description is marked as such.

Vedivox never sees your Codex login. What OpenAI does with the text is set by your account there.

## Connecting an agent

Only a click in Settings → Agents changes another program's settings. Claude Code and Codex are
changed by their own commands, started without a shell. For the Claude app Vedivox edits the `vedivox`
entry of `claude_desktop_config.json`, keeps a copy of the previous file next to it with the same
permissions, and leaves a file it cannot parse as it is. The `vedivox` link in `~/.local/bin` never
replaces another program. After Install, Vedivox starts your login shell once to read its `PATH`.

## What is in scope

Vedivox runs on your Mac and is not sandboxed, so these are the surfaces that matter:

- **The command socket** — a Unix socket in `~/Library/Application Support/Vedivox/` through
  which the `vedivox` CLI and the MCP server drive the running app. Anything that lets another
  user send commands through it, or starts a recording through it without the notification
  (see the trust model above).
- **The MCP server** (`vedivox-mcp`, stdio) and the `vedivox` CLI — reading or changing meetings
  beyond what a command is meant to do, path traversal in import and export.
- **Import by URL** (`vedivox import <url>`, `vedivox transcribe <url>`) — it runs your own `yt-dlp`
  and `ffmpeg`; argument injection or files written outside the intended place.
- **The `vedivox://` and `vox://` URL schemes** — what a web page or another app can make
  Vedivox do.
- **Titles and summaries through Codex** (off by default) — Vedivox runs the `codex` command you
  installed and gives it a transcript with the speakers' names, which is other people's text.
  Anything that lets that text run a command, read a file or change another meeting; sends hidden lines or a meeting marked
  "Never send"; or replaces a title or description the user wrote (see below).
- **Updates** — the daily read of the feed at `https://vedivox.com/appcast.xml`, how its answer is
  shown, and the check of an update's signature: the update itself downloads from GitHub and must be
  signed with the key built into the app.
- Local data: the database, audio and voice profiles in
  `~/Library/Application Support/Vedivox/` being readable by other users.

Out of scope: problems that need an attacker who already runs code as you (they can read
your files anyway), and the third-party models and libraries themselves — report those
upstream.
