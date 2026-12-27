# zoom-mute-exclusion Specification

## Purpose
Hides from the transcript the microphone-track speech said while the owner's
microphone is muted in the Zoom client: it did not go into the call, so it has
no place in the meeting record. The hiding is reversible and is built on the
"not in transcript" marks.

## Requirements

### Requirement: A Zoom mute period becomes a "not in transcript" mark
While a meeting is recorded and the setting is on, the system SHALL track the mute state in the Zoom desktop client and SHALL turn each observed mute period into an excluded interval of the microphone track. The mark MUST have its own source, distinct from the button, manual and automatic foreign-voice ones. System-track speech in the same interval MUST stay visible.

#### Scenario: The owner mutes mid-meeting
- **WHEN** during a recording the owner mutes in Zoom at 2:00, talks to the room, and unmutes at 3:00
- **THEN** after processing, the microphone-track lines between 2:00 and 3:00 are hidden from the transcript
- **AND** the lines of the call participants (system track) for the same time stay visible

#### Scenario: The recording starts muted
- **WHEN** the recording starts while Zoom is already muted, and the owner unmutes at 0:40
- **THEN** microphone-track speech from the start of the recording to 0:40 is hidden

#### Scenario: The recording stops muted
- **WHEN** the owner stops the recording without unmuting
- **THEN** the mute interval closes no later than the stop (at the last observation of the mute), and the speech before it is hidden

### Requirement: Polling uncertainty never hides speech said into the call
The interval bounds SHALL shift inward into the mute period by the observation uncertainty: the start no earlier than the moment the mute was observed, the end no later than the moment up to which the mute certainly lasted. A mute period with nothing left after the shift MUST NOT create a mark.

#### Scenario: A phrase right after unmuting
- **WHEN** the owner unmutes and starts speaking into the call at once
- **THEN** the start of the phrase is not in the hidden interval

#### Scenario: A mute shorter than the poll step
- **WHEN** the mute lasted less than the observation uncertainty
- **THEN** no mark is created

### Requirement: No signal, nothing is hidden
If the mute state cannot be read (Zoom is not running or not in a call, the app has no Accessibility permission, Zoom does not answer, or the Zoom interface is in a language whose strings the system does not know), the system SHALL treat the state as unknown and MUST NOT hide speech for that time. Losing the signal during a mute SHALL close the interval at the last moment the mute was observed.

#### Scenario: Zoom quits while muted
- **WHEN** the owner is muted and Zoom quits during the recording
- **THEN** the interval closes at the last observation of the mute, and speech after it is visible

#### Scenario: No Accessibility permission
- **WHEN** the app has no Accessibility permission and the owner speaks while muted
- **THEN** nothing is hidden and the recording goes on as usual

#### Scenario: The app crashes during a mute
- **WHEN** the app crashes while a mute period is going on
- **THEN** the unfinished period leaves no mark that would hide speech to the end of the meeting

### Requirement: Reading Zoom does not interfere with the call
Mute tracking SHALL only read Zoom's state and MUST NOT press controls, change settings, capture Zoom's audio or bring its windows to the front.

#### Scenario: The owner is in a call while Vedivox records
- **WHEN** a Zoom meeting is recorded with mute tracking
- **THEN** Zoom's sound, windows and state behave as they do without Vedivox

### Requirement: Mute-hidden speech is reversible and survives processing
Mute marks SHALL be visible and reversible like the other excluded intervals: they count towards the meeting window's hidden counter, show up under "show hidden", and come back with one action. A user's restore MUST take priority over a mute mark. Mute marks SHALL be kept when the meeting is reprocessed: they record a live event and cannot be derived from the audio again.

#### Scenario: Restoring a line said while muted
- **WHEN** the user shows hidden lines and restores a line inside a mute interval
- **THEN** that line is visible, and the rest of the interval's speech stays hidden

#### Scenario: Reprocessing
- **WHEN** a meeting with mute marks is processed again
- **THEN** the same mute intervals stay hidden

#### Scenario: Listing marks from the CLI
- **WHEN** the user lists a meeting's marks with `vedivox marks`
- **THEN** the mute intervals are shown with their source

### Requirement: Setting and permission
Settings → Transcript SHALL have a toggle for hiding speech while muted ("Hide speech while muted in Zoom or Teams"), on by default; it controls reading both Zoom and Teams. Next to it the status of the Accessibility permission SHALL be shown and, when it is missing, an action that opens the right pane of System Settings. Onboarding SHALL include a step asking for the Accessibility permission that explains both of its uses: inserting dictated text and tracking the mute. With the setting off, tracking MUST be fully disabled.

#### Scenario: The setting is off
- **WHEN** the user switches the toggle off and records a meeting, speaking while muted
- **THEN** nothing is hidden and there are no mute marks

#### Scenario: No permission
- **WHEN** the user opens Settings → Transcript without the Accessibility permission granted
- **THEN** next to the toggle it shows that the permission is missing, with an action leading to System Settings

#### Scenario: The onboarding step
- **WHEN** a new user goes through onboarding
- **THEN** one of the steps asks for Accessibility and explains that it is needed for inserting dictation and for the Zoom mute

### Requirement: A mute in Microsoft Teams hides speech like a mute in Zoom
While a recording runs and the mute-hiding setting is on, the system SHALL read the microphone state in a call of the new Microsoft Teams app from the microphone button of the call toolbar: a button offering to unmute means muted, a button offering to mute means sound goes to the call. A Teams mute period SHALL become a "not in transcript" mark of the microphone track with its own source, distinct from the Zoom one, and follow the same rules as Zoom mute marks: reversible, kept through processing, and nothing hidden without a signal. If both Zoom and Teams have a known state, the Zoom state SHALL win. Only the English and Russian Teams interfaces are supported; Teams calls in a browser and Slack Huddles SHALL NOT be read. Teams support is experimental. The `vedivox mute-debug` command SHALL show what the system reads from Zoom and Teams at that moment, and SHALL NOT launch the app.

This requirement exists because calls happen not only in Zoom, and speech said while muted in Teams went into the transcript as if said into the call.

#### Scenario: The owner mutes in Teams
- **GIVEN** a call in the Teams app with the English or Russian interface is recorded, and the Accessibility permission is granted
- **WHEN** the owner mutes at 2:00 and unmutes at 3:00
- **THEN** microphone-track speech between 2:00 and 3:00 is hidden as "not in transcript"
- **AND** `vedivox marks` shows that interval with the Teams source

#### Scenario: The microphone button is not recognised
- **GIVEN** the label of the Teams microphone button is unknown to the system
- **WHEN** the state is polled
- **THEN** the state is treated as unknown and nothing is hidden

#### Scenario: Diagnostics
- **WHEN** `vedivox mute-debug` is run during a call
- **THEN** the output shows what the system reads from Zoom and from Teams right now
