# dictation-history Specification

## Purpose

A list of past dictations with their text. It exists because before it the only copy of what was dictated was the clipboard: once it was overwritten, forty-nine seconds of speech were gone without a trace.

## Requirements

### Requirement: The text of every dictation is saved

The system SHALL save the recognized text of every dictation together with its time and duration, whether or not it could be inserted into an app.

#### Scenario: Successful insertion

- **WHEN** a dictation finished and the text was inserted into an app
- **THEN** an entry for it appears in the history with the text, time and duration

#### Scenario: Insertion failed

- **WHEN** a dictation finished, but the text could not be inserted and stayed on the clipboard
- **THEN** an entry for it still appears in the history
- **AND** the entry shows that insertion failed

#### Scenario: Clipboard overwritten

- **GIVEN** the dictated text stayed only on the clipboard and insertion failed
- **WHEN** the user copied something else, losing the clipboard contents
- **THEN** the dictated text is still available in the history

### Requirement: Dictated text can be put back to work

The system SHALL let the user copy the text of any history entry to the clipboard.

#### Scenario: Copying from the history

- **WHEN** the user chooses copy on a history entry
- **THEN** its text is put on the clipboard
- **AND** the user gets a confirmation that the copy happened

The confirmation is part of the requirement, not decoration. Copying by its nature leaves no trace on screen, so a successful press and a dead button look the same.

### Requirement: Audio of recent dictations is kept for re-recognition

The system SHALL keep the audio of a limited number of the most recent dictations and SHALL delete the audio of older ones, keeping their text.

The limit exists so that the folder does not grow without bound: nobody is going to clean it by hand.

#### Scenario: Re-recognition without dictating again

- **GIVEN** a history entry whose audio is kept
- **WHEN** the user starts re-recognition of that entry
- **THEN** the entry's text is updated with the result of the new recognition
- **AND** there is no need to dictate again
- **AND** while recognition runs, that is visible, and starting it again meanwhile is not possible

#### Scenario: Re-recognition gave the same text

- **GIVEN** a history entry whose audio is kept
- **WHEN** re-recognition returned text no different from the saved one
- **THEN** the user is told that recognition ran and the text did not change

This is a normal outcome, not a failure: the same model on the same audio usually gives the same result. Without a separate message a successful recognition is indistinguishable from an unpressed button.

#### Scenario: Old entry without audio

- **GIVEN** a history entry whose audio has already been deleted by the limit
- **WHEN** the user looks at that entry
- **THEN** its text is available
- **AND** re-recognition is not offered for it

#### Scenario: Going over the limit

- **GIVEN** audio is kept for the maximum number of dictations
- **WHEN** the user makes one more dictation
- **THEN** the audio of the oldest of them is deleted
- **AND** its text stays in the history

### Requirement: The history is reachable from the app and shows how much it holds

The system SHALL show the dictation history as a separate section of the app, and next to it the actual number of saved entries.

#### Scenario: History section

- **WHEN** the user opens the Dictations section
- **THEN** they see the list of saved dictations, newest first
- **AND** their number is shown next to the section name

#### Scenario: Empty history

- **GIVEN** there have been no dictations yet
- **WHEN** the user opens the Dictations section
- **THEN** they see that there are no entries
- **AND** no number is shown next to the section name

### Requirement: A history entry can be deleted

The system SHALL let the user delete a history entry together with its audio.

#### Scenario: Deleting an entry

- **WHEN** the user deletes a history entry
- **THEN** it disappears from the list
- **AND** its audio, if it was kept, is deleted too

### Requirement: A dictation without text keeps its audio

If a recording of sufficient length produced no text, or recognition ended with an error, the system SHALL save the dictation to the history with its audio and without text. Such an entry SHALL be subject to the same limit on the number of kept audio files as the others. Too-short and cancelled dictations are not covered by this requirement: their audio is deleted.

This requirement exists because "nothing recognized" was otherwise indistinguishable from recorded silence: the clip was deleted together with the only way to check what actually happened and to recognize it again.

#### Scenario: Nothing recognized

- **WHEN** a recording of sufficient length produced no text
- **THEN** an entry without text, with time, duration and audio, appears in the history
- **AND** the list shows that it has no text, and names the input device when it was almost silent
- **AND** re-recognition is available for it

#### Scenario: Recognition ended with an error

- **WHEN** recognition ended with an error
- **THEN** an entry without text, with audio, appears in the history
- **AND** re-recognition is available for it

#### Scenario: History section open during a dictation

- **GIVEN** the Dictations section is open
- **WHEN** a dictation finishes, with or without text
- **THEN** its entry appears in the list without reopening the section

#### Scenario: Re-recognition produced text

- **GIVEN** a history entry without text, with audio
- **WHEN** re-recognition returned text
- **THEN** the entry's text is filled with that result
