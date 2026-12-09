# system-capture-exclusion Specification

## Purpose
Which apps stay out of the system track of a meeting recording: the user keeps
a list of excluded apps, so sound that is already in the microphone track, or
does not belong to the meeting, is not recorded a second time.

## Requirements

### Requirement: Apps on the exclusion list stay out of the system track

Sound from the processes of an app on the exclusion list SHALL NOT reach the
system track of a recording, whether the app was running before the recording
started or launched or first made a sound during it. Helper processes of the
app, whose bundle id starts with the app's bundle id and a dot, SHALL be
excluded with it. The microphone track SHALL NOT depend on the list.

This requirement exists because an app that feeds a virtual microphone
(OBS → BlackHole) writes the user's voice into both the mic and the system
track at once, and the transcript repeats every phrase.

#### Scenario: A virtual microphone fed by an app on the list

- **GIVEN** BlackHole is the selected microphone, OBS outputs into it, and OBS is on the exclusion list
- **WHEN** the user speaks during a recording
- **THEN** their voice is in the microphone track
- **AND** it is not in the system track

#### Scenario: An app on the list makes a sound mid-recording

- **GIVEN** a recording is running and an app on the exclusion list has not made a sound yet
- **WHEN** it plays a notification sound
- **THEN** the system track stays silent for that sound

#### Scenario: The list is empty

- **GIVEN** the user removed every app from the list
- **WHEN** a recording runs
- **THEN** the system track holds the sound of every process except Vedivox itself and the system sound daemon, as before the list existed

### Requirement: The other side's sound is kept

Exclusion SHALL affect only the processes of apps on the list. Sound from all
other apps, the call client included, SHALL reach the system track as it does
with no exclusions.

#### Scenario: A call while OBS is excluded

- **GIVEN** OBS is on the exclusion list and running
- **WHEN** the other side speaks in Zoom or in a browser
- **THEN** their voice is in the system track

### Requirement: The user manages the exclusion list

Settings → Recording SHALL have a list of apps excluded from system capture
("Not recorded in system audio"): each is shown with its icon and name, an app
is added by picking it ("Add App…", no typing of bundle ids), and removed with
one button. By default the list SHALL contain OBS; this is a setting value, not
a rule in code, and it is removed like any other entry. An install that existed
before this change SHALL keep the list it had (by the previous default, OBS and
cmux). An app that is not on the machine SHALL be shown by its bundle id and
removed the same way. A change to the list SHALL apply from the next recording
without relaunching Vedivox.

#### Scenario: Adding an app

- **WHEN** the user adds an app through the app picker
- **THEN** a row with its icon and name appears in the list
- **AND** the next recording has none of its sound in the system track, without relaunching Vedivox

#### Scenario: Removing the default entry

- **WHEN** the user removes OBS from the list
- **THEN** OBS does not come back to the list after Vedivox is relaunched
- **AND** OBS sound reaches the system track of the next recording again

#### Scenario: An earlier install

- **GIVEN** an install whose list holds OBS and cmux by the previous default
- **WHEN** the user installs the new version
- **THEN** OBS and cmux stay on the list

### Requirement: The log explains what is excluded

Every time system capture is built, the log SHALL list the excluded processes
with their bundle ids and the reason for exclusion (Vedivox itself, the system
sound daemon, the user's list), and the apps on the list that are not among
the current processes. A process excluded during a recording SHALL be logged
at the moment it is excluded.

#### Scenario: Recording starts with OBS on the list

- **GIVEN** OBS is running and on the list, and cmux is on the list but not running
- **WHEN** a recording starts
- **THEN** the log names OBS as excluded by the user's list
- **AND** the log names cmux as not among the processes
