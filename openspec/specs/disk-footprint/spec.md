# disk-footprint Specification

## Purpose

How much disk space meeting audio takes and what limits its growth: the format tracks are stored in, re-encoding the already recorded archive, and how long the undo copies of audio live. Rotation of database backups is described in `data-safety`.

## Requirements

### Requirement: Meeting audio is stored in a format made for speech

A stored track of a new recording, an import or a meeting merge SHALL take no more than 30 MB per hour of sound. The storage preset is AAC-LC mono at 64 kbps and 24 kHz (28.8 MB/h nominal, about 24 MB/h measured), chosen on 2026-10-02. A source with a sample rate below 24 kHz SHALL be stored at its own rate with a bitrate no higher than the encoder ceiling for that rate (8 kHz: 24 kbps, 11.025 kHz: 32 kbps, 16 kHz: 48 kbps). The stored track SHALL play in the app, and reprocessing SHALL work from it. The limit SHALL hold for any source sample rate, and no supported rate SHALL make the app crash.

The first recognition and diarization of a new recording SHALL run on the uncompressed source, as before. The storage format SHALL NOT affect the transcript produced by the first processing.

This requirement exists because tracks used to be stored at 128 kbps, about 53 MB per hour. The models get sound at 16 kHz, so that bitrate is wasted on them, and the archive grew by about 4 GB a month. A meeting merge exported its result at 48 kHz and about 245 kbps, bringing the meeting back to its old size or more.

#### Scenario: A regular call recording

- **GIVEN** a one-hour meeting with two tracks was recorded
- **WHEN** processing is done
- **THEN** each stored track takes no more than 30 MB
- **AND** the transcript was made from the uncompressed source

#### Scenario: A Bluetooth microphone at 16 kHz

- **GIVEN** the microphone track was recorded at 16 kHz
- **WHEN** the track is stored
- **THEN** storing succeeds
- **AND** the track plays

#### Scenario: Importing a file with a high sample rate

- **GIVEN** the user imports a file at 192 kHz
- **WHEN** the track is stored
- **THEN** the app does not crash
- **AND** the stored track fits within the size limit

#### Scenario: Merging meetings

- **GIVEN** the user merges two meetings
- **WHEN** the merged track is stored
- **THEN** it is stored in the storage preset, not in the default export format

#### Scenario: The tracks of a meeting stay in sync

- **GIVEN** a meeting has a microphone track and a system track
- **WHEN** both are stored in the storage format
- **THEN** one and the same event in the two tracks is off by no more than 10 ms

### Requirement: The archive is re-encoded only on an explicit command

Already stored tracks SHALL be re-encoded to the storage format only on an explicit user command (`vedivox audio compact`). Without such a command the system SHALL NOT re-encode previously recorded audio. The command SHALL be carried out by the app that owns the data directory. If the app is not running, the command SHALL fail with the "data unavailable" exit code (3) and SHALL NOT launch the app, rather than work on the files behind its back.

The dry run of the command (`--dry-run`) SHALL report how many tracks would be re-encoded and how much space that would free, and SHALL NOT change any file. A request to the app that does not explicitly ask for the real run SHALL be handled as a dry run.

This requirement exists because lossy re-encoding is irreversible. It is the user's decision, not a side effect of an app update.

#### Scenario: Dry run

- **WHEN** the user runs the command as a dry run
- **THEN** they see the number of tracks to re-encode and the expected savings
- **AND** no file is changed

#### Scenario: The mode is not given explicitly

- **WHEN** the app gets a re-encode request that does not explicitly ask for the real run, or carries an unrecognized value
- **THEN** the request is handled as a dry run
- **AND** no file is changed

#### Scenario: The app is not running

- **GIVEN** the app is not running
- **WHEN** the user runs the command
- **THEN** the command fails with the "data unavailable" exit code
- **AND** the app is not launched
- **AND** no file is changed

#### Scenario: App update

- **GIVEN** a version with a new storage format is released
- **WHEN** the user updates and launches the app
- **THEN** previously recorded tracks stay byte for byte the same

### Requirement: A re-encoded track replaces the original only after a check

The command SHALL re-encode every `.m4a` track in a meeting directory, undo copies included. Each re-encoded track SHALL be checked against the original before the swap by the same rules as any audio conversion: matching duration, and energy wherever there was energy. It SHALL also be checked that the shift against the original is no more than 10 ms. If the check fails, the original SHALL stay in place and the track SHALL appear in the command report as not converted. The swap SHALL be atomic: at any moment, including after the command is interrupted, every meeting SHALL have a playable track under its old name.

Re-encoding SHALL NOT change the transcript, speakers, marks or any other data of the meeting in the database.

#### Scenario: The check fails

- **GIVEN** the re-encoded copy is shorter than the original, silent where the original had sound, or shifted against it by more than 10 ms
- **WHEN** the command checks the copy
- **THEN** the original stays in place
- **AND** the report names this meeting and track
- **AND** the exit code is not zero

#### Scenario: The command is interrupted

- **GIVEN** the command is re-encoding the archive
- **WHEN** the app quits in the middle of the work
- **THEN** every meeting opens and plays
- **AND** running the command again continues with the remaining tracks

#### Scenario: Reprocessing after re-encoding

- **GIVEN** the tracks of a meeting were re-encoded
- **WHEN** the user starts a reprocess
- **THEN** processing succeeds and produces a transcript

### Requirement: Re-encoding leaves busy and already compact audio alone

The command SHALL go through meetings from oldest to newest and handle only meetings whose processing is done or that need attention; meetings being recorded or processed right now SHALL be skipped. It SHALL skip tracks whose bitrate exceeds the storage format by no more than 20 % (76.8 kbps), so a second run changes nothing. Zero-size and unreadable tracks, as well as WAV, `.bak` and `.preshift` files in a meeting directory, the command SHALL NOT change and SHALL list in the report. Before each meeting and each track it re-encodes, the command SHALL check whether a recording or a dictation is running; if one is, the command SHALL stop without starting the next track and report that the work is not complete. At most one run of the command SHALL go at a time; a second one SHALL be refused without changing anything.

#### Scenario: A second run

- **GIVEN** the command has already gone through the whole archive
- **WHEN** it is run again
- **THEN** no file is changed
- **AND** the report says there is nothing to re-encode

#### Scenario: A meeting is being processed

- **GIVEN** a meeting is being transcribed right now
- **WHEN** the command reaches it
- **THEN** its tracks are not changed
- **AND** the report counts it as skipped

#### Scenario: A recording starts

- **GIVEN** the command is re-encoding the archive
- **WHEN** the user starts a recording
- **THEN** the command finishes the current track and stops
- **AND** the exit code and the output say that only part of the archive was handled

#### Scenario: A recording is already running

- **GIVEN** a recording is running
- **WHEN** the user runs the command
- **THEN** no file is changed
- **AND** the exit code is not zero, and the output suggests running the command after the recording

### Requirement: Undo copies live for a limited time

An audio copy kept to undo a trim, split or merge of a meeting SHALL be deleted at app launch if more than 7 days have passed since the operation. The possibility of that undo SHALL go with it. The system SHALL NOT offer an undo whose audio copy is already gone, and SHALL NOT keep an audio copy for an undo that is no longer offered. The age of a copy SHALL be counted from the operation, not from the original recording: a fresh trim of an old meeting keeps its undo.

This requirement exists because these copies used to be never deleted and took 2.4 GB, about an eighth of all audio. The term was set at 30 days on 2026-10-02 and cut to 7 on 2026-10-07: a mistake in a split or merge is noticed right away.

#### Scenario: A copy past the term

- **GIVEN** the meeting was trimmed more than 7 days ago
- **WHEN** the app launches
- **THEN** the audio copy for undoing the trim is deleted
- **AND** undoing the trim is not offered for this meeting

#### Scenario: A fresh copy

- **GIVEN** the meeting was split yesterday
- **WHEN** the app launches
- **THEN** undoing the split is available and restores the whole sound

#### Scenario: A fresh trim of an old recording

- **GIVEN** a meeting recorded a month ago was trimmed yesterday
- **WHEN** the app launches
- **THEN** the copy for undoing the trim is intact and the undo is offered

#### Scenario: An undo without the operation record

- **GIVEN** the audio copy for undoing a split is left, but the record of the operation is gone
- **WHEN** the user opens the meeting
- **THEN** undoing the split is not offered
- **AND** the first launch after the term deletes the remaining copy
