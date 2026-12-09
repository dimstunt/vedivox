# audio-footprint Specification

## Purpose

What the app holds in the system audio server and when it lets go: capture resources live
exactly as long as capture runs, and playback holds the device only while it sounds.

## Requirements

### Requirement: A failed capture start leaves no resources

If a recording start does not succeed at any step, the system SHALL release everything it
managed to create in the audio server: the tap, the aggregate device, the IO proc, the event
listeners. The state of the audio server after a failed start SHALL NOT differ from the
state before it.

This requirement exists because rollback used to exist only for a fully successful start:
stopping is guarded by a flag set as the last step, and an error at any step between
creating the tap and that flag left everything created hanging until the process ended.

#### Scenario: An error after the tap is created

- **GIVEN** the tap is created
- **WHEN** creating the aggregate device or starting IO fails
- **THEN** the tap and everything created after it are destroyed
- **AND** the error is reported to the caller
- **AND** the process has no tap

#### Scenario: The microphone did not start after system capture

- **GIVEN** system capture has started
- **WHEN** microphone capture fails
- **THEN** system capture stops
- **AND** the recording start fails

#### Scenario: The meeting could not be saved

- **GIVEN** audio capture has started
- **WHEN** saving the meeting to the database fails
- **THEN** capture stops
- **AND** the user sees an error, not a recording in progress

### Requirement: Audio event listeners are removed together with capture

A listener for system audio events installed for the duration of capture SHALL stop
receiving events once capture stops. The number of active listeners SHALL NOT grow with the
number of recordings over the life of the process.

#### Scenario: A device change during a recording after several recordings

- **GIVEN** the process has already made several recordings
- **AND** one more is in progress
- **WHEN** the system output device changes
- **THEN** the log has exactly one message about the device change

#### Scenario: A device change with no recording

- **GIVEN** the process has made several recordings
- **AND** none is in progress
- **WHEN** the system output device changes
- **THEN** the log has no messages about the device change

### Requirement: System capture is not tied to an output device

The system SHALL capture system audio regardless of which output device is selected when the
recording starts and what it changes to along the way. For system capture the system SHALL NOT
hold IO on any real output device, neither Bluetooth nor built-in.

Capture tied to the output at start holds an IO context on the headphones for the whole
recording; when macOS switches their profile (the system input jumped to the headphones), the
audio server overloads, and this is the second path of the coreaudiod storm, not closed by
binding the microphone. Tying it to the built-in speakers holds them for the whole recording
and, on a Mac without built-in output, falls back to the current output.

#### Scenario: A recording started with output to Bluetooth headphones

- **GIVEN** the output device is Bluetooth headphones
- **WHEN** a recording is in progress and sound plays in the headphones
- **THEN** the system track contains that sound
- **AND** the process has no IO on the headphones

#### Scenario: The output changes during a recording

- **GIVEN** a recording is in progress and sound plays in the headphones
- **WHEN** the output switches to the built-in speakers and back to the headphones
- **THEN** the system track contains sound before and after the switch
- **AND** no IO on the headphones appears in the process
- **AND** capture is not rebuilt

#### Scenario: Silence during a recording

- **GIVEN** a recording is in progress and nothing plays in the system
- **THEN** no real output device is held by the Vedivox process

### Requirement: Playback holds the device only while it sounds

Opening a meeting SHALL NOT start audio output. Audio output SHALL start when playback starts
and SHALL stop on pause and at the end of the file; the position and the selected track are
kept.

#### Scenario: A meeting is open, playback not started

- **WHEN** the user opens a meeting
- **THEN** audio output is not running
- **AND** the playback controls are available

#### Scenario: Pause

- **GIVEN** playback is running
- **WHEN** the user pauses
- **THEN** audio output is stopped
- **AND** resuming starts from the pause position

#### Scenario: End of file

- **WHEN** playback reaches the end
- **THEN** audio output is stopped

#### Scenario: The meeting being recorded is open

- **GIVEN** a recording is in progress
- **WHEN** the meeting being recorded is open in the window
- **THEN** apart from capture, the process holds no audio devices

### Requirement: Recording does not stop other apps from opening audio

While a recording is in progress, another app SHALL open the microphone and the output just
as without a recording: connecting audio waits neither for the first sound in the system nor
for the recording to stop. This SHALL hold whatever order the app opens input and output in,
and at any moment of the recording, including the first seconds after a start in complete
silence.

Before this, while nothing had sounded in the system since the recording started, an app that
opened the microphone first (Zoom on "Join with computer audio") waited for the audio server,
got a timeout every 14 s and did not connect until the recording stopped.

#### Scenario: Joining a call in silence right after the recording starts

- **GIVEN** a recording has started and nothing plays in the system
- **WHEN** 1–2 s later Zoom connects audio and opens the microphone first
- **THEN** Zoom gets no audio server timeouts (`the server failed to start`) and its audio
  works within 3 s

#### Scenario: The recording is restarted in the middle of a call

- **GIVEN** Zoom is in a call with audio, and the recording is stopped and a new one started
  at once
- **WHEN** Zoom reconnects audio
- **THEN** Zoom gets no audio server timeouts
- **AND** system capture of the new recording gets its first frame within 0.5 s of the
  recording start

#### Scenario: The app opens output first

- **GIVEN** a recording has started and nothing plays in the system
- **WHEN** an app starts output first and then the microphone
- **THEN** both connect as they do without a recording

### Requirement: An idle tap does not live longer than a few seconds

While a recording is in progress, the system capture tap SHALL NOT stay without a running
aggregate for longer than 2.5 s: an idle tap makes the process that opens the microphone
first wait for the audio server forever. If the aggregate died, the system SHALL destroy the
tap with it and create both anew; while rebuilding fails, the process SHALL NOT keep a tap
without an aggregate.

#### Scenario: Zoom connects audio after the aggregate died

- **GIVEN** a recording is in progress and the system capture aggregate has died
- **WHEN** 5 s later Zoom connects audio and opens the microphone first
- **THEN** Zoom gets no audio server timeouts (`the server failed to start`) and its audio
  works within 3 s

#### Scenario: Rebuilding fails

- **GIVEN** a recording is in progress and the system capture aggregate has died
- **WHEN** the attempt to rebuild capture fails
- **THEN** the process has no tap until the next attempt
