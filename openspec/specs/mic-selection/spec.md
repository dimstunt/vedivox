# mic-selection Specification

## Purpose

Which microphone the app records from and how the choice in Settings applies to meeting
recordings and to dictation: with no side effects on system settings, and with a fallback
when the chosen device is not available.

## Requirements

### Requirement: The chosen microphone is used without changing system settings

The system SHALL capture audio from the microphone chosen in Settings and SHALL NOT change the
system default input device, neither during capture nor after it. The "System default" choice
means the current system input device.

Before this, the choice was applied by swapping the system default for the duration of the
recording: every other app got a different microphone for that time, and the default was
restored by an identifier that could go stale by the end of the recording. Worse, macOS itself
moves the system default to the headphones when output returns to them, and capture followed
it.

#### Scenario: A specific microphone is chosen

- **GIVEN** a specific microphone is chosen in Settings
- **AND** the system default input device is a different one
- **WHEN** capture runs
- **THEN** audio is recorded from the chosen microphone
- **AND** the system default input device did not change, during capture or after it

#### Scenario: "System default" is chosen

- **GIVEN** "System default" is chosen in Settings
- **WHEN** capture runs
- **THEN** audio is recorded from the current system input device

#### Scenario: The system default changes during capture

- **GIVEN** a specific microphone is chosen in Settings and capture runs
- **WHEN** the system default input device changes (for example, macOS moved it to the
  headphones on an output change)
- **THEN** capture keeps going from the chosen microphone

### Requirement: The microphone choice applies to dictation

Dictation SHALL record from the same microphone as the one chosen for meeting recordings.

Dictation used to ignore the choice and always recorded from the system default; to the user
this looked like a setting that worked every other time.

#### Scenario: Dictation with the chosen microphone

- **GIVEN** a specific microphone is chosen in Settings
- **WHEN** the user dictates
- **THEN** the dictation audio is recorded from the chosen microphone, not from the system
  default device

### Requirement: An unavailable chosen microphone does not block capture

If the chosen microphone is missing at the start or disappears during capture, the system
SHALL capture from the built-in microphone, or, if there is none, from the system default
input device, and SHALL write to the log that the chosen device is not available. A chosen
microphone that comes back SHALL again become the source of the meeting recording once it has
stayed connected for 2.5 seconds; dictation stays on the current microphone. Capture SHALL
NOT fail because the chosen microphone is missing.

#### Scenario: The chosen microphone is unplugged before the start

- **GIVEN** the microphone chosen in Settings is not in the system now
- **WHEN** the user starts a recording or dictation
- **THEN** capture starts from the built-in microphone
- **AND** the log says the chosen device is not available

#### Scenario: The chosen microphone disappears during capture

- **GIVEN** capture runs from the chosen microphone
- **WHEN** the device disappears from the system
- **THEN** capture continues from the built-in microphone
- **AND** the microphone track stays aligned in time with the rest of the recording
- **AND** the log says the chosen device is not available

#### Scenario: The chosen microphone comes back during a recording

- **GIVEN** the recording moved from the chosen microphone to the built-in one because the
  chosen one went away
- **WHEN** the chosen microphone is connected again and stays connected for 2.5 seconds
- **THEN** the recording continues from the chosen microphone

### Requirement: The microphone picker lists only real input devices

The list of microphones in Settings SHALL contain only physical and virtual input devices.
Aggregate devices, both those built by the user and the process's private aggregates that
Core Audio creates for capture (`CADefaultDeviceAggregate-<pid>-<n>`, the system capture
aggregate), SHALL NOT be shown, including when Settings is open during a recording or
dictation. If the saved choice points to an aggregate device, the picker SHALL show
"System default", and capture SHALL go from the system default input device. A saved choice
that is merely disconnected SHALL stay chosen and be shown as "<name> (unavailable)".

A private aggregate lives only while capture runs, its name means nothing to the user, and its
identifier changes with every launch: choosing such a device loses its meaning by the next
recording.

#### Scenario: Settings open during capture

- **GIVEN** a dictation or recording is in progress
- **WHEN** the user opens the list of microphones in Settings
- **THEN** the list has no `CADefaultDeviceAggregate-…` devices and no system capture
  aggregate
- **AND** the built-in microphone and Bluetooth, Continuity and virtual input devices are in
  the list

#### Scenario: The chosen microphone is unplugged when Settings opens

- **GIVEN** the microphone chosen in Settings is not in the system now
- **WHEN** the user opens Settings
- **THEN** the picker shows it as "<name> (unavailable)" and the choice stays
- **AND** once it is connected again, the next capture goes from it

#### Scenario: An aggregate device identifier is saved

- **GIVEN** an aggregate device identifier is saved in Settings
- **WHEN** the user opens Settings
- **THEN** the picker shows "System default"
- **AND** the next capture goes from the system default input device

### Requirement: A microphone order instead of a single choice

Settings → Recording SHALL have a "Microphone priority" toggle, off by default. When on, it
SHALL replace the single choice with an ordered list of every input device the system has
seen, and recording and dictation SHALL open the first connected device of the list.
"System default" SHALL be a row of the list; devices below it SHALL NOT be used, except the
built-in microphone as the last resort when the system default does not start. A new device
SHALL go to the end of the list: a real microphone before the trailing run of virtual
devices, a virtual one at the very end. A disconnected device SHALL stay in the list marked
"Unavailable", and the device a recording would open now SHALL be marked "Current". The order
SHALL change by dragging and by the Move Up / Move Down commands. When first turned on, the
list SHALL start with the microphone chosen before in the single choice.

This requirement exists because a user with several microphones that come and go had to
re-pick the single choice by hand every time.

#### Scenario: The first connected device

- **GIVEN** the list is "USB microphone, headphones, System default", and the USB microphone
  is unplugged
- **WHEN** a recording starts
- **THEN** it records from the headphones

#### Scenario: Below System default

- **GIVEN** the list is "System default, USB microphone"
- **WHEN** a recording starts
- **THEN** it records from the system default input device, and the USB microphone is not used

#### Scenario: Turning priority on

- **GIVEN** the single choice was the USB microphone
- **WHEN** the user turns microphone priority on
- **THEN** the list starts with the USB microphone

### Requirement: A recording follows the microphone order until it stops

With priority on, the order SHALL be taken at the recording start and followed until it
stops. When the current microphone goes away, the recording SHALL move at once to the next
connected device of the list. When a device higher than the current one is connected, the
recording SHALL move to it once it has stayed connected for 2.5 seconds; unplugging it before
then cancels the move. A device that did not start, or started and stayed silent, SHALL be
tried again before the end of the recording only when nothing else starts, until it is
replugged. Dictation SHALL NOT move to a device higher than the current one and changes the
microphone only when it is lost. Each move SHALL leave the microphone track single and
aligned in time: a short stretch of silence at the point of the move.

This requirement exists because Bluetooth devices flicker while they connect, and a move in
the middle of a dictated phrase breaks the phrase.

#### Scenario: A microphone higher than the current one is connected

- **GIVEN** a recording runs from the built-in microphone, and the USB microphone is higher in
  the list
- **WHEN** the USB microphone is connected and stays connected for 2.5 seconds
- **THEN** the recording moves to it
- **AND** the microphone track stays single and aligned in time

#### Scenario: The current microphone goes away

- **GIVEN** a recording runs from the first device of the list
- **WHEN** the device is unplugged
- **THEN** the recording continues at once from the next connected device

#### Scenario: Dictation

- **GIVEN** a dictation is in progress
- **WHEN** a microphone higher than the current one in the list is connected
- **THEN** the dictation continues from the current microphone

### Requirement: Without microphone access a recording does not start

If Vedivox has no access to the microphone, the recording start SHALL refuse before the
meeting is created, with a reason that names the place in System Settings where access is
given. The system SHALL NOT record silence instead of the voice.

This requirement exists because without access the input device still opens and delivers
digital silence: the timer ran, the icon was lit, and meetings came out without the owner's
voice.

#### Scenario: Access revoked

- **GIVEN** Vedivox's access to the microphone is revoked in System Settings
- **WHEN** the user starts a recording
- **THEN** the recording does not start and no meeting is created
- **AND** the message names System Settings → Privacy & Security → Microphone
