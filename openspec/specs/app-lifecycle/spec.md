# app-lifecycle Specification

## Purpose
What happens to a recording, processing and dictation when Vedivox quits or crashes, and how interrupted work is finished at the next launch.

## Requirements

### Requirement: Quitting during a recording saves the recording first

On quitting the app, logging out or restarting during a recording, the system
SHALL first stop the recording (close the tracks and write the meeting's end
time) and only then exit, but no later than 10 seconds after the stop began.
The transcript of such a meeting SHALL be made at the next launch. The system
SHALL NOT ask about quitting during a recording, unless a dictation is running
too (see the next requirement).

This requirement exists because quitting mid-recording left the meeting
without an end time, and the unclosed tracks had to be repaired.

#### Scenario: ⌘Q mid-recording

- **GIVEN** a meeting recording is running and no dictation is
- **WHEN** the user presses ⌘Q
- **THEN** the app exits without a question
- **AND** the meeting has an end time and its tracks read in full
- **AND** after the next launch the meeting has a transcript

#### Scenario: The stop hangs

- **GIVEN** a recording is running, and stopping it does not finish
- **WHEN** the user logs out
- **THEN** the app exits after 10 seconds, and what was left unfinished is recovered at the next launch

### Requirement: Quitting during processing or dictation asks

If no recording is running and a meeting is being processed, quitting SHALL
ask for confirmation, with the choice to keep running or quit, and warn that
processing starts over at the next launch. If a dictation is running, quitting
SHALL ask for confirmation, even while a meeting is recording, and say that
nothing will be inserted and the recording is saved to Dictations and
transcribed at the next launch. On confirmation the dictation's audio SHALL be
saved to the history as not yet transcribed, nothing SHALL be inserted, a
running meeting recording SHALL then be stopped and saved, and playback the
dictation paused SHALL resume. If both a dictation and processing are running,
the question SHALL be about the dictation. On logout and restart the system
SHALL NOT ask; a running dictation is saved the same way.

This requirement exists because stopping a dictation before its text is
inserted and starting processing over are both costly, and neither should
happen silently.

#### Scenario: Quitting during processing

- **GIVEN** no recording is running, a meeting is being processed
- **WHEN** the user presses ⌘Q and chooses Keep Running
- **THEN** the app does not exit, and processing continues

#### Scenario: Quitting during a dictation

- **GIVEN** a dictation is running, and it paused the music
- **WHEN** the user presses ⌘Q and confirms Quit
- **THEN** nothing is inserted, the music plays again, the app exits
- **AND** at the next launch the dictation is transcribed and its text is in Dictations

#### Scenario: Restart during processing

- **GIVEN** a meeting is being processed
- **WHEN** the user restarts the Mac
- **THEN** Vedivox exits without a question, and processing starts over at the next launch

### Requirement: Interrupted work is finished at the next launch

A meeting the previous run left recording or processing SHALL be processed at
the next launch: its tracks SHALL be repaired first, an interrupted import
SHALL be processed as an import from the original file, and a meeting without
a duration SHALL get it from its track. Work started in this run, for example
by a command that opened the app, SHALL NOT count as interrupted. There SHALL
be one automatic recovery attempt per meeting: if the previous run did not
finish recovering it, the meeting SHALL be marked as an error from which
Reprocess is available, not processed again. A meeting without audio SHALL be
marked as an error. A dictation the previous run was killed in the middle of,
or saved on quit, SHALL be put into the history and transcribed, without being
inserted anywhere.

This requirement exists because a meeting whose processing crashes would
otherwise crash the app at every launch.

#### Scenario: Crash mid-recording

- **GIVEN** the app crashed during a recording
- **WHEN** Vedivox launches again
- **THEN** the meeting is processed and gets a transcript and a duration

#### Scenario: Recovery did not finish either

- **GIVEN** the previous run started recovering a meeting and did not finish
- **WHEN** Vedivox launches again
- **THEN** the meeting is marked as an error, there is no second processing, and Reprocess is available

#### Scenario: Import with the app closed

- **GIVEN** the app is closed
- **WHEN** `vedivox import <file>` runs, and the app launches for it
- **THEN** that import does not count as interrupted work and is not processed twice

#### Scenario: Crash mid-dictation

- **GIVEN** the app was killed while a dictation was recording
- **WHEN** Vedivox launches again
- **THEN** the dictation appears in Dictations and is transcribed
- **AND** its text is not inserted anywhere
