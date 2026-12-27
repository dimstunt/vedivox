# recording-timeline Specification

## Purpose

The recording's timeline: the microphone and system audio tracks match the real time of the
recording, silence in them sits only where there really was no sound, and a loss of microphone
frames is noticed within seconds, not tens of seconds.

## Requirements

### Requirement: The system track is not longer than the recording

The length of the system track SHALL equal the real duration of the recording to within a
second, however many times the output device changed during the recording and whenever the
first frames arrived, including when no frames arrived at all. Silence at the start of the
track SHALL be written exactly once, for the time from the recording start to the first frame
of the stream; the tail from the last frame to the stop SHALL be written as silence. Inside
the stream, silence SHALL be written only for a real gap between neighbouring frames, bounded
by the time elapsed on the clock (with a tolerance for scheduler jitter), not by the device
counter. The microphone permission dialog SHALL be answered before the recording's start
moment, and its time SHALL NOT go into either track. The system audio permission is asked
ahead, in the welcome wizard; without it macOS gives the tap pure silence, so the system track
is silent rather than missing.

#### Scenario: The stream starts with a negative counter

- **GIVEN** a recording has started and the first frame of system audio came late
- **AND** the frame counter of the first callback is negative, and the next callback comes
  30 ms later
- **THEN** silence for the time before the first frame is written at the start of the track
  once
- **AND** after the stop the system track is as long as the microphone track ± 1 s

#### Scenario: Several output changes in one recording

- **GIVEN** a recording with system audio is in progress
- **WHEN** the output switches four times between Bluetooth headphones and the speakers
- **THEN** the system track is as long as the microphone track ± 1 s
- **AND** each written stretch of silence is bounded by the real time between neighbouring
  frames on the clock (with a tolerance for scheduler jitter)

#### Scenario: A quiet meeting with no output changes

- **GIVEN** a recording is in progress, nothing plays in the system and the output device
  does not change
- **WHEN** the recording stops after 60 s
- **THEN** the system track is 60 s ± 1 s long, not empty

#### Scenario: The microphone permission is asked before the first frame

- **GIVEN** the recording start waits for an answer to the system microphone permission dialog
- **WHEN** permission is given
- **THEN** the dialog's time is written into neither track
- **AND** both tracks start from the moment after the dialog was answered

### Requirement: Holes in the microphone track on a device change are bounded

When microphone capture is rebuilt after a configuration change notification, the loss of
sound SHALL NOT exceed 1.5 s per change (about 0.7 s of that is the delay of the notification
itself from the system, outside the app's control). Frames stopping without a notification
SHALL be detected no later than 1.5 s after the last frame, after which capture is rebuilt.
In both cases all the time without frames, including the start of the new capture, SHALL be
filled with silence by the clock so the track stays aligned. A burst of notifications SHALL
lead to one rebuild. The requirement covers dictation too: it is the same capture.

Before this, frames stopping was noticed by comparing a counter every 3 s and took two
checks, so a silent death of the engine (output moving to Bluetooth headphones) cost 5–6 s of
speech; and the time from a rebuild to the first frame of the new capture was not filled with
silence, so the track drifted by 0.15–0.25 s per rebuild.

#### Scenario: A rebuild on a notification

- **GIVEN** a recording with a bound microphone is in progress, and the user counts aloud at
  one number per second
- **WHEN** the output switches to the built-in speakers and capture gets a configuration
  change notification
- **THEN** the microphone track has no more than 1.5 s of zeros for this change
- **AND** after the change the track length matches real time ± 0.3 s

#### Scenario: Frames stop silently

- **GIVEN** a recording is in progress and microphone frames are arriving
- **WHEN** frames stop arriving without a notification
- **THEN** capture is rebuilt within 1.5 s
- **AND** the track is padded with silence for all the time without frames, and its length
  matches the real time of the recording ± 0.3 s
- **AND** there is no false rebuild in the first 2 s after capture starts or is rebuilt
- **AND** the log says how long each step of the rebuild took

#### Scenario: Another app's call starts or ends during a recording

- **GIVEN** a recording is in progress
- **WHEN** another app starts or stops using a microphone
- **THEN** the log names the apps that use one now, within a few seconds
- **AND** an answer Core Audio took 0.5 s or longer to give is in the log with its time

#### Scenario: A burst of notifications

- **GIVEN** a recording is in progress
- **WHEN** several configuration change notifications arrive within a fraction of a second
- **THEN** capture is rebuilt once

#### Scenario: The recording stops while no frames arrive

- **GIVEN** microphone frames have stopped arriving
- **WHEN** the user stops the recording before capture is rebuilt
- **THEN** the microphone track is padded with silence up to the stop
- **AND** its length matches the real time of the recording ± 0.3 s

### Requirement: The tracks start at one moment

The microphone and system tracks of one recording SHALL count from one start moment. The
offset of the same speaker sound between the system and microphone tracks SHALL be stable
from recording to recording (a spread of no more than 20 ms on the same output device and
microphone) and SHALL be explained by device latencies and acoustics, not by the moment the
captures started. This SHALL hold whichever track got frames first.

Before this, each track counted from its own moment, and the microphone track also did not
fill a gap shorter than 0.25 s before its first frame; the tracks diverged by 0.12 s in one
recording, and the amount depended on how fast the start was.

#### Scenario: Speaker sound in both tracks

- **GIVEN** a recording started in silence, with the built-in speakers as output
- **WHEN** 5 s later a short sound plays in the speakers
- **THEN** the offset of that sound between the system and microphone tracks differs by no
  more than 20 ms across three recordings in a row

#### Scenario: The microphone started fast

- **GIVEN** the first microphone frame came less than 0.25 s after the recording start
- **THEN** the position of the first frame in the microphone track matches the time from the
  recording start, not zero

### Requirement: System capture stopping mid-recording recovers

If system capture callbacks stop arriving, after the recording start or in the middle of it,
the system SHALL notice it no later than 2.5 s after the last callback (or the start) and
rebuild system capture; the first frame of the new stream SHALL arrive no later than 3.5 s
after the last callback of the old one, with a working audio server. The time without frames
SHALL be filled with silence by the clock exactly once, so that the system track is as long as
the real duration of the recording ± 1 s. While rebuilding fails, retries SHALL come less
often with each failure (exponentially, no more often than every 0.5 s and no less often than
every 30 s), and the pace SHALL return to base only when callbacks flow again. Stopping the
recording during the outage SHALL write the tail as silence up to the stop. Silence in the
system and a change of output device SHALL NOT count as callbacks stopping and SHALL NOT
cause a rebuild.

#### Scenario: System capture stopped mid-recording

- **GIVEN** a recording is in progress and system capture callbacks are arriving
- **WHEN** callbacks stop arriving without the recording being stopped
- **THEN** within 2.5 s capture is rebuilt, and the log has a line with the words
  "system watchdog"
- **AND** after the stop the system track is as long as the microphone track ± 1 s, and the
  outage is filled with silence once

#### Scenario: Callbacks did not start after the start

- **GIVEN** a recording has started and there is no system capture callback
- **WHEN** 2 s have passed
- **THEN** capture is rebuilt, and the start silence is written once, from the start to the
  first frame of the new stream

#### Scenario: Rebuilding fails

- **GIVEN** callbacks stopped and the rebuild ended with an error
- **WHEN** the error repeats
- **THEN** the interval between attempts doubles up to 30 s
- **AND** there is no false repeated rebuild in the first 2 s after each attempt
- **AND** after the first successful attempt with callbacks the pace is base

#### Scenario: Silence and an output change cause no rebuild

- **GIVEN** a recording is in progress and nothing plays in the system for a long time
- **WHEN** the output switches between the built-in speakers and Bluetooth headphones
- **THEN** system capture is never rebuilt, and the log has no watchdog lines about callbacks
  stopping

#### Scenario: A manual rebuild

- **GIVEN** a recording is in progress and callbacks are arriving
- **WHEN** the operator asks for a capture rebuild by hand (the `systemWatchdogRebuild` key in
  `defaults`)
- **THEN** capture is rebuilt, the system track has sound before and after, and the track is
  as long as the microphone track ± 1 s

### Requirement: Stop works while the microphone is still opening

A stop requested before the microphone has opened SHALL take effect as soon as it has: the
recording SHALL stop and be processed as usual. Until then the Stop button SHALL be disabled and
say "Stopping…". The window SHALL NOT show a running recording when nothing is being recorded.

This requirement exists because opening takes seconds on some devices, and a stop in that time
used to end the capture while the timer went on over nothing.

#### Scenario: Stop right after the start

- **GIVEN** a recording was started and the microphone is still opening
- **WHEN** the user presses Stop
- **THEN** the button says "Stopping…"
- **AND** the recording stops once the microphone has opened, and the timer does not go on

#### Scenario: The microphone does not open

- **GIVEN** Stop was pressed while the microphone was opening
- **WHEN** the microphone fails to open
- **THEN** the start ends with its error, and no recording is shown

### Requirement: Marks, live text and the length use the clock of the tracks

Call mute periods, the "not in transcript" toggle, dictations, live text and the length of a
meeting SHALL count from the start moment of its tracks, and SHALL NOT count the time the Mac
slept, as the tracks do not.

This requirement exists because they used to count wall time from the moment the microphone had
opened: marks were off by the opening and by every sleep, and hid the wrong words.

#### Scenario: A microphone that opens slowly

- **GIVEN** the microphone took 4 s to open at the start of a recording
- **WHEN** the owner mutes in the call and unmutes a minute later
- **THEN** the microphone-track speech hidden is what was said between those two moments

#### Scenario: The Mac slept during the recording

- **GIVEN** the Mac slept for ten minutes in the middle of a recording
- **WHEN** the owner dictates after the wake-up, and the recording stops
- **THEN** the dictation is marked where it is in the microphone track
- **AND** the length of the meeting does not include the ten minutes

#### Scenario: Live text without headphones

- **GIVEN** the call plays through the speakers, and the microphone took seconds to open
- **WHEN** the live text of the microphone is recognised
- **THEN** the repeat of the call is looked for at the same moments of both tracks

### Requirement: A disk that stops taking the audio is noticed and does not shift the tracks

When a write of either track fails, or takes only a part of the frames, the user SHALL be told
while the recording runs: a banner in the window, a line in the menu bar and one notification
per recording. The cause SHALL be named by the free space on the disk, not by the text of the
error, which does not name it. The log SHALL get one line when writes start to fail and one when
they work again, not one per buffer. What was written before SHALL stay readable. When writes
work again, silence SHALL take the place of what was lost, so that everything after it sits where
it was said and the two tracks stay in step; the system track SHALL pay a long debt in parts, not
in one callback of the device. A track SHALL go on once there is room for a minute of it, however long
the disk was full: the silence it owes SHALL give its blocks back as it is written. On a volume
where files cannot have holes that silence takes room, and the track SHALL wait for room for it
and as much again. The warning SHALL say how much to free. Losses of any length SHALL be made up, the shortest too. A microphone whose frames
the disk refuses SHALL NOT be treated as a silent one. The meeting SHALL need attention
afterwards, with a reason of its own.

When a recording starts with room for less than two hours of both tracks, counting what macOS
clears by itself, the user SHALL be told
how much fits before the devices open. The recording SHALL start all the same.

#### Scenario: The disk fills up and is cleared during a recording

- **GIVEN** a recording is in progress and the disk has no space left
- **THEN** a warning appears within 5 s
- **WHEN** space is freed
- **THEN** the recording goes on by itself and the warning goes away
- **AND** both tracks are as long as the recording ± 1 s, with silence where the audio was lost
- **AND** the meeting ends up needing attention

#### Scenario: A little space is freed after a long time

- **GIVEN** the disk has been full for an hour of a recording
- **WHEN** 100 MB are freed
- **THEN** on APFS the recording goes on within seconds, and the hour of silence takes no more
  than a few megabytes
- **AND** on a volume without holes in files they are not filled with silence, and the warning
  stays with the amount still to free

#### Scenario: Many short failures

- **WHEN** the disk refuses writes twenty times for 0.2 s during a recording
- **THEN** both tracks are still as long as the recording ± 0.1 s

#### Scenario: The recording stops while the disk is still full

- **WHEN** the recording is stopped before any space is freed
- **THEN** what was written before the disk filled up can be read

#### Scenario: Two warnings at once

- **GIVEN** the disk is full and the call audio is silent
- **WHEN** the call is heard again
- **THEN** the menu bar still says that the recording is not being saved

#### Scenario: Little space at the start

- **GIVEN** the disk has room for 40 minutes of recording
- **WHEN** a recording is started from the window, the menu bar, the hotkey or the command line
- **THEN** a warning names how much fits
- **AND** the recording starts
