# settings-screen Specification

## Purpose
Where the app settings live and how one gets to them: settings have one screen, and every way in (the main window sidebar, the app menu, ⌘,) leads to it instead of opening a copy.

## Requirements

### Requirement: Settings have one screen

App settings SHALL be shown only in the Settings section of the main window. A separate settings window SHALL NOT exist, so two instances of the settings screen cannot be open at once, and screen state not kept in the settings (the selected section, the lists of devices and calendars, the launch-at-login status) cannot differ between instances.

#### Scenario: The menu item and the sidebar lead to one place

- **GIVEN** the main window is open on the Settings section
- **WHEN** the user chooses Vedivox → Settings… in the menu or presses ⌘,
- **THEN** no second settings window appears; the main window stays on the Settings section and comes to the front

### Requirement: The menu and ⌘, open the settings section of the main window

The app menu item Settings… and the ⌘, shortcut SHALL switch the main window to the Settings section and bring it to the front, activating the app. If the main window is closed, it SHALL open again right on the Settings section; if it is minimized, it SHALL be restored. A second main window SHALL NOT be created.

#### Scenario: The main window is open on another section

- **GIVEN** the main window shows a meeting and is behind another app's window
- **WHEN** the user presses ⌘, in Vedivox (or chooses Vedivox → Settings…)
- **THEN** the main window comes to the front and shows the Settings section

#### Scenario: The main window is closed

- **GIVEN** the user closed the main window, and Vedivox keeps running (the menu bar icon)
- **WHEN** they choose Vedivox → Settings…
- **THEN** one main window opens, right on the Settings section

#### Scenario: Back from settings

- **GIVEN** the main window showed a meeting, and the user opened settings with ⌘,
- **WHEN** they press back in the toolbar
- **THEN** the main window returns to that meeting

### Requirement: Settings sections are grouped by user tasks

The settings screen SHALL consist of the sections General, Recording, Meetings, Transcript, Dictation, My Voice, Shortcuts, Storage, Privacy, Agents and About, in this order. Recording SHALL hold the microphone, the live transcript and the apps not recorded in system audio; Meetings, meeting detection, its reminders and calendars; Transcript, what is hidden from the transcript (mute, "Not in transcript", foreign voices) and speech recognition with the diarization choice and the vocabulary; Storage, disk usage and the debug log; About, the version and the update check. Privacy SHALL show in one list every macOS permission Vedivox uses (microphone, system audio, Accessibility, calendars, notifications, automation of browsers for Google Meet and Telemost calls), each with an action that opens System Settings. Moving a setting to another section SHALL NOT change its value. The screen SHALL NOT show toggles that do nothing, and values of removed settings left over for the user SHALL NOT affect anything.

This requirement exists because the settings had grown into sections in the order they appeared, not by where the user looks for them; the telemetry and crash report toggles were always off and never turned on.

#### Scenario: An update keeps the values

- **GIVEN** the user has hiding speech while muted turned off
- **WHEN** they install the version with the new sections
- **THEN** this toggle is off in Settings → Transcript

#### Scenario: The permissions list

- **GIVEN** Vedivox has no Accessibility permission
- **WHEN** the user opens Privacy
- **THEN** the Accessibility row shows that the permission is missing and lets the user open System Settings

### Requirement: The sections are a row of tabs

The sections SHALL stand above the settings as one row of tabs, each with an icon and a label. All of them SHALL fit at the narrowest width of the main window with the widest sidebar, without scrolling and with whole labels. The open tab SHALL be marked by more than color and reported as selected to VoiceOver, and every tab SHALL be reachable from the keyboard as any other button.

#### Scenario: The narrowest window

- **GIVEN** the main window is at its smallest width and the sidebar at its largest
- **WHEN** the user opens Settings
- **THEN** all eleven tabs are visible with their full labels

### Requirement: Settings stand in cards, and two choices are pictures

The settings of a section SHALL be grouped in cards: a title in sentence case, one row for each setting, and an explanation of the whole group under the card. The theme (General) and what happens to background sound (Dictation, While dictating) SHALL be chosen by pictures. The chosen picture SHALL be marked by more than color and reported as selected to VoiceOver.

#### Scenario: Choosing a theme

- **WHEN** the user presses the Dark picture in General
- **THEN** the app turns dark at once, and that picture has the ring and the semibold title

### Requirement: The Agents section separates reading from sending

The Agents section SHALL keep two things apart: agents that read the meetings, and the summaries Vedivox itself asks an agent for (generated-notes). That an agent sees the text of the meetings and can edit them SHALL be said above the tiles that connect it.

#### Scenario: Before the first click

- **WHEN** the user opens Agents
- **THEN** the text about what an agent sees and can change stands above the tiles, and nothing has been added yet

### Requirement: An agent is connected in one click

The section SHALL have a tile for Claude Code, the Claude app and Codex, each with its state read from that agent's settings when the section opens and after every action: Add, Added, Update (the path of another copy of our server), Try again (Claude Code has the server but not the skills), Name in use (a server that is not ours), No answer (the agent did not say what it has), or Not on this Mac, which cannot be pressed. Add and Update SHALL set the agent up without further steps; a click on Added SHALL only open a line with a Remove button, and that button removes. A tile whose command runs SHALL be busy and SHALL NOT start it again, and a command SHALL have a time limit. What happened and what to do next SHALL stand under the tiles and be announced to VoiceOver.

Claude Code is Added only with both the MCP server and the skills; the skills count from a Vedivox plugin of any marketplace or as copies, and Remove SHALL take only the plugin that Vedivox installs and name what stays. Our server under the name from before the rename SHALL count as connected, be updated under that name and be removed like the other. When an agent does not say which servers it has, nothing SHALL be added or removed, and the error is shown. A tile SHALL carry the icon of the agent's app when that app is on this Mac, and a system symbol otherwise.

For the Claude app only the `vedivox` key of `mcpServers` SHALL change: the rest, the permissions and a link in place of the file stay, a copy is kept, the write is atomic, and a file of another shape MUST NOT be changed. An entry or a file of another program MUST NOT be replaced or removed. Nothing SHALL be added while the app runs from a read-only volume, and the section says why. For other agents the section SHALL offer to copy the MCP configuration as valid JSON.

#### Scenario: Half of Claude Code

- **GIVEN** the MCP server was added and the skills could not be downloaded
- **WHEN** the command ends
- **THEN** the message says which half is there, the tile says Try again, a click does only the missing half, and Remove under the tiles takes away the half that is there

#### Scenario: The settings file of Claude is broken

- **WHEN** the user presses Claude and `claude_desktop_config.json` is not valid JSON
- **THEN** the file stays as it was, and the message says so and how to correct it

### Requirement: The vedivox command is installed from the section

Install SHALL link `~/.local/bin/vedivox` to the command inside the running app and then say Installed. A file or link of another program under that name MUST NOT be replaced. When the user's terminal does not look in that folder, the message SHALL say so and give the line to add.

#### Scenario: Another program has the name

- **GIVEN** `~/.local/bin/vedivox` is not ours
- **WHEN** the user presses Install
- **THEN** it stays as it was, and the message says why
