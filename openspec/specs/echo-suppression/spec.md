# echo-suppression Specification

## Purpose
Without headphones the call comes out of the speakers and back into the microphone, and the other side's words would be written twice: once as theirs and once as the owner's. Defines what is taken out of the microphone track, where, and what must stay.

## Requirements

### Requirement: The other side's repeat is taken out of the microphone, the owner's speech is not

Where the call sounds in the microphone, the system SHALL remove that repeat from the microphone audio before recognising it, in the processing after a recording, in quick live text and in the precise passes over the tail of a running recording. What the owner says while the other side talks SHALL stay. The recorded files MUST NOT be changed.

When the repeat cannot be subtracted (the clocks of the two devices drift apart, or a wireless speaker is far behind) but the loudness of the two tracks still shows it, processing and precise passes SHALL mute the microphone where the call sounds, in those stretches only. Quick live text MAY show the repeat in that case until the next precise pass.

This requirement exists because muting the microphone whenever the call sounds removes the repeat together with everything the owner says over the other side.

#### Scenario: A call through the speakers

- **GIVEN** the owner is on a call without headphones
- **WHEN** the other side speaks and the owner is silent
- **THEN** the words appear once, as the other side's, in live text and in the final transcript

#### Scenario: Both speak at once

- **GIVEN** the owner is on a call without headphones
- **WHEN** the owner speaks over the other side
- **THEN** the owner's words are in the text as the owner's

### Requirement: Echo is looked for stretch by stretch

The system SHALL decide about echo for stretches of the recording, not once for all of it. A stretch where the microphone does not hear the call SHALL be recognised as it was recorded.

This requirement exists because people take headphones off and put them on in the middle of a call. One decision per recording either missed a late switch or muted the owner in the part with headphones as well.

#### Scenario: The whole call in headphones

- **WHEN** a call is recorded in headphones
- **THEN** the microphone audio given to recognition is the recorded one, unchanged

#### Scenario: From headphones to speakers in the middle of a call

- **GIVEN** the owner takes the headphones off late in the call
- **WHEN** the other side goes on speaking
- **THEN** their words are not repeated as the owner's after the switch
- **AND** the owner's words from before the switch are all there

#### Scenario: From speakers to headphones in the middle of a call

- **GIVEN** the call started through the speakers
- **WHEN** the owner puts the headphones on
- **THEN** the microphone audio after the switch is recognised as recorded

### Requirement: A copy of the microphone is taken out of the system track

When the system track carries a digital copy of the microphone (a virtual microphone fed by an app that the system capture also hears), the system SHALL take the copy out of the system track and leave the microphone as recorded, in the processing after a recording and in precise passes. Quick live text MAY attribute the owner's words to the other side until the next precise pass.

This requirement exists because in that setup the microphone is the owner. Clearing it as if it were an echo leaves the owner's words only on the other side's track.

#### Scenario: A virtual microphone fed by a captured app

- **GIVEN** the microphone is a virtual device and the app that feeds it is also heard by the system capture
- **WHEN** the recording is processed
- **THEN** the owner's words are in the transcript once, as the owner's
- **AND** the other side's words stay the other side's

### Requirement: The owner can overrule the search for echo

Reprocessing SHALL accept an explicit choice: on mutes the microphone wherever the call sounds, in the whole recording; off leaves the microphone as recorded.

#### Scenario: Reprocess with echo suppression on

- **WHEN** a meeting is reprocessed with echo suppression switched on
- **THEN** the microphone is muted wherever the call sounds, whether or not echo was found
