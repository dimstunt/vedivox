# term-vocabulary Specification

## Purpose
The user's term vocabulary, which fixes transliteration in meeting transcripts
and in dictation: where the user finds it and when its edits take effect.

## Requirements

### Requirement: The vocabulary opens from Settings

Settings → Transcript → Speech recognition SHALL have a Vocabulary row with an
Open button that opens the vocabulary file in the default editor. If the file
does not exist, it SHALL be created from a template with an explanatory header
before opening. The template SHALL NOT contain active replacements: its
examples are commented out. The row's caption SHALL say that edits apply to
the next processing, and that already processed meetings need Reprocess.

#### Scenario: No file yet

- **GIVEN** the vocabulary file does not exist
- **WHEN** the user presses the vocabulary button in Settings
- **THEN** the file is created from the template and opened in the default editor

#### Scenario: The file has been edited

- **GIVEN** the user has already edited the vocabulary
- **WHEN** they press the vocabulary button
- **THEN** their file opens, and its contents are not overwritten with the template

#### Scenario: The template changes nothing

- **GIVEN** the vocabulary file was created from the template and not edited
- **WHEN** a meeting is processed
- **THEN** the transcript is the same as without a vocabulary

### Requirement: Vocabulary edits apply without a restart

Saved vocabulary edits SHALL apply to every meeting processing (end of
recording, import, Reprocess) started after the save, and to every dictation
started after the save, without restarting Vedivox. Already saved transcripts
SHALL NOT change until the meeting is reprocessed.

#### Scenario: A new term and Reprocess

- **GIVEN** Vedivox is running, and in an old meeting a term is written as a transliteration
- **WHEN** the user adds the term with that alias to the vocabulary, saves the file and runs Reprocess on the meeting
- **THEN** the new transcript has the term in its canonical spelling

#### Scenario: A new term in dictation

- **GIVEN** Vedivox is running and dictation has already been used in this session
- **WHEN** the user adds a term to the vocabulary and starts a new dictation with that word
- **THEN** the inserted text contains the canonical spelling

### Requirement: Short terms match exactly, phrases word by word

An alias of 2 or 3 letters SHALL rewrite only a whole word equal to it, whatever
the case, and never a similar one. A single-letter alias SHALL do nothing. An
alias of several words SHALL rewrite those words standing one after another,
separated by a space or a hyphen (or by what the alias has between them); each
word follows the rules of a lone word, and the longest matching alias wins. A
canonical spelling of several words SHALL stay as it is.

#### Scenario: A short alias

- **GIVEN** the vocabulary has the line `API: апи`
- **WHEN** a transcript has the word "апи" and similar ordinary words
- **THEN** only "апи" becomes "API"

#### Scenario: A phrase

- **GIVEN** the vocabulary has the line `Google Cloud: гугл клауд`
- **WHEN** the two words stand together, and elsewhere with a full stop or a comma between them
- **THEN** the first becomes "Google Cloud" and the second stays

### Requirement: The log says what the vocabulary did

Every processing and every dictation SHALL write one log line with the number of
terms loaded, the number of unreadable lines if any, and the number of
replacements made, not counting restored «ё».

#### Scenario: A line that cannot be read

- **GIVEN** the vocabulary has two terms and a line with nothing before the colon
- **WHEN** a meeting is processed
- **THEN** the log has a line with 2 terms, 1 unreadable line and the number of replacements
