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

The Agents section SHALL keep two things apart: agents that read the meetings, and the summaries Vedivox itself asks an agent for (generated-notes). For the first it SHALL offer to copy the MCP configuration, the path of the `vedivox` command and the commands that install the Claude Code skills. Copying SHALL only put text on the clipboard and say that it did; it MUST NOT change the settings or files of another program. The paths SHALL be those of the commands inside the running app, the configuration SHALL be valid JSON, and a space or a quote in the path MUST NOT break the command in a shell.

#### Scenario: The app is in a folder with a space

- **GIVEN** Vedivox runs from `/Applications/My Apps`
- **WHEN** the user presses Copy command and pastes the text into a terminal with ` list` after it
- **THEN** the `vedivox` inside that app runs

#### Scenario: Copying

- **WHEN** the user presses Copy MCP configuration
- **THEN** the button says Copied for a moment, and no file is written
