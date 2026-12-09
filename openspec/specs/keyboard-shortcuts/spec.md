# keyboard-shortcuts Specification

## Purpose
Vedivox keyboard shortcuts: the global key that starts and stops a meeting
recording from any app, and reassigning shortcuts by the user, protected
against conflicts.

## Requirements

### Requirement: A global shortcut starts and stops a meeting recording

On a press of the global recording shortcut the system SHALL start a meeting
recording if none is running, and stop it if one is, whichever app is active
and whether or not the Vedivox window is open. A recording started by the
shortcut SHALL get its title, calendar event and series the same way as a
recording started from the menu bar menu: from the detected meeting, if there
is one. While the previous meeting is being processed, a press SHALL start a
new recording. The default shortcut is ⌘⇧1, and the "not in transcript"
shortcut is ⌃⇧⌘1. An install where shortcuts were already set SHALL keep its
own.

#### Scenario: Start from another app

- **GIVEN** no recording is running, another app is active, the Vedivox window is closed
- **WHEN** the user presses the recording shortcut
- **THEN** a meeting recording starts, and the menu bar icon shows the recording

#### Scenario: Stop with the same shortcut

- **GIVEN** a meeting recording is running
- **WHEN** the user presses the recording shortcut
- **THEN** recording stops and the meeting goes to processing

#### Scenario: Title from the detected meeting

- **GIVEN** Vedivox detected a meeting from the calendar
- **WHEN** the user starts recording with the shortcut
- **THEN** the meeting gets its title and series, as when started from the menu bar menu

#### Scenario: Start while the previous meeting is processing

- **GIVEN** the previous meeting is still being processed
- **WHEN** the user presses the recording shortcut
- **THEN** a new recording starts, and processing of the previous one continues

### Requirement: The recording shortcut works during a dictation too

While a dictation is running, recording or being recognized, a press of the
meeting recording shortcut SHALL start or stop a meeting recording just as
without a dictation, and SHALL NOT affect the dictation. Until 2026-10-07 a
press during a dictation was ignored: a meeting could not be stopped with the
hotkey, and the silence looked like a broken key.

#### Scenario: Stop during a dictation

- **GIVEN** a meeting recording and a dictation are both running
- **WHEN** the user presses the meeting recording shortcut
- **THEN** the meeting recording stops
- **AND** the dictation goes on and inserts its text as usual

### Requirement: A failed start from the shortcut is reported

If a recording started by the global shortcut did not start, the system SHALL
show a notification with the reason: the Vedivox window may not be in front of
the user, and silence is indistinguishable from a broken key.

#### Scenario: Capture did not start

- **GIVEN** the microphone is unavailable
- **WHEN** the user presses the recording shortcut
- **THEN** a notification says that recording did not start, with the reason

### Requirement: Vedivox shortcuts are reassigned in Settings

The system SHALL let the user, in Settings → Shortcuts, set their own
shortcut, clear a shortcut and restore the default shortcuts for each of the
commands: Start / Stop Recording, Dictation, Hold to Dictate, Exclude from
Transcript (global); Quick Search, Find, Import Recording, Export to Markdown,
Reveal in Sidebar, Inspector, Back, Forward (in the window); Slower, Faster
(player). A new shortcut SHALL take effect at once, without restarting
Vedivox, and SHALL persist between launches. Menus SHALL show the shortcuts in
effect for their items.

#### Scenario: Changing a global shortcut

- **WHEN** the user gives the recording shortcut another combination
- **THEN** recording starts and stops with the new combination, and the old one no longer does anything

#### Scenario: Changing a window command shortcut

- **WHEN** the user gives Import Recording another combination
- **THEN** the menu item shows the new combination and fires on it

#### Scenario: Shortcut cleared

- **WHEN** the user clears a command's shortcut
- **THEN** the command is available only with the mouse, and the combination no longer does anything in Vedivox

#### Scenario: Restoring defaults

- **WHEN** the user presses Restore Defaults
- **THEN** all reassignable commands work with their default shortcuts again

### Requirement: A conflicting shortcut is not saved silently

The system SHALL NOT save a shortcut already assigned to another Vedivox
command, and SHALL say which command it belongs to. The exception is
Dictation and Hold to Dictate, which MAY share one key (a tap toggles, a hold
talks). A shortcut taken by the system SHALL be saved only after the user
explicitly confirms it.

#### Scenario: Another Vedivox command's shortcut

- **GIVEN** Dictation is on ⌘⇧2
- **WHEN** the user tries to assign ⌘⇧2 to Start / Stop Recording
- **THEN** the shortcut is not saved, and the message names Dictation

#### Scenario: Dictation and Hold to Dictate share a key

- **GIVEN** Dictation is on ⌘⇧2
- **WHEN** the user assigns ⌘⇧2 to Hold to Dictate
- **THEN** the shortcut is saved

#### Scenario: System shortcut

- **WHEN** the user assigns a shortcut taken by the system
- **THEN** the system warns, and saves it only after confirmation

### Requirement: Keys without modifiers and meeting deletion are fixed

Control keys without modifiers (Space, ←/→, Esc, Return in dialogs) and ⌘⌫
for deleting a meeting SHALL stay fixed, and Settings SHALL list them
separately from the reassignable ones.

#### Scenario: The list in Settings

- **WHEN** the user opens the Shortcuts section of Settings
- **THEN** reassignable shortcuts are shown with controls for recording a new combination
- **AND** fixed ones are listed separately, with the keys in effect
