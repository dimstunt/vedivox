# meeting-merge Specification

## Purpose
Merging two meetings into one from the Vedivox interface: where to start it, what the user sees while it runs, and why starting it again does not damage the recording.

## Requirements

### Requirement: A merge starts from the sidebar context menu

When exactly two meetings are selected in the sidebar, the context menu of the selection SHALL contain the item "Merge Meetings". The item SHALL merge the meetings in chronological order: the later meeting is appended to the end of the earlier one, the earlier one stays, and the later one disappears from the list. With one selected meeting, or with three or more, the item SHALL NOT be there. A merge SHALL be undoable with the Undo Merge button in the transcript header while the undo copy exists.

#### Scenario: Two meetings selected

- **GIVEN** two meetings are selected in the sidebar
- **WHEN** the user opens the context menu and chooses "Merge Meetings"
- **THEN** one meeting remains in the list, and its duration is the sum of the two
- **AND** its audio and transcript hold both meetings in time order

#### Scenario: Three meetings selected

- **GIVEN** three meetings are selected in the sidebar
- **WHEN** the user opens the context menu
- **THEN** there is no "Merge Meetings" item

### Requirement: A running merge is visible and does not start twice

From the start of a merge until its end, the main window SHALL show a "Merging meetings…" banner, and the "Merge Meetings" item SHALL be disabled. A merge request that arrives while an earlier merge, split or trim is still running SHALL be refused with a message to the user and written to the log. The audio of the merged meeting SHALL contain each of the two meetings exactly once.

This requirement exists because a merge with no indicator looked for several seconds as if nothing had happened. A second click started it again, and the later half of the microphone track was appended twice.

#### Scenario: Double click

- **GIVEN** a merge of two meetings has started and is still running
- **WHEN** the user chooses "Merge Meetings" again
- **THEN** the second merge does not start
- **AND** the duration of each track of the merged meeting equals the sum of the durations of the two meetings

#### Scenario: The indicator

- **GIVEN** the user chose "Merge Meetings"
- **WHEN** the merge is running
- **THEN** a "Merging meetings…" banner with an indicator is shown at the top of the window
- **AND** the banner disappears when the merge ends

### Requirement: A merge does not lose the data of the later meeting

A merge SHALL be refused, changing nothing, if either of the two meetings is still being recorded or processed, if the later meeting has a track with nothing to join it to, or if the later meeting still holds the original imported file. Every track SHALL be joined and checked before any of them is replaced, so a failed merge leaves both meetings as they were. The description, tags and exclusion marks of the later meeting SHALL be carried over to the merged one. Undo Merge SHALL give each meeting back its lines and audio. If the earlier meeting has no duration, for example after a quit in the middle of a recording, the shift of the later meeting SHALL be taken from the length of the earlier meeting's track.

This requirement exists because a merge deletes the later meeting: whatever is not carried over is lost with it.

#### Scenario: The later meeting is still being processed

- **GIVEN** one of the two selected meetings is being processed
- **WHEN** the user merges them
- **THEN** the merge is refused, and both meetings are unchanged

#### Scenario: The description of the later meeting

- **GIVEN** the later meeting has a description and tags
- **WHEN** the meetings are merged
- **THEN** the merged meeting has that description and those tags

#### Scenario: Undo Merge

- **GIVEN** two meetings were merged
- **WHEN** the user chooses Undo Merge
- **THEN** each meeting again has its own lines and audio
