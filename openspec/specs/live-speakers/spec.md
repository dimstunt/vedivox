# live-speakers Specification

## Purpose
Who is speaking in the live text of a meeting being recorded, and how the preliminary text is refined
while the recording goes on: a precise pass of regular processing over the recording's tail, names
for familiar voices, stable labels for unfamiliar ones, speech from the mic, and how live labels
differ from the final diarization.

## Requirements

### Requirement: Preliminary text is refined by regular processing while recording

While a recording is running, the system SHALL periodically, and on a reader's request, process the
last minutes of the recording the same way a stopped recording is processed: recognition of a whole
stretch, diarization and matching of voices against confirmed speakers' canonicals. The result SHALL
replace the preliminary lines of the processed time in the live text. Lines spoken after the last
refinement SHALL stay in the output as preliminary and not disappear. The system MUST NOT load
separate models or second copies of already loaded ones for refinement. At most one refinement SHALL
run at a time.

This requirement exists because the quick text is recognised in short windows and does not know who
is speaking, while regular processing recognises better and tells people apart — and there is no
reason to wait for it until the recording stops when the recording is already on disk.

#### Scenario: A recording running for a few minutes

- **GIVEN** a recording has been running for three minutes, and the other side spoke all that time
- **WHEN** the live text is requested
- **THEN** the lines of the first minutes are returned refined: with speakers and the text of regular processing
- **AND** the lines of the last seconds are returned preliminary

#### Scenario: A reader asks to refine now

- **GIVEN** a recording is running
- **WHEN** the live text is requested with a demand to refine
- **THEN** the answer comes after the last minutes are refined
- **AND** in it what was just said is returned with speakers

#### Scenario: A refinement is already running

- **GIVEN** a refinement is running
- **WHEN** a reader demands a refinement
- **THEN** a second refinement is not started
- **AND** the reader gets the answer when the running one finishes

#### Scenario: An ordinary request

- **WHEN** the live text is requested without a demand to refine
- **THEN** the answer comes at once, without waiting for a refinement

### Requirement: A familiar voice gets a name by the rules of final recognition

The system SHALL name a speaker on the system audio track only when the refinement recognised their
voice by a confirmed speaker's canonical under the same rules as final recognition: the same
similarity threshold, the same margin over the second candidate, the same minimum of speech. A voice
that fails any condition MUST NOT get a name and SHALL be marked as unfamiliar. A name once given to
a voice SHALL stay with it until the end of the recording and SHALL extend to its lines spoken
earlier. A named line SHALL carry a confidence — the similarity of the voice to the canonical.

This requirement exists because a wrong name in the live text is worse than no name: the agent will
answer the wrong person. The rules of final recognition are calibrated on a live database, and there
is no reason to loosen them for speed.

#### Scenario: A confirmed speaker speaks

- **GIVEN** the other person has a confirmed canonical
- **WHEN** they said more than the minimum of speech in the recording, a refinement ran, and the live text is requested
- **THEN** their refined lines are labelled with their name
- **AND** the lines have a confidence

#### Scenario: A voice between two similar canonicals

- **GIVEN** the other person's voice is almost equally close to the canonicals of two people
- **WHEN** the live text is requested
- **THEN** their lines are labelled with neither of these names
- **AND** are labelled with an unfamiliar-voice label

#### Scenario: The name came later

- **GIVEN** the other person said one phrase and was labelled as an unfamiliar voice
- **WHEN** they said more than the minimum, and the next refinement recognised them
- **THEN** their first phrase is now returned under their name

### Requirement: Unfamiliar voices get stable labels within a recording

Voices on the system audio track that got no name SHALL be told apart from each other: each
unfamiliar voice gets the label `Speaker N`, where N is its order of appearance in the recording. One
and the same voice SHALL carry the same label in every refinement until the end of the recording,
including after a long silence. The label of a line already returned SHALL change only for a reason:
the voice was recognised and the label replaced by a name, or a new refinement divided the same
stretch of speech differently.

This requirement exists because the agent needs to understand whether one person asked three
questions or three people one each, and a label that jumps between reads turns the dialogue into a
mess.

#### Scenario: Two unfamiliar people speak in turn

- **GIVEN** a call has two other people with no canonicals
- **WHEN** they speak in turn, and the refined live text is requested
- **THEN** the lines of the first are labelled `Speaker 1`, the lines of the second `Speaker 2`

#### Scenario: The same voice in the next refinement

- **GIVEN** the other person is labelled `Speaker 1` after one refinement
- **WHEN** the next refinement processes a later stretch where they speak again
- **THEN** their new lines are labelled `Speaker 1`

#### Scenario: Reading again

- **GIVEN** the live text was requested, and nobody has been recognised since
- **WHEN** the live text is requested once more
- **THEN** the lines returned the first time carry the same labels

### Requirement: Speech without an established speaker does not create a speaker

A line on the system audio track whose speaker is not established — not refined yet, or too short
for its voice to stand out — MUST NOT create a new label. A refined line without a voice of its own
SHALL inherit the label of a neighbouring line of the same track if no more than two seconds separate
them: the previous one first, and the next one if there is no previous. A line with no such neighbour
and a line not refined yet SHALL be returned with the shared label of the other side (`others`).

This requirement exists because a voice from a second of speech is random: otherwise every "uh-huh"
would become a new `Speaker N`, and the number of speakers in the output would have nothing to do
with the number of people.

#### Scenario: A short line in the middle of speech

- **GIVEN** the other person labelled `Speaker 1` speaks, pauses for less than two seconds and adds one word
- **AND** a refinement has already covered this stretch
- **WHEN** the live text is requested
- **THEN** this word is labelled `Speaker 1`

#### Scenario: Just said

- **GIVEN** the other person said a phrase after a long silence, and there has been no refinement since
- **WHEN** the live text is requested
- **THEN** the phrase is returned with the shared label of the other side
- **AND** no new `Speaker N` label has appeared

### Requirement: Speech from the mic is labelled as the owner's

A line from the mic track SHALL be labelled as the owner's speech (`me`) — preliminary and refined
alike. The system MUST NOT recognise the speaker on the mic track by voice in the live text.

This requirement exists because the mic is the owner nearly always, and a measurement on recordings
with a reference did not show that the exceptions (a guest in the room, the other side from
speakers) can be reliably told apart by voice.

#### Scenario: The owner answers a question

- **WHEN** the owner speaks into the mic
- **THEN** their line is labelled as the owner's speech, with no name and no confidence

### Requirement: Live labels and refined text are not stored

Refined text and speaker labels SHALL exist only in the app's memory and only while the recording is
running. The system MUST NOT write them to the database, MUST NOT create or confirm speakers from
them and MUST NOT change canonicals from them. Final processing after the recording stops SHALL give
the same result as without refinements.

This requirement exists because a refinement sees only the last minutes, not the whole recording: it
helps to understand the conversation now, but must neither argue with final processing nor spoil
canonicals.

#### Scenario: The database during a recording

- **WHEN** a recording is running, and the live text gives names and labels
- **THEN** the database has neither transcript segments nor speaker links for this meeting
- **AND** the speakers' canonicals have not changed

#### Scenario: After stopping

- **GIVEN** the live text named speakers during the recording
- **WHEN** the recording is stopped and processed
- **THEN** the transcript and speaker labels are made by regular processing and do not depend on the live ones

### Requirement: Refinement does not harm the recording or take text away

Refinement SHALL only read the files of the running recording and MUST NOT change them, the length of
the recording or the final transcript. A failure or unavailability of refinement MUST NOT remove the
preliminary text from the live output: lines that could not be refined SHALL be returned as they
were. The system SHALL write to the app log how many refinements ran during the recording and how
much time they took, together with the live recognition summary.

This requirement exists because the recording is the main product, the quick text is the main part
of the live output, and refinement is an extra: its failure must cost neither the recording nor the
text. And the claim "the recording does not suffer" is checked with numbers from the log.

#### Scenario: A refinement failed

- **GIVEN** a refinement ended with an error
- **WHEN** the live text is requested
- **THEN** the preliminary text of that time is in the output
- **AND** the recording continues

#### Scenario: The recording file during a refinement

- **WHEN** a refinement reads a file the recording keeps writing to
- **THEN** writing to the file is not interrupted and loses no sound
- **AND** after stopping the file holds the whole recording

#### Scenario: Stopping the recording

- **WHEN** a recording with refinements is stopped
- **THEN** the summary in the log names the number of refinements and the time they took
