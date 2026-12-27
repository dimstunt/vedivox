# meeting-editing Specification

## Purpose
Trimming, splitting and reprocessing a meeting from the window, and undoing them: changes apply as a whole or not at all and do not lose the transcript.

## Requirements

### Requirement: Trim and split change a meeting as a whole or not at all

Trim and Split of a meeting SHALL change its audio, lines and marks together: if any part fails, the meeting SHALL stay as it was, and the user SHALL see a message with the reason. A line crossed by the trim boundary SHALL be kept within the interval that stays. Undo Trim and Undo Split SHALL NOT be offered for a merged meeting, and trimming a merged meeting SHALL remove the possibility to undo the merge. A failed undo of a merge, trim or split SHALL be reported to the user with the reason.

This requirement exists because half an operation used to leave a meeting where text and sound disagreed, with nothing to go back to.

#### Scenario: A split fails

- **GIVEN** the second half of the audio could not be written during a split
- **WHEN** the split ends
- **THEN** the meeting stays whole, as before the split
- **AND** the user sees a message with the reason

#### Scenario: A line on the trim boundary

- **GIVEN** a line runs from 0:50 to 1:10
- **WHEN** the meeting is trimmed from the start to 1:00
- **THEN** the line stays and starts at the new boundary of the meeting

#### Scenario: A merged meeting

- **GIVEN** a meeting was made by merging two meetings
- **WHEN** the user trims it
- **THEN** undoing the merge is no longer offered

### Requirement: Reprocessing does not leave a meeting without a transcript

Reprocess SHALL replace the meeting transcript in one operation after the new transcript is ready: if the new one could not be saved or processing failed, the meeting SHALL keep its previous transcript, and the message SHALL say that the transcript is unchanged. Reprocessing a meeting that is already being reprocessed SHALL be refused.

This requirement exists because a failure in the middle of a reprocess used to leave the meeting empty.

#### Scenario: A reprocess fails

- **GIVEN** the meeting has a transcript
- **WHEN** reprocessing fails
- **THEN** the meeting transcript is the previous one, and the message says it is unchanged

#### Scenario: A second run

- **GIVEN** the meeting is being reprocessed
- **WHEN** the user starts Reprocess of the same meeting again
- **THEN** the second run is refused, and the first one goes on

### Requirement: Reprocessing logs what it changed

After each successful reprocess the system SHALL write a line "Reprocess report for <meeting>" to the log (`vedivox.log`): anonymous speech before and after, how much speech changed hands, and who moved to whom, largest first.

#### Scenario: Speech moves to a known speaker

- **GIVEN** a meeting where some lines belong to an unnamed voice
- **WHEN** a reprocess gives those lines to Alice
- **THEN** the log has a "Reprocess report for" line for the meeting naming the move to Alice and its length in minutes

### Requirement: The window does not delete a meeting that is being recorded or processed

Deleting from the window SHALL NOT delete a meeting that is being recorded or processed right now; a warning SHALL name such a meeting. The other selected meetings SHALL be deleted as usual.

#### Scenario: The selection includes a meeting in processing

- **GIVEN** three meetings are selected, and one of them is being processed
- **WHEN** the user deletes the selection
- **THEN** two meetings are deleted, and the one in processing stays
- **AND** the warning names it

### Requirement: An edit keeps what the user changes meanwhile

Trim, Split, Merge and Undo Merge SHALL keep a title, description, series or line changed while
their audio is being cut or joined. A meeting deleted in that time SHALL NOT come back.

This requirement exists because the audio of a long meeting takes minutes, and the edit used to
save the meeting as it had read it before.

#### Scenario: A rename during a split

- **GIVEN** a split is cutting the audio of a meeting
- **WHEN** the user renames the meeting and corrects a line
- **THEN** after the split the new title and the corrected line are there

### Requirement: Reprocess, edit and delete do not run over each other

Split, Trim and Merge SHALL be refused, changing nothing, for a meeting that is being recorded,
processed or reprocessed, and their undos for one that is being reprocessed; Reprocess SHALL be
refused for a meeting being edited. A meeting under either SHALL NOT be deleted. The refusal SHALL say that the meeting is busy, in the
window and in the command line.

#### Scenario: A trim during a reprocess

- **GIVEN** a meeting is being reprocessed
- **WHEN** the user trims it
- **THEN** the trim is refused with a message, and the reprocess goes on

#### Scenario: A deletion during a merge

- **GIVEN** a merge of two meetings is running
- **WHEN** one of them is deleted from the command line
- **THEN** nothing is deleted, and the answer says the meeting is being edited
