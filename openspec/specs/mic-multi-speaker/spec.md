# mic-multi-speaker Specification

## Purpose

Lets the user record in-person sessions where several people share one microphone: diarization of
the mic track tells them apart as separate speakers instead of assuming "the mic is the one owner".

## Requirements

### Requirement: The "several people on the mic" mode
The user SHALL be able to mark a recording as "several people on the mic" (Multi-Speaker Mic). The
mode SHALL set display behaviour: foreign voices on this meeting's mic track are not hidden. The
mode SHALL NOT affect recognition — it tells apart every distinguishable speaker whatever the mode.
The mode applies to one meeting; without it the default behaviour setting (Foreign voices on the
mic) applies.

#### Scenario: An in-person interview of two
- **WHEN** the mode is on, and two people speak into the mic during the recording
- **THEN** in the transcript their lines belong to two different speakers
- **AND** the second person's lines are not hidden

#### Scenario: An ordinary recording without the mode
- **WHEN** the mode is not set
- **THEN** foreign voices on the mic track are recognised the same way
- **AND** the default behaviour setting decides whether they are shown or hidden

### Requirement: Showing and choosing the mode
The mode SHALL be available when starting a recording from the menu bar menu, as a separate item
"Start Recording (Multi-Speaker Mic)" next to the ordinary start. The mode, when on, MUST be visible
during the recording.

#### Scenario: Starting from the menu bar
- **WHEN** the user starts a recording from the menu bar menu with "Start Recording (Multi-Speaker Mic)"
- **THEN** the recording is marked with this mode, and the menu shows "Mode: Multi-Speaker Mic" while it records
- **AND** foreign voices on its mic track are not hidden

### Requirement: The mode is a property of the meeting, changeable after recording
The mode SHALL be stored as a property of the meeting and SHALL be changeable after recording. A
change SHALL take effect at once and SHALL NOT need reprocessing: the mode governs display, not
recognition.

#### Scenario: Forgot to turn it on at the start
- **WHEN** the user recorded an in-person interview without this mode, and after recording chooses to keep the foreign voices in the meeting's transcript ("Participant — bring back")
- **THEN** the foreign lines that were hidden become visible at once, without reprocessing

### Requirement: Mic-track attribution recognises everyone it can

The system SHALL tell apart on the mic track every speaker it can distinguish, whatever the modes
and display settings. A voice that matched no known person and has enough speech SHALL become a
separate speaker; a voice with too little speech for a separate identity SHALL stay unrecognised.

This requirement exists because recognition and display are different questions and must not be
mixed. Minting new people on the mic track used to be forbidden altogether, out of fear of poisoning
the speaker base with personas made of echo. That fear has since been closed by two other
mechanisms: echo is removed from the sound before diarization, and unconfirmed automatically created
personas take no part in matching until they are named. The ban stayed, and its cost was the lost
fact that there were several people.

#### Scenario: An unknown voice on the mic

- **GIVEN** a person the system does not know speaks on the mic track
- **AND** they have enough speech to count as a separate person
- **WHEN** the meeting is processed
- **THEN** their lines belong to a separate speaker, not to the mic's owner

#### Scenario: A known voice on the mic

- **WHEN** a person known to the system speaks on the mic track
- **THEN** their lines belong to them

#### Scenario: Too little speech

- **WHEN** a foreign fragment on the mic track is too short to count as a separate person
- **THEN** it stays unrecognised
- **AND** no separate identity is created for it

#### Scenario: A freshly created speaker does not affect recognition

- **GIVEN** the system created a speaker on its own that the user has not named yet
- **WHEN** the next meeting is processed
- **THEN** this speaker takes no part in matching voices

### Requirement: Foreign speech is not attributed to the owner without grounds

The system SHALL attribute the whole mic track to the owner only when diarization tells apart no
more than one speaker on it (a diarization that produced nothing counts as one). If there are more
speakers, speech that does not belong to the owner SHALL NOT get the owner's name.

This requirement exists because assigning the whole track wholesale used to give foreign words the
owner's authorship, with no word about it anywhere. False authorship is worse than a missing name —
the second is visible, the first is not. It also hid the problem from review: review asks only about
unrecognised speech, and the wholesale assignment left none.

#### Scenario: One speaker on the track

- **WHEN** exactly one speaker is told apart on the mic track
- **THEN** the track belongs to the owner

#### Scenario: Several speakers on the track, no owner voiceprint

- **GIVEN** there is no voiceprint of the owner
- **WHEN** several speakers are told apart on the mic track
- **THEN** speech not attributed to the owner stays unrecognised
- **AND** does not get the owner's name

#### Scenario: No mic audio

- **WHEN** the meeting has no mic track
- **THEN** processing finishes without assigning speech to the owner
