# transcript-exclusion Specification

## Purpose

Lets the owner decide which microphone-track speech goes into the transcript: unrelated conversations are marked "not in transcript", reversibly, without deleting the raw audio or text, during the recording or after it.

## Requirements

### Requirement: Marking an interval "not in transcript"
The system SHALL let the user mark a time interval of a meeting track as excluded from the transcript, both during the recording and after it. A mark MUST be non-destructive: the raw audio and the recognised text are not deleted, only visibility changes.

#### Scenario: Marking afterwards through segments
- **WHEN** the user selects segments in the transcript and picks "Exclude"
- **THEN** those segments stop showing in the transcript, and an excluded interval is created from the times of the selection

#### Scenario: Restoring without reprocessing
- **WHEN** the user removes the mark from a previously excluded stretch
- **THEN** its text appears in the transcript at once, with no new transcription or processing

### Requirement: A mark belongs to a track
An excluded interval SHALL act only on the given track; the microphone track by default. Speech from the system track within the same time interval MUST stay visible.

#### Scenario: A call participant speaks during an excluded interval
- **WHEN** an interval of the microphone track is marked "not in transcript", and a call participant speaks at the same time (system track)
- **THEN** the participant's lines are visible in the transcript, and only the microphone speech is hidden

### Requirement: Projecting intervals onto segments
A segment SHALL count as excluded if at least 50% of its duration falls inside an excluded interval of its track. An explicit mark of a single segment (exclude or restore) MUST take priority over an interval.

#### Scenario: A segment partly covered by an interval
- **WHEN** an excluded interval covers 30% of a segment's duration
- **THEN** the segment stays visible

#### Scenario: Restoring one segment inside an interval
- **WHEN** the user explicitly restores one segment lying inside an excluded interval
- **THEN** that segment is visible, and the other segments of the interval stay hidden

### Requirement: One read filter
Every place the transcript is served from (the UI, full-text search, export, MCP) SHALL by default return only non-excluded segments. Excluded segments SHALL be available only on explicit request ("show hidden" in the UI, the `include_excluded` parameter in MCP).

#### Scenario: Search does not return excluded speech
- **WHEN** the user searches for a phrase that occurs only in excluded segments
- **THEN** search returns no results by default

#### Scenario: Export without excluded speech
- **WHEN** the user exports the transcript of a meeting with excluded segments
- **THEN** the exported document has no excluded lines

#### Scenario: MCP with the explicit flag sees everything
- **WHEN** an MCP client requests the transcript with `include_excluded`
- **THEN** the answer holds every segment, the excluded ones explicitly marked

### Requirement: Hidden speech is visible as hidden
The transcript UI SHALL show that the meeting has excluded segments (a count and a duration) and SHALL let the user show them and restore them with one action. When shown, excluded segments MUST be visually distinct from ordinary ones.

#### Scenario: The hidden counter
- **WHEN** the user opens a meeting where 12 segments (8 minutes) are excluded
- **THEN** the transcript header has a counter "12" whose tooltip reads "12 segments (8 min) excluded from transcript — show"

#### Scenario: Showing hidden speech
- **WHEN** the user clicks the counter
- **THEN** the excluded segments are shown dimmed, with a "Restore" action available

### Requirement: Excluded speech does not affect speaker embeddings
Excluded segments SHALL NOT take part in recomputing the canonical speaker embeddings. Marking and unmarking SHALL recompute the embeddings of the speakers affected.

#### Scenario: Foreign speech marked after a wrong attribution
- **WHEN** foreign lines wrongly attributed to the owner are marked "not in transcript"
- **THEN** the owner's canonical embedding is recomputed without those segments

### Requirement: Marks survive reprocessing and meeting operations
Marks SHALL be kept when a meeting is reprocessed. Trim and split SHALL keep the marks aligned with the audio (shifted, cut, or moved along with the segments). Undoing a trim SHALL return the marks as they were before the first trim, those in the parts that were cut off included; a mark removed while the meeting was trimmed SHALL stay removed, and one made then, before a second trim or after it, SHALL move back with its audio. A trim made by a build that did not keep the marks SHALL still undo, leaving them as they are.

#### Scenario: Reprocess does not reset marks
- **WHEN** a meeting with excluded intervals is processed again
- **THEN** the same time intervals stay excluded after processing

#### Scenario: Trim shifts marks
- **WHEN** the user trims the start of a meeting that has excluded intervals before and after the cut
- **THEN** the intervals inside the remaining range point at the same stretches of audio as before the trim

#### Scenario: Undoing a trim returns the marks
- **GIVEN** a meeting has hidden intervals before, inside and after the part a trim keeps, and across its edges
- **WHEN** the meeting is trimmed and the trim is undone
- **THEN** every interval covers the same stretch of audio as before the trim

### Requirement: The "not in transcript" toggle during a recording
During a recording a "not in transcript" toggle SHALL be available: as an item in the menu bar menu and as a global shortcut ("Exclude from Transcript"). Switching it on SHALL start an excluded interval of the microphone track that reaches 15 seconds back before the press. While the toggle is on, the menu bar icon MUST be in its accent (red) state. The toggle SHALL turn itself off after a configurable time ("“Not in transcript” turns off after", 30 minutes by default, Never to disable) with a notification.

No summary is shown after the recording stops: the meeting window tells how much time was marked, and a notification would only repeat it.

#### Scenario: Switching the toggle on
- **WHEN** the user switches the toggle on during a recording
- **THEN** the menu bar icon turns to the accent state, and an excluded interval starts 15 seconds before the press

#### Scenario: A forgotten toggle turns itself off
- **WHEN** the toggle has been on longer than the configured limit
- **THEN** the system shows a notification and closes the interval, and the icon returns to its normal state

#### Scenario: Summary after stop
- **WHEN** a recording stops and it had excluded intervals
- **THEN** no notification about the marked time is shown
- **AND** the meeting window shows how much time was marked

#### Scenario: Microphone recording is not interrupted
- **WHEN** the "not in transcript" toggle is on
- **THEN** the microphone track keeps being written to disk with no gaps

### Requirement: The programmatic surface for marks
MCP and the CLI SHALL provide the operations: mark an interval or segments as excluded, remove a mark, list a meeting's marks. The transcript reading and search tools SHALL accept a parameter for including excluded speech. The MCP text list of marks (`list_marks`) SHALL show interval bounds to at least a tenth of a second, so a mark shorter than a second does not look empty; the machine format (JSON) SHALL return bounds in seconds as numbers.

#### Scenario: Marking through MCP
- **WHEN** an MCP client marks an interval of a meeting track as excluded
- **THEN** a later transcript request has no segments of that interval by default, and the meeting's mark list holds the new interval

#### Scenario: A short mark in the list
- **WHEN** a meeting's marks are listed through MCP and one mark spans 0.16–0.48 s
- **THEN** the bounds in the text output are distinguishable (`00:00:00.2 → 00:00:00.5`), not `00:00:00 → 00:00:00`

### Requirement: User marks take priority over automatic ones
Automatic marks (such as hiding foreign voices by default) SHALL cover only the stretches of a track not covered by any user mark: a button mark during the recording or a manual one afterwards, of either kind (exclude or restore). Re-deriving automatic marks (when a meeting is processed or reprocessed) MUST keep the effect of user marks: a stretch the user restored stays visible, and a stretch the user excluded does not get a second, automatic mark on top.

#### Scenario: Foreign speech inside a button interval
- **WHEN** during the recording the user excluded the interval 0–100 s, and foreign speech is recognised on the microphone track inside it at 10–20 s and outside it at 150–160 s
- **THEN** after processing an automatic mark is created only for 150–160 s, and the interval 0–100 s stays covered by the one button mark

#### Scenario: A restored stretch survives reprocessing
- **WHEN** the user restored a foreign-speech segment at 50–60 s lying inside an automatically hidden stretch 40–70 s, and the meeting is processed again
- **THEN** after processing the segment at 50–60 s is visible, and only 40–50 s and 60–70 s are hidden automatically

#### Scenario: An open button interval
- **WHEN** processing runs while a button interval is still open (the recording goes on and the interval has no end)
- **THEN** no automatic marks are created from the start of that interval to the end of the track

### Requirement: Automatic marks are re-derived on every processing
Automatic marks describe a particular segmentation, and processing a meeting replaces its segments entirely. So on every processing, first or repeated, the meeting's previous automatic marks SHALL be deleted and derived again from the current segments. This SHALL happen whether or not a foreign-speech ruling exists for the meeting and whether or not the new segmentation has foreign speech. An earlier ruling SHALL decide what to do with foreign speech in this pass (hidden: hide; kept: do not hide) and SHALL NOT be replayed against the current setting.

#### Scenario: Reprocessing a meeting with a ruling
- **WHEN** the meeting has the ruling "hide", it is processed again, and the segment boundaries changed
- **THEN** the previous automatic marks are deleted, new ones are built from the new segments, and the owner's speech is not hidden by marks of the previous segmentation

#### Scenario: The ruling "keep" removes automatic marks
- **WHEN** the meeting has the ruling "keep" and is processed again
- **THEN** the meeting has no automatic marks left, and foreign speech is visible

#### Scenario: No foreign speech in the new segmentation
- **WHEN** a meeting is processed again and foreign speech on the microphone track is no longer recognised
- **THEN** the automatic marks of the previous pass are deleted, not left on top of the new segments

### Requirement: The rule covers any foreign voice on the microphone track

The foreign-speech rule SHALL apply to every voice on the microphone track that
is not the owner's, unidentified or identified by name. Speech on other tracks
SHALL NOT fall under this rule. In a meeting with no line at all on the system
track the rule SHALL NOT apply at all: without a call the microphone carries the
whole meeting (an in-person one, through one microphone), and the voices on it
are participants, not background.

This requirement exists because "participant or background" is not about
whether we know the name. A person the system knows by name, talking in the
background of a call, is as much background as a nameless stranger. Limiting
the rule to the microphone track matters: the system track carries the people
the meeting was recorded for, and they are never background.

"Not identified" and "surely foreign" are different cases. A microphone-track
voice left without a name, whose best candidate was the owner with a similarity
of 0.50 or more, SHALL NOT count as foreign: its speech is not hidden and no
question is asked about it. Such a voice does not get the owner's name either:
the recognition thresholds do not change. On the owner's own microphone the
presumption is in the owner's favour: in one meeting a miss of the owner's
threshold by less than 0.01 hid about a minute of the owner's own speech.

#### Scenario: An unnamed voice that sounds like the owner

- **GIVEN** a microphone-track cluster scored 0.54 against the owner's voiceprint at a threshold of 0.55, and the owner is its best candidate
- **WHEN** the rule is applied
- **THEN** the cluster stays a separate unnamed speaker
- **AND** its speech is not hidden and is not part of the "participant or background" question

#### Scenario: An unnamed voice that sounds like someone else

- **GIVEN** the best candidate of an unnamed microphone-track cluster is not the owner, or its similarity to the owner is below 0.50
- **WHEN** the rule is applied
- **THEN** its speech is treated as foreign

#### Scenario: An identified background voice

- **GIVEN** a person the system knows by name speaks on the microphone track
- **AND** that person is not the owner of the microphone
- **WHEN** the rule is applied
- **THEN** their speech is treated the same as unidentified speech

#### Scenario: The other side on the system track

- **WHEN** the rule is applied
- **THEN** speech on the system track is not hidden and no question is asked about it

#### Scenario: An in-person meeting without a call

- **GIVEN** a meeting recorded the usual way has no line at all on the system track
- **AND** the owner and two more people speak on the microphone
- **WHEN** the meeting is processed
- **THEN** the lines of every microphone voice are visible, and there is no "participant or background" question

### Requirement: Changing the owner re-applies the rule

Marking a speaker as the owner ("Mark as Me" in a transcript, "This is me" on the Speakers screen) SHALL re-apply the
foreign-speech default at once, without a reprocess, to every meeting where the
new or the previous owner speaks. It SHALL re-derive only the automatic marks
and keep the meeting's ruling, so the user's own marks and restored lines stay
as they are.

This requirement exists because who the owner is decides which microphone
voices are foreign.

#### Scenario: The owner is marked for the first time

- **GIVEN** a meeting was processed when no speaker was marked as the owner, so no foreign speech was hidden
- **WHEN** the user marks one of its microphone voices as themselves
- **THEN** the other voices on the microphone track are treated as foreign in that meeting at once

### Requirement: The default for foreign speech is a setting

The system SHALL provide a setting for what to do with foreign speech on the
microphone track, with four values: "Hide and ask", "Keep and ask", "Hide
without asking", and "Keep without asking". The default is "Hide and ask".

A ruling made for a particular meeting SHALL override the setting and SHALL NOT
be replayed when the setting later changes.

This requirement exists because the answer is usually the same from meeting to
meeting, yet the question used to be asked every time. "Ask" and "what to do
before the answer" are independent: one can hide at once and still ask, so the
person can bring the speech back.

#### Scenario: Hide without asking

- **GIVEN** "Hide without asking" is chosen
- **WHEN** a meeting is processed and the microphone track has foreign speech
- **THEN** it is hidden
- **AND** no question is asked

#### Scenario: Hide and ask

- **GIVEN** "Hide and ask" is chosen
- **WHEN** a meeting is processed and the microphone track has foreign speech
- **THEN** it is hidden
- **AND** the user is offered to bring it back

#### Scenario: Keep and ask

- **GIVEN** "Keep and ask" is chosen
- **WHEN** a meeting is processed and the microphone track has foreign speech
- **THEN** it is visible
- **AND** the user is offered to hide it

#### Scenario: Keep without asking

- **GIVEN** "Keep without asking" is chosen
- **WHEN** a meeting is processed and the microphone track has foreign speech
- **THEN** it is visible
- **AND** no question is asked

#### Scenario: A meeting's ruling survives a change of the setting

- **GIVEN** the user has already decided for a meeting whether to hide foreign speech
- **WHEN** the setting changes
- **THEN** the ruling for that meeting stays as it was

### Requirement: Silently hidden speech is visible in the meeting window

If foreign speech was hidden without asking, the meeting window SHALL say how
much of it is hidden and SHALL let the user bring it back.

This requirement exists because silent hiding without a trace cannot be told
from loss. A notification after the recording stopped used to report excluded
speech; it is gone, and the meeting window is the only place that shows it.

#### Scenario: A meeting with hidden foreign speech

- **WHEN** the user opens a meeting where foreign speech was hidden without asking
- **THEN** they see how much speech is hidden ("N foreign-voice segments on the mic hidden")
- **AND** can bring it back ("Bring back")

#### Scenario: Lines another source hid are not counted

- **GIVEN** the rule hid one foreign line, and another foreign line is hidden by the call's mute
- **WHEN** the user opens the meeting
- **THEN** the notice counts one line, the one "Bring back" returns

### Requirement: The answer about foreign speech changes only what the rule hid

"Background" SHALL hide foreign speech with automatic marks, and "Participant"
(also "Bring back") SHALL only delete the meeting's automatic marks. Both SHALL
store the ruling and take effect without a reprocess. A line that the call's
mute, a dictation, the "not in transcript" toggle or the user's own mark hides
by itself MUST stay hidden. A line the user restored by hand MUST stay visible.

Versions up to 0.6.1 stored the answer as manual marks, which cannot be told
from the user's own. Those marks SHALL keep their effect: they are neither
migrated nor removed by a new answer.

#### Scenario: Keep does not bring back muted speech

- **GIVEN** one foreign line is hidden by the rule and another by the call's mute, a dictation, the toggle or by hand
- **WHEN** the user answers "Participant"
- **THEN** only the line hidden by the rule comes back
- **AND** after a reprocess the other line is still hidden

#### Scenario: A line hidden twice

- **GIVEN** the rule hid a line and the user also excluded it by hand
- **WHEN** the user answers "Participant"
- **THEN** the line stays hidden

#### Scenario: Hide followed by keep

- **WHEN** foreign speech is hidden with "Background" and then brought back
- **THEN** the meeting has the same marks and the same visible lines as before "Background"
