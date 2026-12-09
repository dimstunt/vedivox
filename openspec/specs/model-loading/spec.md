# model-loading Specification

## Purpose

Warm-up of the transcription and diarization models at app launch, and what the user sees meanwhile.
The capability describes when reporting the load is appropriate, what is shown, how an error behaves
and what happens on a retry.

## Requirements

### Requirement: Loading is reported only when it is noticeable

The system SHALL report the model warm-up only if the warm-up has not finished within the
noticeability threshold — 500 ms from its start. If the warm-up fits within the threshold, no
loading message SHALL appear, not even for an instant.

The threshold exists because the warm-up runs at every launch, not only the first: on models already
downloaded it takes fractions of a second (in the log, preparing the diarizer took 0.29 s and
0.14 s), and a message about it would be a flash that cannot be read.

#### Scenario: An ordinary launch with models ready

- **GIVEN** the models are already downloaded to disk
- **WHEN** the user launches the app and opens the main window
- **THEN** no model loading message appears, not even for an instant

#### Scenario: A long load

- **GIVEN** the models are not on disk
- **WHEN** the user launches the app and opens the main window
- **THEN** a loading message appears
- **AND** it shows which stage is running — transcription or diarization
- **AND** for a stage that reports its fraction done, the fraction is shown in percent

#### Scenario: The load finished

- **GIVEN** the loading message is shown
- **WHEN** the warm-up finishes successfully
- **THEN** the message disappears

### Requirement: The loading message does not claim what it does not know

The text of the loading message SHALL describe only the current stage and its progress. It SHALL NOT
claim that this is the first launch or that the load happens once — the warm-up runs at every launch,
and the app does not tell the first launch apart.

#### Scenario: The text on a repeated load

- **GIVEN** the app is not launched for the first time, and the load is long enough for the message to appear
- **WHEN** the user reads the message
- **THEN** it says nothing about a first launch or a one-time load

### Requirement: The progress shown belongs to the current run

The system SHALL show only the progress of the current warm-up run. Data of a run that has already
finished or was superseded by a new one SHALL NOT appear on screen.

Without this, late progress reports arrive after the run is over and write the state back: it stays
filled until the end of the session, and the next attempt starts with someone else's data.

#### Scenario: The state after a run finishes

- **GIVEN** the warm-up finished — successfully or with an error
- **WHEN** enough time passes for all delayed progress reports to be delivered
- **THEN** the progress state is empty

#### Scenario: A retry does not show someone else's progress

- **GIVEN** the previous warm-up run has finished
- **WHEN** the user starts a new attempt
- **THEN** only the progress of the new attempt is shown
- **AND** the values of the previous run do not appear

### Requirement: A failed load stays visible until it is resolved

On a warm-up error the system SHALL show an error message ("Could not load models") with its cause
and a "Retry" action. The message SHALL stay visible until the user starts a retry or the models get
loaded another way (processing a recording or a reprocess loads them): an unresolved problem does not
disappear by itself.

This requirement exists because before it an offline launch failed completely silently — the error
was written to the state but shown by nothing.

#### Scenario: A load error

- **GIVEN** the models could not be downloaded
- **WHEN** the warm-up ends with an error
- **THEN** an error message with its cause is visible
- **AND** the "Retry" action is available

#### Scenario: The error does not disappear by itself

- **GIVEN** a load error message is shown
- **WHEN** the user does nothing
- **THEN** the message stays visible

#### Scenario: A retry after an error

- **GIVEN** a load error message is shown
- **WHEN** the user presses "Retry"
- **THEN** a new warm-up run starts
- **AND** the error message gives way to the state of the current run
