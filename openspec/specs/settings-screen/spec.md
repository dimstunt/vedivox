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

The settings screen SHALL consist of the sections General, Recording, Meetings, Transcript, Dictation, My Voice, Shortcuts, Storage, Privacy & Permissions and About. Recording SHALL hold the microphone, the live transcript and the apps not recorded in system audio; Meetings, meeting detection, its reminders and calendars; Transcript, what is hidden from the transcript (mute, "Not in transcript", foreign voices) and speech recognition with the diarization choice and the vocabulary; Storage, disk usage and the debug log; About, the version and the update check. Privacy & Permissions SHALL show in one list every macOS permission Vedivox uses (microphone, system audio, Accessibility, calendars, notifications, automation of browsers for Google Meet and Telemost calls), each with an action that opens System Settings. Moving a setting to another section SHALL NOT change its value. The screen SHALL NOT show toggles that do nothing, and values of removed settings left over for the user SHALL NOT affect anything.

This requirement exists because the settings had grown into sections in the order they appeared, not by where the user looks for them; the telemetry and crash report toggles were always off and never turned on.

#### Scenario: An update keeps the values

- **GIVEN** the user has hiding speech while muted turned off
- **WHEN** they install the version with the new sections
- **THEN** this toggle is off in Settings → Transcript

#### Scenario: The permissions list

- **GIVEN** Vedivox has no Accessibility permission
- **WHEN** the user opens Privacy & Permissions
- **THEN** the Accessibility row shows that the permission is missing and lets the user open System Settings
