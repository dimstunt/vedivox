# meeting-playback Specification

## Purpose

The meeting player: what it promises the user (which track plays, what the waveform draws, how
speed and seeking work, what happens on an output device change and on a link to a moment of
a meeting). The mechanisms stay in the code and tests.

## Requirements

### Requirement: The track choice belongs to the meeting

The track switcher (Mix / Mic / Sys) SHALL be shown only for a meeting that has a system
track. The track choice SHALL apply within the meeting: on moving to a meeting that does not
have the selected track, the player SHALL play the mix, not stay silent.

The choice used to live in the window and survived a move to a meeting without that track:
the user got a mute flat waveform and not a single button to get out (test
`AudioTrackClampTests`).

#### Scenario: A meeting without a system track

- **GIVEN** a meeting has only a microphone track
- **WHEN** the user opens it
- **THEN** there is no track switcher
- **AND** the microphone track plays

#### Scenario: Moving from Sys to a meeting without a system track

- **GIVEN** the Sys track is selected in the current meeting
- **WHEN** the user opens a meeting that has no system track
- **THEN** the mix plays
- **AND** there is no track switcher

### Requirement: The waveform is the meeting's timeline

The waveform SHALL show the levels of the selected track over the whole duration of the
meeting, tinted with the speaker's colour where the transcript knows who speaks. While the
levels are not computed yet or there is no audio, the waveform SHALL show flat dimmed bars of
the same size, with no error message. A click on the waveform SHALL seek to the matching
moment. "Not in transcript" stretches are drawn over the waveform; what they are and how they
appear is in `transcript-exclusion`.

#### Scenario: Levels are still being computed

- **WHEN** the user opens a meeting whose levels are not computed yet
- **THEN** flat dimmed bars stand in place of the waveform
- **AND** seeking by a click on them works

#### Scenario: A click on the waveform

- **GIVEN** playback is running
- **WHEN** the user clicks the waveform at two thirds of its length
- **THEN** playback continues from two thirds of the duration

### Requirement: Speed and seeking

The speed SHALL be chosen from the range 0.75×–3×, by step with buttons, with the slower and
faster keys (⌥[ and ⌥] by default, configurable) and from a menu; it SHALL apply at once to
running playback and SHALL reset to 1× when another meeting is opened. Space SHALL toggle play
and pause, and the ← and → arrows SHALL seek by a fixed step. Seeking during playback SHALL
keep playing from the new position; on pause it SHALL only move the position. At the end of
the file playback SHALL stop at the end.

#### Scenario: Changing the speed on the fly

- **GIVEN** playback is running at 1×
- **WHEN** the user presses the faster key
- **THEN** playback continues at 1.25× without stopping

#### Scenario: Seeking on pause

- **GIVEN** playback is paused
- **WHEN** the user presses →
- **THEN** the position moves one step forward
- **AND** playback does not start

#### Scenario: Speed when the meeting changes

- **GIVEN** the speed is 2×
- **WHEN** the user opens another meeting
- **THEN** the speed is 1×

### Requirement: Playback survives an output device change

When the output device changes during playback (headphones taken off, output switched), the
sound SHALL continue through the new device from the same position, without switching the
meeting. If playback is paused, a device change SHALL NOT start anything. A pause command from
the system (the AirPods ear sensor, headset buttons) the player SHALL carry out like any other
pause.

Before this, on an output change the audio engine stopped by itself, while the player showed
"playing" with no sound until the meeting was switched away and back.

#### Scenario: Headphones taken off during playback

- **GIVEN** playback is running in Bluetooth headphones
- **WHEN** the output moves to the built-in speakers
- **THEN** the sound continues from the speakers at the same position
- **AND** the play button still shows "playing"

#### Scenario: AirPods taken out of the ears

- **GIVEN** playback is running in AirPods with the ear sensor on
- **WHEN** the user takes the AirPods out
- **THEN** macOS sends a pause command, and playback pauses at the current position
- **AND** pressing Play continues playback through the new output device

#### Scenario: An output change on pause

- **GIVEN** playback is paused
- **WHEN** the output device changes
- **THEN** nothing plays
- **AND** the position is kept

### Requirement: A link to a moment of a meeting opens and plays on the first click

The link `vedivox://meeting/{id}?t={seconds}` SHALL open the meeting, seek to `t` and start
playback with one click, whichever meeting was open before. A repeated link to the meeting
already open SHALL seek and play without reloading the meeting.

Before this, with another meeting open, the first click only opened the right one, stopped;
only the second click played.

#### Scenario: A link while another meeting is open

- **GIVEN** meeting A is open
- **WHEN** the user clicks a link to meeting B with t=220
- **THEN** B is open and playback runs from 220 s
- **AND** meeting B is loaded once

#### Scenario: A link to the open meeting

- **GIVEN** meeting B is open
- **WHEN** the user clicks a link to B with t=300
- **THEN** playback runs from 300 s
- **AND** the meeting is not reloaded

#### Scenario: A link to the selected meeting from another section

- **GIVEN** meeting B is selected, and the window shows Settings or Speakers, or is closed
- **WHEN** the user clicks a link to B, or opens it from the command line
- **THEN** the window comes to the front and shows meeting B

### Requirement: vedivox:// links only open

The `vedivox://` scheme SHALL only open a meeting, at a moment if given
(`vedivox://meeting/<id>?t=<seconds>`). Links with the old `vox://` scheme SHALL open the same
way. Links of any other form, including ones that change data (import, reprocessing), SHALL
be ignored: actions on data are available only through the command socket.

This requirement exists because a link can come from a web page or a pasted note, and opening
a link is not the same as agreeing to a change of data.

#### Scenario: A link to a moment

- **WHEN** the link `vedivox://meeting/<id>?t=90` is opened
- **THEN** the main window shows the meeting at 1:30

#### Scenario: A link that changes data

- **WHEN** the link `vedivox://reprocess/<id>` is opened
- **THEN** the meeting does not change
