# audio-integrity Specification

## Purpose

Audio integrity on the way from the recording to the transcript: a track that has sound
cannot silently turn into silence, and a meeting cannot finish as a success if part of what
was said got lost on the way.

## Requirements

### Requirement: Preparing audio for recognition keeps the signal at any channel count

Preparing a recording for recognition SHALL keep the sound of the source whatever the
number of channels and however the speech is spread across them. If speech went in, speech
SHALL come out. A two-channel track SHALL be mixed to mono from both channels, not taken
from the left one, both when preparing for recognition and in the live transcript of a
recording in progress.

This requirement exists because the stock system downmix refuses more than two channels and,
instead of an error, returns a result of the right duration made of digital zeros. On
2026-08-14 this lost the whole microphone track of a meeting: 69 minutes of speech became one
segment with zero characters under the status `done`. The layout of speech across channels
did not matter: speech in all channels, only in the first and only in the third were
tried, and all three gave silence.

#### Scenario: The microphone delivers more than two channels

- **GIVEN** a recording was made from a device that delivers three channels
- **WHEN** the recording is prepared for recognition
- **THEN** the prepared track sounds the same as the source
- **AND** the transcript contains what was said

#### Scenario: The microphone changes its channel count during the recording

- **GIVEN** a recording started with a one-channel microphone
- **WHEN** during the recording the device switches to three channels and back
- **THEN** the recorded file has sound all the way through, including the three-channel
  stretch
- **AND** the transcript contains what was said in that stretch

#### Scenario: An imported file has a multichannel track

- **GIVEN** the user imported a file with a 5.1 track
- **WHEN** the file is prepared for recognition
- **THEN** the prepared track sounds the same as the source

#### Scenario: Speech is in only one of the channels

- **GIVEN** a multichannel recording has speech in only one channel and the others are silent
- **WHEN** the recording is prepared for recognition
- **THEN** the speech from that channel reaches the result

#### Scenario: One-channel and two-channel recordings

- **GIVEN** a recording has one channel or two identical channels
- **WHEN** the recording is prepared for recognition
- **THEN** the result does not differ from the previous behaviour

#### Scenario: Speech only in the right channel of a stereo track

- **GIVEN** a two-channel track has a voice only in the right channel
- **WHEN** the recording is prepared for recognition or the live transcript runs
- **THEN** the speech from the right channel reaches the result

### Requirement: A quiet track is amplified before recognition

The copy of a track fed to recognition SHALL be normalized in level so that a quiet but
sounding recording is recognized no worse than one at normal volume. The gain SHALL apply
only to the copy for recognition and only upward; the file on disk SHALL NOT change.

This requirement exists because during a call the system attenuates the microphone by about
30 dB. The speech is kept in full, but recognition loses everything not said right next to
the laptop: in an experiment on 2026-09-09, 64 numbers out of 95 were recognized without the
gain and 77 with a 30 dB gain.

#### Scenario: Speech recorded quietly

- **GIVEN** a track has speech at a level well below normal
- **WHEN** the track is prepared for recognition
- **THEN** the transcript contains what was said, as at normal volume

#### Scenario: Speech recorded loudly

- **GIVEN** a track has speech at normal volume
- **WHEN** the track is prepared for recognition
- **THEN** the result does not differ from the previous behaviour
- **AND** the gain does not push the signal past full scale

### Requirement: Unfinished audio processing is not passed off as a success

Audio processing SHALL end either with a full result or with an error. A failure to read the
source in the middle of the file SHALL lead to an error and SHALL NOT give a truncated result
marked as a success.

This requirement exists because the end of the file and a read failure used to arrive by the
same path and could not be told apart: processing of an hour-long recording that broke off
at the fifth minute looked exactly like a successfully processed five-minute recording.

#### Scenario: The source cannot be read to the end

- **GIVEN** reading the source recording fails with an error in the middle of the file
- **WHEN** it is being prepared for recognition
- **THEN** processing ends with an error
- **AND** the truncated result is not used as finished

#### Scenario: The source is read to the end

- **WHEN** the source recording is read in full
- **THEN** processing ends with success

### Requirement: The result of an audio transformation is checked against the source

After each audio transformation the system SHALL check the result against the source: the
duration SHALL match, and if the source had energy above the noise floor, the result SHALL
have it too. A mismatch SHALL be treated as a processing error. A transformation that
removes sound on purpose (the echo gate) is checked for duration only.

This requirement exists because every known way to lose a track (a failed channel downmix, an
interrupted read, a compression error) produces a file that looks normal by its metadata.
Checking duration and energy catches the whole class at once, without listing the causes.

#### Scenario: A transformation returned silence from a sounding source

- **GIVEN** the source has energy above the noise floor
- **WHEN** the result of the transformation turns out to be silence
- **THEN** it is a processing error
- **AND** the result does not go further down the pipeline

#### Scenario: A transformation returned a track of another duration

- **GIVEN** the source is an hour long
- **WHEN** the result of the transformation is noticeably shorter
- **THEN** it is a processing error

#### Scenario: The source really was silence

- **GIVEN** the source has no energy above the noise floor
- **WHEN** the result is quiet too
- **THEN** it is a normal result, not an error

### Requirement: A meeting does not finish as a success with a lost track

A meeting SHALL get the status of successful processing only if every track that had sound
has a non-empty transcript. If a track had sound but has no transcript, the meeting SHALL go
to a state that needs attention, and this state SHALL be visible to the user.

This requirement exists because "the person was silent the whole hour" and "the track got
lost" used to give the same result: an empty transcript and the status `done`. The user
learned about a loss by chance, hours after the meeting. Only the energy of the source track
tells these two situations apart.

What sounds is not always speech. A system track on which diarization found no speech at all
(not one speech segment) SHALL NOT count as lost: music or a notification sound honestly
gives an empty transcript. The speech detector is the diarization of the same track: it runs
anyway, and it is a model independent of recognition. If diarization ended with any other
error, there is no verdict, and the track is judged by its energy as before. Before this rule,
music from Spotify during one recording and short recordings with a notification sound put the
meeting into the state that needs attention, although there was nothing to lose.

#### Scenario: Music without speech on the system track

- **GIVEN** the system track is louder than the noise floor, but diarization found no speech on it
- **WHEN** recognition returned an empty result for it
- **THEN** the meeting is processed as a success

#### Scenario: Speech on the system track, no transcript

- **GIVEN** diarization found speech on the system track
- **WHEN** recognition returned an empty result for it
- **THEN** the meeting is not marked as successfully processed

#### Scenario: A track had sound, no transcript

- **GIVEN** the microphone track contains speech
- **WHEN** recognition returned an empty result for it
- **THEN** the meeting is not marked as successfully processed
- **AND** the user sees that something is wrong with it

#### Scenario: The participant was silent the whole meeting

- **GIVEN** the microphone track contains only the noise floor
- **WHEN** recognition returned an empty result for it
- **THEN** the meeting is processed as a success

#### Scenario: Both tracks recognized

- **WHEN** every track that had sound has a transcript
- **THEN** the meeting is marked as successfully processed

### Requirement: The source recording survives failed processing

The system SHALL keep the source recording until the result of its processing has been checked
against it. When processing fails, the source SHALL stay available for another attempt.

This requirement exists because the source used to be deleted right after compression, before
any check of the result. In the incident of 2026-08-14 the recording was saved by chance: the
compressed copy turned out usable. Under other circumstances only silence would have been
kept, with nothing to recover.

#### Scenario: Processing failed

- **GIVEN** processing of a recording ended with an error
- **WHEN** the system releases intermediate files
- **THEN** the source recording stays on disk
- **AND** processing it again is possible

#### Scenario: A recording past 4 GB after a crash

- **GIVEN** the app crashed during a recording whose track had grown past 4 GB
- **WHEN** the track is repaired at the next launch and processed
- **THEN** all of it is transcribed, not only the part a 32-bit header can describe
- **AND** if it could not be read to its end, the source stays on disk

#### Scenario: Processing succeeded and was checked

- **GIVEN** the result of processing has been checked against the source
- **WHEN** the system frees space
- **THEN** the source may be replaced by the compressed copy

### Requirement: An import that fails says why

A file that could not be imported SHALL be named to the user with the reason, both when it was
dropped on the window and when it was chosen in the menu.

This requirement exists because a damaged file, one without sound or of an unsupported format
used to do nothing at all.

#### Scenario: A file without sound

- **WHEN** the user drops a file without an audio track on the window
- **THEN** a message names the file and says why it was not imported
