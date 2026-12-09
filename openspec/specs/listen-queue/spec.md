# listen-queue Specification

## Purpose
The Listen section: unnamed voices of meetings that sound like known people, or that recur across
meetings, which the user checks by ear and decides with one key; what enters the queue, what an
item lets you hear, how a decision applies to the meeting voice and survives reprocessing, and how
to use the same queue from the command line.

## Requirements

### Requirement: A queue of voices to check by ear
The system SHALL collect a queue of voices that automation did not name but that sound like a known
person. A queue item is a voice of a record in a meeting: all non-excluded lines of that record in
that meeting. A voice SHALL enter the queue when all conditions hold:
- the record is anonymous;
- the voice has at least 60 s of non-excluded speech;
- its similarity to the closest confirmed canonical of the same space is at least 0.65;
- the voice was not skipped before.

The queue SHALL be ordered by seconds of speech at stake, descending. Meetings that are still being
recorded or processed MUST NOT give items.

This requirement exists because only a person can recognise someone by ear, and without a queue
this work was done around the app — one line at a time and through a go-between.

#### Scenario: An unnamed voice that sounds like someone known
- **WHEN** a meeting has an anonymous record with 7 minutes of speech, and its voice has similarity 0.71 to a confirmed speaker's canonical
- **THEN** this voice is in the queue, and among the candidates this speaker comes first with 0.71

#### Scenario: A short or unlike voice
- **WHEN** an anonymous record speaks for 40 seconds, or its best similarity to confirmed canonicals is 0.5
- **THEN** it is not in the queue

#### Scenario: A meeting being processed
- **WHEN** a meeting is in the processing status
- **THEN** its voices do not enter the queue until processing is finished

### Requirement: Unnamed voices that recur across meetings
The queue SHALL also show, as one item, an anonymous voice that sounds like no confirmed person but
recurs in three or more meetings, with at least 60 s of non-excluded speech in each. Voices of
different meetings SHALL join while their mean similarity is at least 0.70; only meetings processed
by the offline diarizer take part. Such an item SHALL read "Unnamed voice in N meetings", give one
fragment from each meeting with that meeting's title, and apply a decision to every meeting it
spans. A skipped recurring voice SHALL come back when it turns up in a new meeting. The item SHALL
NOT show under a meeting filter. On the command line its id is its records' ids joined by `+`, and
`vedivox queue assign` and `vedivox queue skip` take it as is.

#### Scenario: A regular nobody has named
- **WHEN** an anonymous voice like no confirmed person speaks 2 minutes in each of four meetings
- **THEN** the queue has one item "Unnamed voice in 4 meetings" with a fragment from each of them

#### Scenario: Naming a recurring voice
- **WHEN** the user answers "new: Gleb Novikov" on such an item
- **THEN** the voice's lines in all four meetings belong to Gleb Novikov

### Requirement: A queue item lets you hear the voice and compare it with candidates
An item SHALL show:
- the meeting and the seconds of the voice's speech;
- a fragment to listen to — the longest continuous stretch of the voice's speech, with a step to the
  next stretches by descending length; a stretch longer than fifteen seconds plays only its first
  fifteen;
- the transcript line of the fragment;
- up to three candidates with their similarity.

For each candidate the system SHALL let the user hear a sample of their voice from another meeting.

#### Scenario: Listening to a fragment
- **WHEN** the user selects an item
- **THEN** the voice's longest stretch of speech plays from the right track, and playback stops at the end of the stretch, but no later than fifteen seconds in

#### Scenario: Comparing with a candidate
- **WHEN** the user asks for the second candidate's sample
- **THEN** a line of that candidate from another meeting plays

### Requirement: A decision on an item applies to the whole meeting voice
The decision "this is X", "a new person with a name" or "skip" SHALL apply in one action to all
lines of the item. The decisions "this is X" and "a new person" SHALL:
- move the lines to the chosen speaker and confirm them;
- write a verdict over their intervals;
- recalculate the canonicals of the receiver and of the previous owner.

The outcome of the canonical recalculation SHALL be visible to whoever made the decision. After a
decision the queue SHALL be recomputed: the decided item disappears, the similarities of the rest
take the new canonicals into account. A new name that matches an existing record SHALL bring the
lines to it.

#### Scenario: "This is X" on a voice of 200 lines
- **WHEN** the user answers "this is Alice" on an item with 200 lines
- **THEN** all 200 lines belong to Alice, the anonymous record is gone from the meeting, Alice's canonical is recalculated, and the recalculation outcome is shown

#### Scenario: A new person
- **WHEN** the user answers "new: Gleb Novikov", and there is no record with that name
- **THEN** a confirmed record "Gleb Novikov" is created, and the item's lines belong to it

#### Scenario: Skip
- **WHEN** the user skips an item
- **THEN** the lines stay with the anonymous record, and the item no longer shows in the queue, except with Skipped turned on

### Requirement: A skip survives reprocessing
A skip SHALL be stored as intervals of meeting time. After reprocessing, a voice whose lines are at
least half covered by a skip SHALL NOT come back to the queue.

#### Scenario: Reprocessing a meeting with a skipped voice
- **WHEN** a meeting where a voice was skipped is processed again, and the same voice again became an anonymous record
- **THEN** this voice is not in the queue

### Requirement: Splitting a voice that is two people
The system SHALL let the user split an item between its first two candidates: each line goes to the
candidate whose canonical its own vector is closest to, when it has similarity of at least 0.70 to
that candidate and leads the other by a margin (0.05 by default). A line that clearly sounds like
neither SHALL stay where it was. Moved lines go through the ordinary decision, with its verdicts and
recalculations. The split SHALL need two candidates.

#### Scenario: Two people in one voice
- **WHEN** an item's lines are partly Alice's and partly Boris's, and they are candidates 1 and 2, and the user presses the split key
- **THEN** Alice's lines belong to Alice, Boris's to Boris, and lines that sound clearly like neither stay unnamed

### Requirement: The queue is driven from the keyboard
When keyboard focus is not in a text field, the queue section SHALL do without a mouse:
- play and pause the fragment;
- move between fragments and between items;
- choose a candidate by number and hear a candidate's sample;
- type a new name;
- pick another speaker by search;
- split between candidates 1 and 2;
- skip;
- open the meeting at the fragment.

After a decision the next item SHALL be selected.

#### Scenario: A decision from the keyboard
- **GIVEN** the queue section is open, focus is not in a text field
- **WHEN** the user presses the key of the first candidate
- **THEN** the decision "this is candidate 1" is applied, and the next item is selected and plays

#### Scenario: A name is typed into the field
- **GIVEN** the new-name field is open
- **WHEN** the user types a name containing digits and the letter S
- **THEN** the characters go into the field and do not trigger queue actions

### Requirement: The queue and decisions are available from the command line
The command line SHALL give:
- the queue list in the same order and with the same fields as the app's section, with
  machine-readable output;
- the decisions "this is X", "a new person", "skip" and the split on an item;
- moving all lines of a track covered by a range of meeting time to a speaker, writing a verdict;
- pinning the current attribution of confirmed speakers in the given meetings.

The actions SHALL run through the same code as in the app and report their outcome, the canonical
recalculation outcome included. A missing item SHALL give the "not found" exit code.

This requirement exists because attribution by ear was done by Claude through the command line, and
one decision on a voice cost hundreds of calls, one line each.

#### Scenario: Moving a range
- **WHEN** Claude moves the interval 12:04–19:30 of a meeting's system track to a speaker
- **THEN** all lines of that track covered by the interval at least by half belong to the speaker, the verdict is written, the canonicals are recalculated, and the response names the number of lines and the recalculation outcome

#### Scenario: Pinning without confirmation
- **WHEN** pinning is called without the confirmation flag
- **THEN** nothing is written, and the output lists the meeting's speakers and the seconds that would be pinned

#### Scenario: The item is gone after a reprocess
- **WHEN** a decision is sent for an item whose anonymous record was deleted by reprocessing
- **THEN** the command exits with the "not found" code, and nothing changes
