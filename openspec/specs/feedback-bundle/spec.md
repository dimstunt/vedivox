# feedback-bundle Specification

## Purpose

How a Vedivox user packs, with one command, everything the owner needs to look into a
problem into one archive to send, and nothing beyond that: no meeting database, no
audio.

## Requirements

### Requirement: The command packs a feedback archive

`vedivox feedback` SHALL create a zip archive whose name contains the date and time of
creation, on the user's Desktop by default, or in the folder given with `--output`.
The archive SHALL contain: the feedback notes from `~/.claude/vedivox/feedback`, the
current app log and all its rotated files, and a text file with system information:
the version and build number of the installed Vedivox, the macOS version and the
overview that `vedivox status` shows without arguments. The command SHALL print the
path of the created archive to stdout, or with `--json` a JSON object with the key
`path`, and exit with code 0.

This requirement exists because without it feedback arrives in pieces: the note first,
the log and the version after a follow-up question.

#### Scenario: Full set

- **GIVEN** the feedback notes folder has notes, and the logs folder has `vedivox.log` and the rotated `vedivox.1.log`, `vedivox.2.log`
- **WHEN** the user runs `vedivox feedback`
- **THEN** `vedivox-feedback-<date-time>.zip` appears on the Desktop
- **AND** it holds all the notes, all three log files and `system.txt` with the Vedivox version and build, the macOS version and the output of `vedivox status`
- **AND** stdout holds only the archive path, and the exit code is zero

#### Scenario: Another destination folder

- **WHEN** the command runs with `--output <folder>`
- **THEN** the archive is created in that folder, not on the Desktop

#### Scenario: Machine output

- **WHEN** the command runs with `--json`
- **THEN** stdout is one JSON object with the key `path` pointing to the archive

### Requirement: The archive never contains the database or audio

The feedback archive SHALL NOT contain the meeting database, its auxiliary files or the
meetings' audio files, whatever lies in the Vedivox data folder and in the notes
folder.

This requirement exists because the database and the audio are the meetings' whole
content; the log is enough to look into a problem, and other people's conversations
must not be sent to the owner.

#### Scenario: Data folder with a database and audio

- **GIVEN** the Vedivox data folder holds the database and meeting audio
- **WHEN** the user packs a feedback archive
- **THEN** the archive has no database file and no audio file

### Requirement: The command warns about personal data in the log

On every successful run `vedivox feedback` SHALL write to stderr a warning that the logs
contain meeting titles, speaker names and file paths, and that the archive is worth
reviewing before sending. The warning SHALL NOT go to stdout, `--json` included.

This requirement exists because the log records command parameters (meeting titles on
recording start and import) and candidate names during speaker recognition, and the
user must know this before sending.

#### Scenario: Warning while packing

- **WHEN** the user packs a feedback archive
- **THEN** stderr holds a warning about meeting titles and speaker names
- **AND** stdout holds only the archive path

### Requirement: A missing part does not prevent the archive

If there are no feedback notes, the app is not installed in `/Applications`, the
database is unavailable or the app is not running, the command SHALL still create the
archive from what there is, and SHALL note in the system information file which part
is missing and why. If the archive cannot be created (the destination folder is not
writable), the command SHALL exit with code 3, a message on stderr and empty stdout.

This requirement exists because the archive is needed exactly when something is
broken, and refusing to pack it because of a broken part leaves the owner without the
log.

#### Scenario: No notes and no database

- **GIVEN** the feedback notes folder does not exist, and the database is unavailable
- **WHEN** the user packs a feedback archive
- **THEN** the archive is created with the logs and the system information file
- **AND** in place of the `vedivox status` output the file gives the reason it is unavailable
- **AND** the exit code is zero

#### Scenario: Destination folder not writable

- **GIVEN** the destination folder is not writable
- **WHEN** the user packs a feedback archive
- **THEN** the exit code is 3, stderr names the reason, and stdout is empty

### Requirement: The archive is packed when writing is allowed only in the temporary folder

`vedivox feedback` SHALL stage the archive contents in a temporary folder under the
`TMPDIR` environment variable, or under the user's system temporary folder when it is
not set, and SHALL remove that folder after packing. Write access to that folder and
to the destination folder SHALL be enough to pack.

This requirement exists because an agent that packs the archive following the
`vedivox` skill runs in a sandbox that may write only to `TMPDIR` and to allowed
folders, and staging in the system temporary folder failed there with "could not
stage the archive".

#### Scenario: Writing allowed only in the temporary folder and the destination folder

- **GIVEN** the process may write only to the folder from `TMPDIR` and to the destination folder
- **WHEN** the user packs a feedback archive into that folder
- **THEN** the archive is created, and the exit code is zero
- **AND** no staging folder is left in the temporary folder
