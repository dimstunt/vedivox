# cli Specification

## Purpose
Vedivox operations from the command line: the processing state and content of meetings
can be queried from a shell script, and import and reprocessing can be run in a loop,
without opening a conversation with an agent. Defines the set of operations, the
machine output contract and the meaning of exit codes.

## Requirements

### Requirement: The processing state is available from the command line

The system SHALL provide from the command line the current processing state of
meetings: a list of meetings filtered by state and dates, and the state of one named
meeting.

This requirement exists because a call needs monitoring around it: wait until a
recording has been processed and learn about it; notice that a meeting got stuck in an
intermediate state. Without it the only way to ask is a conversation with an agent, so
the check can neither be scheduled nor written as a one-liner.

#### Scenario: List of meetings in a given state

- **WHEN** a list of meetings in a processing state is requested
- **THEN** all meetings in that state are printed
- **AND** meetings in other states are not printed

#### Scenario: State of one meeting

- **WHEN** the state of a named meeting is requested
- **THEN** its current processing state is printed

#### Scenario: Meeting content

- **WHEN** the transcript of a named meeting is requested
- **THEN** its transcript is printed

### Requirement: Work in progress is distinguishable from stalled work

The system SHALL show whether a recording is in progress right now, which meeting it
belongs to and how long it has been running, and for a meeting being processed, which
stage it is at. A meeting in the recording or processing state that no running
instance of the app is working on SHALL be shown as stalled, not as in progress.

This requirement exists because the state in the database is the last state written,
not a sign of life. An app that crashed mid-recording leaves the meeting in the
recording state forever, and by that state alone it cannot be told from one being
recorded this second. A wait loop that hits such a meeting would wait forever and
never say why.

#### Scenario: A recording is in progress

- **GIVEN** the app is running and recording
- **WHEN** the state is requested
- **THEN** the recording is shown as in progress
- **AND** the meeting it belongs to is named
- **AND** how long it has been running is shown

#### Scenario: Nothing is being recorded

- **GIVEN** the app is running and not recording
- **WHEN** the state is requested
- **THEN** no meeting is shown as being recorded

#### Scenario: A meeting left in the recording state after a crash

- **GIVEN** a meeting is marked as being recorded
- **AND** no instance of the app is working with the data directory
- **WHEN** the state is requested
- **THEN** the meeting is shown as stalled, not as in progress

#### Scenario: Processing in progress

- **WHEN** the app is processing a meeting
- **THEN** the processing stage it is at is shown

### Requirement: A meeting is addressed by a shortened id

The system SHALL accept the start of a meeting id that identifies the meeting
unambiguously on a par with the full id. If the start of an id matches more than one
meeting, the system SHALL refuse and list the matches rather than pick one.

This requirement exists because a meeting id is a UUID: typing it by hand in a terminal
is impractical, and copying it into every command of a loop invites mistakes. Silently
picking one of the matches is more dangerous than refusing: an action command would
apply to the wrong meeting.

#### Scenario: The id start matches one meeting

- **WHEN** a command gets an id start that matches exactly one meeting
- **THEN** the command runs on that meeting

#### Scenario: The id start matches several meetings

- **WHEN** a command gets an id start that matches several meetings
- **THEN** the command refuses
- **AND** lists the matching meetings
- **AND** does nothing to any of them

### Requirement: Machine output is separate from human-readable output

Every command that outputs data SHALL have a machine output mode (`--json`) that can be
parsed without heuristics. Human-readable output SHALL NOT be treated as a contract:
scripts must not rely on it, and it may change.

This requirement exists because otherwise scripts start parsing output meant for eyes
and break on any format change, including changes made for readability.

#### Scenario: Machine output parses as a whole

- **WHEN** a command is run in machine mode
- **THEN** everything it writes to stdout is one valid document
- **AND** it parses without any cleanup first

#### Scenario: Empty result in machine mode

- **WHEN** in machine mode no meeting matches the query
- **THEN** a valid document with an empty list is printed
- **AND** no text message is printed in place of the document

### Requirement: Data and diagnostics do not share a stream

Data SHALL go to stdout, and error messages, warnings and hints to stderr.

This requirement exists because monitoring is a pipeline: the command's output goes to
a parser. A warning that lands in the data stream makes the document unparsable and
breaks monitoring exactly when it is needed.

#### Scenario: A warning with machine output

- **WHEN** a command in machine mode adds a warning to its result
- **THEN** the warning goes to stderr
- **AND** the document on stdout stays parsable

#### Scenario: A command refuses

- **WHEN** a command refuses
- **THEN** the reason goes to stderr

### Requirement: The exit code distinguishes success, refusal and a missing object

The exit code SHALL distinguish: the command was done; the command refused; the
requested object does not exist. Zero SHALL mean only that the command was done.

This requirement exists because a script decides by the exit code, not by the text.
Without telling "refused" from "no such meeting", a monitoring loop cannot tell a
broken check from an honest "the meeting is not there yet".

#### Scenario: The command was done

- **WHEN** the command was done
- **THEN** the exit code is zero

#### Scenario: The requested meeting does not exist

- **WHEN** a command refers to a meeting that does not exist
- **THEN** the exit code is non-zero
- **AND** differs from the code for a refusal for any other reason

#### Scenario: Invalid command arguments

- **WHEN** a command gets invalid arguments
- **THEN** the exit code is non-zero
- **AND** nothing changes

### Requirement: Unavailable data is not reported as an empty result

If the data could not be read, the system SHALL report this as a failure. Unavailable
data SHALL NOT look like no matching meetings.

This requirement exists because a wait loop polls the state until a meeting has been
processed. If an unavailable database answers with an empty list, the loop concludes
there is nothing to process and exits successfully without having waited for
anything.

#### Scenario: The database is unavailable

- **WHEN** the data could not be read
- **THEN** the command fails with a non-zero exit code
- **AND** does not print an empty list

### Requirement: An action command reports the outcome, not the delivery

The exit code and output of a command that starts an action in the app SHALL reflect
the outcome of that action. Successful delivery of the command to the app SHALL NOT by
itself give a zero exit code.

This requirement exists because a script that imports a folder of recordings continues
its loop by the exit code. If the code only means "command sent", the loop runs to the
end calmly without importing anything, which is exactly what happened to a reprocess
on 2026-08-14.

#### Scenario: The action did not happen

- **GIVEN** the command has been delivered to the app
- **WHEN** the action did not start or ended in an error
- **THEN** the exit code is non-zero
- **AND** the reason goes to stderr

#### Scenario: The action was done

- **WHEN** the app has finished the requested action
- **THEN** the exit code is zero
- **AND** the output describes the outcome of this very request

### Requirement: The command line and MCP behave the same

An operation available both from the command line and through MCP SHALL give the same
result for the same input.

This requirement exists because two independent paths to the same data drift apart: a
fix in one does not reach the other, and the user gets two different answers to one
question depending on where it was asked.

#### Scenario: One query through two interfaces

- **WHEN** the same operation with the same input is called from the command line and
  through MCP
- **THEN** both return the same data

#### Scenario: A fix in a shared operation

- **WHEN** the behaviour of an operation is fixed
- **THEN** the fix applies in both interfaces

### Requirement: Recording is started and stopped from the command line

The system SHALL let the command line start a meeting recording in the running app,
with an optional title, and stop the recording in progress (`vedivox record start`,
`vedivox record stop`). The start command SHALL answer after sound capture has really
started and SHALL name the meeting it created. The stop command SHALL answer after
capture has stopped, SHALL name the stopped meeting and SHALL NOT wait for its
processing to finish. A meeting stopped this way SHALL be processed the same way as
one stopped from the interface.

This requirement exists because recording acceptance has to be run by a script: start
a recording, play sound, stop and check the result. Without the command this is done
by hand through the menu, and the run can be neither repeated nor looped.

#### Scenario: Start when nothing is recording

- **GIVEN** the app is running and not recording
- **WHEN** a recording start is requested
- **THEN** a new meeting starts recording
- **AND** the output names that meeting's id
- **AND** the exit code is zero

#### Scenario: Start with a title

- **WHEN** a recording start with a title is requested
- **THEN** the created meeting has that title

#### Scenario: Start while the previous meeting is processing

- **GIVEN** the previous meeting is still processing
- **WHEN** a recording start is requested
- **THEN** the new meeting starts recording without waiting for the processing

#### Scenario: Start after a failed recording or processing

- **GIVEN** the previous recording or its processing ended in an error
- **WHEN** a recording start is requested
- **THEN** the new meeting starts recording

#### Scenario: Stopping a recording in progress

- **GIVEN** a meeting is being recorded
- **WHEN** a recording stop is requested
- **THEN** the recording stops and the meeting goes to processing
- **AND** the output names the stopped meeting's id
- **AND** the exit code is zero without waiting for the processing to end

### Requirement: Start during a recording and stop without one refuse

A recording start while a recording is already running or starting SHALL refuse with
the refusal exit code and SHALL NOT touch the recording in progress. A stop when
nothing is recording SHALL refuse with the same code and change nothing. The refusal
SHALL go to stderr. A command SHALL report only the meeting it created or stopped
itself and SHALL NOT pass off someone else's recording as its own.

This requirement exists because an acceptance script decides by the exit code whether
its recording started. If a repeated start answered with success and the id of the
meeting already recording, the script would claim someone else's recording and check
the wrong thing; if it restarted the recording in progress, the sound of a real
meeting would be lost.

#### Scenario: Start when a recording is already running

- **GIVEN** a meeting is being recorded
- **WHEN** a recording start is requested
- **THEN** the exit code is the refusal code
- **AND** the reason with the id of the meeting being recorded goes to stderr
- **AND** the recording in progress continues, and no new meeting is created

#### Scenario: Two starts at once

- **GIVEN** nothing is recording
- **WHEN** two recording starts are requested at once
- **THEN** exactly one of them succeeds and names the meeting it created
- **AND** the other refuses with the refusal code

#### Scenario: Stop when nothing is recording

- **GIVEN** the app is running and not recording
- **WHEN** a recording stop is requested
- **THEN** the exit code is the refusal code
- **AND** no meeting changes

### Requirement: An incomplete or failed start is not reported as success

If the recording did not start, the start SHALL fail with a non-zero exit code and the
reason on stderr. If the recording started but system audio is not being captured, the
start's output SHALL say so plainly.

This requirement exists because a microphone-only recording looks fine until the
transcript is opened: the other participants are missing. An acceptance run that
checks system audio capture must learn this from the command's answer, not by
inspecting the result after the meeting.

#### Scenario: The recording did not start

- **WHEN** a recording start is requested and sound capture could not start
- **THEN** the exit code is non-zero
- **AND** the reason goes to stderr
- **AND** nothing is recording

#### Scenario: System audio unavailable

- **WHEN** the recording started but system audio is not captured
- **THEN** the exit code is zero
- **AND** the output says that only the microphone is recorded

### Requirement: Recording control without a running app

A recording start when the app is not running SHALL launch the app and start recording
once it is ready. A stop when the app is not running SHALL NOT launch the app and SHALL
refuse with the refusal code. If the app could not be launched or did not answer, the
command SHALL exit with the "unavailable" code.

This requirement exists because launching the app just to hear "nothing to stop" is a
needless cold start, and in an acceptance script an unexpected window as well.

#### Scenario: Start without a running app

- **GIVEN** the app is not running
- **WHEN** a recording start is requested
- **THEN** the app is launched
- **AND** recording starts, and the exit code is zero

#### Scenario: Stop without a running app

- **GIVEN** the app is not running
- **WHEN** a recording stop is requested
- **THEN** the app is not launched
- **AND** the exit code is the refusal code

#### Scenario: The app does not answer

- **WHEN** a recording start is requested and the app did not come up or did not answer
- **THEN** the exit code is the "unavailable" code

### Requirement: Recording control has machine output

Recording start and stop SHALL support machine output: on success stdout gets one
parsable document with the meeting id (`meeting_id`), and for start also whether system
audio is being recorded (`system_audio`). On a refusal in machine mode stdout SHALL
stay empty. Invalid arguments SHALL give the "invalid arguments" exit code and start
nothing.

This requirement exists because a script needs the meeting id for the next steps
(`vedivox status`, `vedivox transcript`), and pulling it out of a human-readable line
is exactly the heuristic parsing the CLI contract forbids.

#### Scenario: Start in machine mode

- **WHEN** a recording start is requested in machine mode and the recording started
- **THEN** stdout holds one document with the meeting id and the system audio capture
  flag

#### Scenario: Stop in machine mode

- **WHEN** a stop is requested in machine mode and the recording stopped
- **THEN** stdout holds one document with the id of the stopped meeting

#### Scenario: Refusal in machine mode

- **WHEN** a command in machine mode refuses
- **THEN** stdout is empty
- **AND** the reason goes to stderr

#### Scenario: Invalid arguments

- **WHEN** a recording control command gets unknown arguments
- **THEN** the exit code is the invalid arguments code
- **AND** no recording starts or stops

### Requirement: Downloading by link works with writes allowed only in the temporary folder and leaves no files

Commands that download a recording by link before handing it to the app (import and
transcription of a YouTube link, from the command line and through MCP) SHALL put
temporary files in the folder from the `TMPDIR` environment variable, or in the user's
system temporary folder when it is not set. Each download SHALL get its own folder
accessible only to the user, and SHALL remove it after the app answers and on any
error. Folders of earlier downloads older than a day SHALL be removed on the next
download. If the temporary folder cannot be created, the command SHALL fail with a
non-zero exit code, and the message SHALL name the path and the reason.

This requirement exists because an agent in a sandbox may write only to `TMPDIR`: the
system temporary folder is closed there, and import by link failed with a message about
a missing helper file without naming the real cause. A single folder shared by all
downloads piled up files and mixed parallel runs.

#### Scenario: Writing allowed only in the process's temporary folder

- **GIVEN** the process may write only to the folder from `TMPDIR`
- **WHEN** the user transcribes or imports a recording by YouTube link
- **THEN** the recording is downloaded and handed to the app
- **AND** the exit code reflects the outcome in the app

#### Scenario: No files left after the app answers

- **WHEN** the app has answered the transcription or import of a downloaded recording
- **THEN** that download's folder is removed

#### Scenario: The download failed

- **WHEN** the downloader ended with an error
- **THEN** that download's folder is removed
- **AND** stderr holds the reason from the downloader

#### Scenario: The temporary folder is unavailable

- **GIVEN** no folder can be created in the folder from `TMPDIR`
- **WHEN** the user imports a recording by link
- **THEN** the exit code is non-zero
- **AND** stderr names the folder path and the reason

### Requirement: Denied access to the app is not reported as an app that is not running

If connecting to the app's socket is refused for lack of permission, a command that
needs the app (`vedivox status` included) SHALL exit with the "unavailable" code, and the
message SHALL name the socket path, the reason and a hint to allow the socket for the
calling process. Such a command SHALL NOT report that the app is not running and SHALL
NOT try to launch it. If the system refused to launch the app, the command SHALL exit
with the "unavailable" code and a hint to open the app by hand. If the socket file does
not exist or nobody listens on it, the app SHALL be treated as not running, as before.

This requirement exists because in a sandbox a closed socket looked like an app that
was not running: `vedivox status` printed `app: not running` while Vedivox was running,
and an action tried to launch a second copy and failed with an obscure system error.

#### Scenario: The socket is closed to the calling process

- **GIVEN** the app is running, and the process is not allowed to connect to its socket
- **WHEN** the user runs `vedivox status`
- **THEN** the exit code is the "unavailable" code
- **AND** stderr names the socket path and suggests allowing it
- **AND** the output does not say the app is not running

#### Scenario: An action with the socket closed

- **GIVEN** the process is not allowed to connect to the app's socket
- **WHEN** the user runs an action, for example an import
- **THEN** the app is not launched
- **AND** the exit code is the "unavailable" code

#### Scenario: The system did not let the app launch

- **GIVEN** the app is not running, and launching apps is denied to the process
- **WHEN** the user runs an action
- **THEN** the exit code is the "unavailable" code
- **AND** stderr suggests opening Vedivox by hand and retrying

#### Scenario: The app is really not running

- **GIVEN** the socket file does not exist or nobody listens on it
- **WHEN** the user runs `vedivox status`
- **THEN** the output says the app is not running

### Requirement: A meeting is deleted from the command line the same way as in the app

`vedivox meeting delete` SHALL take one or more ids or unambiguous prefixes and SHALL
delete the meetings through the running app by the same path as the Delete item in its
interface: the audio goes to the Trash, the segments and speaker links are removed from
the database. Without explicit confirmation (`--yes`) the command SHALL only list what
would be deleted and refuse, changing nothing. All ids SHALL be resolved before
sending: if any meeting is not found, none is deleted. A meeting that is still being
recorded or processed SHALL NOT be deleted: the command refuses without deleting
anything. Machine output SHALL list the ids of the deleted meetings.

This requirement exists because test and junk meetings are cleaned up by scripts and
agents, and deletion through the interface had to be automated through Accessibility.
Deleting around the app would leave the files and the interface cache out of sync, and
deleting a meeting under a running pipeline would lose its rows mid-recording.

#### Scenario: Deletion with confirmation

- **GIVEN** the app is running, and the meeting is finished
- **WHEN** deletion of the meeting with confirmation is requested
- **THEN** the meeting, its segments and speaker links are deleted, and the audio is in the Trash
- **AND** the exit code is zero

#### Scenario: Nothing is deleted without confirmation

- **WHEN** deletion of a meeting without confirmation is requested
- **THEN** the list of meetings that would be deleted goes to stderr
- **AND** the exit code is the refusal code
- **AND** no meeting changes

#### Scenario: One of the meetings is not found

- **WHEN** deletion of several meetings is requested, and one of them does not exist
- **THEN** the exit code is the "not found" code
- **AND** no meeting is deleted

#### Scenario: The meeting is still recording or processing

- **GIVEN** the meeting is in the recording or processing state
- **WHEN** its deletion with confirmation is requested
- **THEN** the exit code is the refusal code
- **AND** no meeting is deleted

#### Scenario: Machine output

- **WHEN** deletion with confirmation and machine output is done
- **THEN** stdout gets an object with the list of deleted meeting ids

### Requirement: The live text of the recording in progress is readable from the command line and through MCP

The system SHALL let the command line (`vedivox live`) and MCP read the live text of the recording in progress: all of it since the recording started, or only the given last stretch, a number with a unit: seconds, minutes or hours. The operation SHALL only read: it neither starts nor stops recording or recognition. A request SHALL be able to ask for the last minutes to be refined by the regular processing before the answer (`--precise`); without that the answer SHALL come at once. Refinement on request SHALL cover the requested last stretch, but no more than ten minutes, and without a given stretch the last three minutes. Human-readable output SHALL consist of turns in time order, each with the time from the start of the recording and the speaker before the text: `me` for the owner, the name of a recognised participant, the label of an unknown voice, or the common label `others` for the other participants. Machine output SHALL be one document naming the meeting, the state of live recognition, the current recording duration, the duration of dropped audio, and the list of turns with track, start and end time, text and speaker. In machine output the speaker SHALL be described by kind (owner, known or unknown), name or label, and recognition confidence when there is one. The command line and MCP SHALL return the same turns with the same speakers for the same request. An answer from an older app build, where the speaker is given only by the track label, SHALL be read without error.

This requirement exists because the "I am in a meeting, help me answer" scenario starts in someone else's agent session: it needs one command that returns what was said in the last minutes and by whom, and fields that let an empty answer and an uncertain label be read without guessing.

#### Scenario: Text for the last five minutes

- **GIVEN** a meeting is being recorded with live recognition
- **WHEN** the live text for the last five minutes is requested
- **THEN** the output holds the turns of both tracks for that time in time order
- **AND** the exit code is zero

#### Scenario: Name before a turn

- **GIVEN** a recognised participant and an unknown voice spoke in the recording
- **WHEN** the live text is requested in human-readable form
- **THEN** the recognised participant's turn starts with their name
- **AND** the unknown voice's turn starts with its label "Speaker N"

#### Scenario: Machine output

- **WHEN** the live text is requested in machine mode
- **THEN** everything on stdout is one valid document with the meeting id, recognition state, recording duration, dropped audio duration and list of turns
- **AND** each turn describes the speaker by kind and name or label
- **AND** a recognised participant's turn has a confidence

#### Scenario: Request with refinement

- **GIVEN** a recording is in progress, and a participant has just finished speaking
- **WHEN** the live text for the last five minutes is requested with refinement
- **THEN** the answer comes after the app has refined those five minutes
- **AND** what was just said is printed with its speaker
- **AND** the exit code is zero

#### Scenario: Request without refinement does not wait

- **GIVEN** a recording is in progress
- **WHEN** the live text is requested without refinement
- **THEN** the answer comes at once with what is already there

#### Scenario: Nobody said anything

- **GIVEN** a recording is in progress, and there was no speech in the requested time
- **WHEN** the live text is requested in machine mode
- **THEN** a valid document with an empty list of turns is printed
- **AND** the exit code is zero

#### Scenario: One query through two interfaces

- **WHEN** the live text for the same time is requested from the command line and through MCP
- **THEN** both answers hold the same turns with the same speakers

#### Scenario: An older app build

- **GIVEN** an app build that labels turns only by track is running
- **WHEN** the live text is requested with the new command
- **THEN** the turns are printed with the owner and participants labels
- **AND** the exit code is zero

### Requirement: A live text request without a recording in progress refuses

A live text request when nothing is recording SHALL exit with the refusal code and a message that nothing is recording. A request when the app is not running SHALL NOT launch the app and SHALL exit with the refusal code. A time without a unit, negative or not a number SHALL exit with the usage error code, and the request SHALL NOT be sent. An app that does not know this operation SHALL give a refusal with an explanation, not empty text.

This requirement exists because an empty "nobody said anything" answer and a "nothing is recording" answer lead the agent to different actions, and launching the app to answer "nothing is recording" is a needless cold start.

#### Scenario: Nothing is recording

- **GIVEN** the app is running and not recording
- **WHEN** the live text is requested
- **THEN** the exit code is the refusal code
- **AND** the message says nothing is recording

#### Scenario: The app is not running

- **GIVEN** the app is not running
- **WHEN** the live text is requested
- **THEN** the app is not launched
- **AND** the exit code is the refusal code

#### Scenario: Time without a unit

- **WHEN** the live text for the last "5" without a unit is requested
- **THEN** the exit code is the usage error code
- **AND** the message names the accepted form: seconds, minutes or hours

#### Scenario: An old app build

- **GIVEN** an app build without live text is running
- **WHEN** the live text is requested
- **THEN** the exit code is the refusal code
- **AND** the message names the reason

### Requirement: A recording started through the command socket is announced by a notification

A successful recording start through the command socket (`vedivox record start`, MCP,
any process of the user) SHALL show a notification that the recording was started from
the command line. A start by shortcut, from the menu or by auto start SHALL NOT show
this notification.

This requirement exists because any process running as the user can control Vedivox
through the socket, and the notification is the only way to learn about a recording
the user did not start.

#### Scenario: Start from a script

- **WHEN** a script runs `vedivox record start`, and the recording started
- **THEN** a notification about a recording started from the command line appears

#### Scenario: Start by shortcut

- **WHEN** the user starts a recording with the global shortcut
- **THEN** there is no notification about a start from the command line

### Requirement: A one-off transcription stores nothing

`vedivox transcribe <file | link>` SHALL print the diarized transcript of a recording
processed by the app, and SHALL NOT create a meeting, create speakers or change speaker
voiceprints. Known speakers SHALL be named. A missing file SHALL give a "not found"
refusal.

This requirement exists because a voice message or a lecture needs to be read once,
without cluttering the meeting library or shifting voiceprints.

#### Scenario: A voice message

- **WHEN** `vedivox transcribe` runs on an audio file with the speech of a known speaker
- **THEN** a transcript is printed where that speaker's lines carry their name
- **AND** there is no new meeting in the meeting list, and speaker voiceprints did not change

#### Scenario: The file does not exist

- **WHEN** `vedivox transcribe` gets the path of a file that does not exist
- **THEN** the command refuses with the "not found" code

### Requirement: The date filter of a list means local days

The bounds of `vedivox list --from/--to` and the MCP parameters `date_from` / `date_to`
SHALL mean calendar days in the caller's time zone, inclusive. A value not in the
`YYYY-MM-DD` format SHALL be rejected as an invalid argument.

#### Scenario: A meeting late in the evening

- **GIVEN** a meeting started at 23:30 local time on 2026-01-15
- **WHEN** `vedivox list --from 2026-01-15 --to 2026-01-15` runs
- **THEN** the meeting is in the list

#### Scenario: An invalid date

- **WHEN** `vedivox list --from 10.11.2026` runs
- **THEN** the command refuses as for an invalid argument

### Requirement: The speaker filter of a list matches every name of a person

`vedivox list --speaker` and the MCP parameter `speaker` of `list_meetings` SHALL match a part of
the English name, the Russian name or the nickname, ignoring letter case in any script. A meeting
SHALL be listed once however many of its speakers match.

#### Scenario: The Russian name in another case

- **GIVEN** a speaker with the English name "Ivan Example" and the Russian name "Иван Примеров"
- **WHEN** `vedivox list --speaker иван` runs
- **THEN** the meetings of that speaker are in the list

#### Scenario: Two matching speakers in one meeting

- **GIVEN** a meeting with two speakers whose names match the filter
- **WHEN** the list is printed
- **THEN** the meeting is in it once
