# transcript-interaction Specification

## Purpose
What a click and a ⌘-click on the text of a run do in the meeting transcript:
seeking to a chunk, and copying a chunk's text without losing the ability to
seek by clicking anywhere in the run.

## Requirements

### Requirement: Clicking a chunk's text seeks to its start

A plain click (no modifiers) anywhere on a chunk's text, on its `[MM:SS]` chip
or on the separator after it SHALL seek playback to the start of that chunk.
A click on the time range in the left column SHALL seek to the start of the
run, as before.

#### Scenario: Click in the middle of a phrase

- **GIVEN** a run is split into chunks and the second one starts at 1:20
- **WHEN** the user clicks a word in the middle of the second chunk's text
- **THEN** playback seeks to 1:20

### Requirement: ⌘-click copies a chunk's text

A ⌘-click on a chunk's text or on its chip SHALL put that chunk's text on the
clipboard (the words of its segments joined by spaces, with no timecode,
speaker name or URL) and SHALL NOT seek playback. Search highlighting SHALL NOT
affect the copied text.

#### Scenario: ⌘-click on a phrase

- **GIVEN** the second chunk of a run starts at 1:20 and contains "let's move the release"
- **WHEN** the user ⌘-clicks the word "move"
- **THEN** the clipboard holds "let's move the release"
- **AND** the playback position does not change

#### Scenario: ⌘-click while searching

- **GIVEN** "release" is typed into search and the word is highlighted in a chunk
- **WHEN** the user ⌘-clicks that chunk
- **THEN** the clipboard holds the chunk's plain text with no markup

### Requirement: Copying a run from the context menu is unchanged

The run context menu item "Copy Text" SHALL put the whole run on the clipboard
with the speaker name, the time range and the segment timecodes, as before
this change.

#### Scenario: Copy Text from the menu

- **WHEN** the user picks "Copy Text" in a run's context menu
- **THEN** the clipboard holds the header "<speaker> <from>—<to>:" and the segment text with `[MM:SS]` timecodes

### Requirement: The window shows labels as words, machine output as is

The meeting window (the transcript and the speaker filter) SHALL show the
automatic voice label `speaker_N` as "Speaker N", and the live text of a
recording in progress SHALL show the owner's speech as "You" and the shared
label of the other side as "Others". The command line, machine output and MCP
SHALL return the raw `speaker_N`, `me` and `others`.

This requirement exists because the window is read by a person, while machine
output is read by scripts and agents that need a stable label.

#### Scenario: An unnamed voice in the window

- **GIVEN** the transcript has runs of a voice labelled `speaker_3`
- **WHEN** the meeting window is open
- **THEN** the runs and the speaker filter read "Speaker 3"

#### Scenario: The same voice on the command line

- **WHEN** the transcript of this meeting is requested with `vedivox transcript --json`
- **THEN** the runs are labelled `speaker_3`
