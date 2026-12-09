# live-transcript Specification

## Purpose
The text of a meeting being recorded, available while the recording is still running, so that an agent with the project's context can learn what is being said right now. Defines what is recognised and by what, how it is labelled, what is hidden, what keeps the recording safe, and where the live text ends.

## Requirements

### Requirement: Live text builds up by itself during every meeting recording

While a meeting is recorded, the system SHALL recognise speech as the recording goes, with no separate command to start it, and SHALL return the recognised text on request. A phrase SHALL appear in the output after it ends; with speech that has no pauses, the delay from a word to its text MUST NOT exceed fifteen seconds on top of recognition time and MUST NOT depend on the length of the meeting. A request SHALL return either all the text since the start of the recording, or only the text of a given last stretch.

This requirement exists because an agent the owner asks in the middle of a call is useful only while the question still matters, and the owner cannot remember in advance to switch live text on: the question comes unexpectedly.

#### Scenario: A question was just asked

- **GIVEN** a meeting is being recorded and live recognition is ready
- **WHEN** the other side asks a question and falls silent, and a few seconds later the text of the last minute is requested
- **THEN** the output contains that question

#### Scenario: A recording started with no preparation

- **GIVEN** the owner started a recording as usual and switched nothing else on
- **WHEN** the live text is requested a few minutes later
- **THEN** the output contains what was said since the start of the recording

#### Scenario: The other side speaks without pauses

- **GIVEN** the other side speaks for a minute without stopping
- **WHEN** the live text is requested while they speak
- **THEN** what was said more than fifteen seconds before the request is in the output

#### Scenario: All the text since the start

- **WHEN** the live text is requested with no time limit
- **THEN** the output contains everything recognised since the start of the recording

#### Scenario: The recording is in its second hour

- **GIVEN** the recording has run for more than an hour
- **WHEN** the text of the last minute is requested
- **THEN** a phrase that just ended is in the output, as at the start of the recording

### Requirement: Both tracks are recognised, and lines are labelled by track

The system SHALL recognise both the microphone track and the system audio track. Each line in the output SHALL carry its track and a speaker label: microphone speech is the owner (`me`, "You" in the meeting window); system audio speech is the name of a recognised speaker, the label of an unknown voice, or the shared label of the other side (`others`, "Others" in the meeting window), by the rules of the `live-speakers` capability. Adjacent pieces of one track SHALL be joined into one line only when the speaker is the same. Each line SHALL carry its time from the start of the recording, and the lines of the two tracks SHALL come in time order.

This requirement exists because two tracks give the main distinction for free (what the owner said and what was said to them), and on a call of three or more the agent also needs who exactly said it.

#### Scenario: A dialogue on a call

- **WHEN** the other side asks a question and the owner answers
- **THEN** in the output the question is labelled as the other side's speech and the answer as the owner's
- **AND** the question comes before the answer

#### Scenario: Two people on the other side speak in turn

- **GIVEN** the call has two people on the other side with different voices
- **WHEN** one finishes and the other starts at once
- **THEN** the output has two lines with different speaker labels

#### Scenario: System audio is unavailable

- **GIVEN** the recording runs from the microphone only, because system audio could not be captured
- **WHEN** the live text is requested
- **THEN** the output contains the owner's speech
- **AND** the request does not fail

### Requirement: Live text is recognised by the final transcript's model

The system SHALL recognise a meeting's live text with the same model that makes the final transcript, and MUST NOT load a separate model or a second copy of the same model for it. Live text SHALL keep growing while that model is busy processing a previous meeting or dictation, and MUST NOT keep them from completing.

This requirement exists because live text is for checking what was said (dates, names, abbreviations), and the streaming model that drafts dictation loses verbs and garbles abbreviations in Russian. Quality matters more here than seconds of delay, and the main model is already loaded.

#### Scenario: The model is already loaded

- **GIVEN** the main recognition model is loaded
- **WHEN** a meeting recording starts
- **THEN** the meeting's live text appears without loading anything else

#### Scenario: A previous meeting is still processing

- **GIVEN** a previous meeting is being processed
- **WHEN** the next one is recorded and its live text is requested
- **THEN** the output contains what is said in the running recording
- **AND** processing of the previous meeting finishes with the same result as without live text

#### Scenario: Dictation during a meeting recording

- **GIVEN** a meeting is recorded with live text
- **WHEN** the owner dictates
- **THEN** dictation inserts its text as usual
- **AND** the meeting's live text keeps growing

### Requirement: Live text is a draft and lives only until the recording ends

Live text SHALL exist only in the app's memory and only while the recording runs. The system MUST NOT write it to the database. After the recording stops, the final transcript SHALL be made by the usual processing of the recorded files, and the live text SHALL be discarded. The live text output SHALL say that it is preliminary recognition.

This requirement exists because live text is recognised in short windows and in quick passes over the last minutes, not over the whole meeting: it is good for knowing what is being discussed right now, but must neither mix with the final transcript nor reach the database mirror.

#### Scenario: The recording stops

- **GIVEN** live text was served during the recording
- **WHEN** the recording is stopped and processed
- **THEN** the meeting's transcript consists only of the result of the usual processing
- **AND** it has no live-text lines and no duplicates

#### Scenario: The database during a recording

- **WHEN** a recording with live text is running
- **THEN** the database has no transcript segments for this meeting until processing ends

#### Scenario: A request after the stop

- **GIVEN** the recording has stopped
- **WHEN** the live text is requested
- **THEN** the request is refused: nothing is recording
- **AND** the text of the stopped meeting is not served as live

### Requirement: Live recognition does not harm the recording

A failure, lag or unavailability of live recognition MUST NOT change the recorded files, the recording's duration or the final transcript. The amount of audio waiting for live recognition SHALL be bounded: when it falls behind, the system SHALL drop the oldest waiting audio from the live recognition queue, rather than hold up the recording or grow memory without limit. The output SHALL say how many seconds of audio live recognition skipped.

This requirement exists because the recording is the main product and live text an extra: a phrase lost from the draft costs little, a minute lost from the recording costs the whole meeting.

#### Scenario: Recognition cannot keep up

- **GIVEN** live recognition is behind the audio
- **WHEN** the queue of waiting audio reaches its limit
- **THEN** the oldest waiting audio is dropped, and recognition goes on from fresher audio
- **AND** the recorded files contain all the audio
- **AND** the live text output reports how long the skipped stretch was

#### Scenario: The model failed to load

- **GIVEN** live recognition is unavailable
- **WHEN** a meeting is recorded
- **THEN** the recording and its processing after the stop go as usual

### Requirement: No text is told apart from silence

The live text output SHALL report the state of live recognition: ready, loading, or unavailable. An empty output while recognition is ready SHALL mean that nobody spoke.

This requirement exists because an agent that gets an empty answer otherwise cannot tell "everyone was silent" from "the model is still loading" and draws a wrong conclusion about the conversation.

#### Scenario: The model is still loading

- **GIVEN** the recording has started and live recognition is still loading
- **WHEN** the live text is requested
- **THEN** the output says recognition is loading
- **AND** the request does not fail

#### Scenario: Everyone is silent

- **GIVEN** live recognition is ready and nobody speaks
- **WHEN** the live text of the last minute is requested
- **THEN** the output is empty and says recognition is ready

### Requirement: "Not in transcript" speech stays out of the live text

A line that the projection rule of "not in transcript" marks would hide from the transcript MUST NOT be served in the live text. This SHALL apply to intervals that are not closed yet as well: the "not in transcript" toggle being on, and a call mute period in progress. Speech of the other track at the same time SHALL stay in the output.

This requirement exists because live text goes to the agent at once: an off-the-record conversation said into the room while muted would otherwise land in someone else's context before the usual transcript would have hidden it.

#### Scenario: The owner speaks while muted in Zoom

- **GIVEN** a Zoom meeting is recorded and the owner is muted
- **WHEN** the owner talks to the room while the other side speaks on the call, and the live text is requested
- **THEN** the owner's words are not in the output
- **AND** the other side's words are in the output

#### Scenario: The "not in transcript" toggle is on

- **GIVEN** the owner switched "not in transcript" on during the recording
- **WHEN** the live text is requested
- **THEN** microphone speech for the time the toggle was on, including its look-back, is absent from the output

#### Scenario: No marks

- **GIVEN** the recording has no "not in transcript" marks
- **WHEN** the live text is requested
- **THEN** speech of both tracks is served

### Requirement: The load of live recognition is measured

The system SHALL write to the app log a summary of live recognition for each track: how much audio was received, how long recognition took, the largest queue of waiting audio, how much audio was skipped, and how much time handing audio over took from the capture thread. The final summary SHALL be written when the recording stops, whatever the log level.

This requirement exists because the claim "the recording does not suffer" is checked with numbers from the log of a real call, not by reasoning.

#### Scenario: The recording stops

- **WHEN** a recording with live recognition is stopped
- **THEN** the log has a summary for each track with the audio duration, the recognition time, the largest queue and the skipped audio

### Requirement: Live recognition of meetings can be switched off in Settings

Settings → Recording SHALL have a live transcript toggle ("Live transcript while recording"), on by default. The toggle SHALL apply from the next recording. With the toggle off, recording SHALL work as before live text existed, and a live text request SHALL be refused with an explanation.

This requirement exists because the load of live recognition on a particular machine during a particular call is not known in advance, and the owner needs a way to remove it without waiting for a fix.

#### Scenario: The setting is off

- **GIVEN** live recognition of meetings is switched off
- **WHEN** a recording runs and the live text is requested
- **THEN** the request is refused and names the reason
- **AND** recording and processing go as usual

### Requirement: Live text is shown in the window of the running meeting

While a recording runs, the window of that meeting SHALL show its live text instead of the message that the transcript will appear after the stop: lines in time order, each with its speaker and time from the start of the recording, under a line saying that the text is preliminary and will be replaced by the final transcript. A new line SHALL appear in the window with no action from the user. The window SHALL keep the last line in view until the user scrolls the text up, MUST NOT move the text while they read what was said earlier, and SHALL follow the last line again once they are back at the end. While nobody has said anything, the window SHALL say the recording is listening. The text in the window SHALL be the same as the live text request returns: the same source and the same hiding of "not in transcript" speech; MUST NOT start a second recognition for the window. With live recognition off, the window SHALL show the earlier message. After the recording stops, the window SHALL switch to the usual processing display.

This requirement exists because during a call the owner looks at the recording window, not a terminal: they need to see what exactly was recognised and reread what was just said, without an agent or a command.

#### Scenario: The other side speaks during a recording

- **GIVEN** a recording runs and the window of that meeting is open
- **WHEN** the other side finishes a phrase
- **THEN** a few seconds later the phrase appears in the window with a speaker label and a time
- **AND** the window is scrolled to it

#### Scenario: The user reads what was said earlier

- **GIVEN** the user has scrolled the live text up
- **WHEN** new lines appear
- **THEN** the text in the window does not move
- **AND** once the user scrolls to the end, the window follows new lines again

#### Scenario: Nobody has spoken yet

- **GIVEN** the recording has just started and nobody has said anything
- **WHEN** the meeting window is open
- **THEN** the window says it is listening ("Listening…") and that the text will appear as people speak

#### Scenario: Live recognition is off

- **GIVEN** live recognition of meetings is switched off in Settings
- **WHEN** a recording runs and its window is open
- **THEN** the window shows the message that the transcript will appear after the recording stops

#### Scenario: "Not in transcript" speech

- **GIVEN** the owner speaks while the "not in transcript" toggle is on
- **WHEN** the meeting window is open
- **THEN** those words are not in the window

#### Scenario: The recording stops

- **WHEN** the recording is stopped
- **THEN** the window shows processing progress, and after it the final transcript
- **AND** the live text is no longer in the window
