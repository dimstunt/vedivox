# command-dispatch Specification

## Purpose

External commands to the app (reprocess, import, opening a meeting) reach the instance
that works with the data, are not lost on the way, and report what happened rather
than that they were sent.

## Requirements

### Requirement: A command reaches the running instance

A command sent to the app from outside SHALL be executed by the instance that holds
the data directory. It SHALL NOT launch another installed copy of the app.

This requirement exists because on 2026-08-14 a reprocess request launched a build from
the build folder instead of the running app: the system picks the URL scheme handler
from all installed copies, the developer's machine had eleven of them, and the choice
changed after every rebuild. That the right copy is already running is not enough for
the system.

#### Scenario: The app is already running

- **GIVEN** the app is running and holds the data directory
- **WHEN** an external command arrives
- **THEN** the running instance executes it
- **AND** no other copy of the app is launched

#### Scenario: Several installed copies on the machine

- **GIVEN** the machine has several builds of the app
- **WHEN** an external command arrives
- **THEN** the choice of executor does not depend on which build was built last

#### Scenario: The app is not running

- **GIVEN** the app is not running
- **WHEN** an external command arrives
- **THEN** the build that last held the data directory is launched
- **AND** the command is executed once it is ready

### Requirement: A command is not lost while the app is not ready

A command that arrives before the app has finished starting SHALL be executed, not
dropped silently.

This requirement addresses the instance that executes the command. An instance that
does not hold the data directory neither executes nor forwards commands.

This requirement exists because a cold start by an external command is the normal case:
the command is often what launched the app. In the incident the command arrived before
the meeting list had loaded and was dropped without a trace.

#### Scenario: A command arrives during a cold start

- **GIVEN** the app is being launched by an external command
- **WHEN** the command arrives before the meetings have loaded
- **THEN** it is executed

### Requirement: A command that was not executed says so

If a command cannot be executed, the system SHALL log the reason for the refusal and
SHALL report it to the sender. A command handler SHALL NOT exit silently.

This requirement exists because a silent exit cannot be told from finished work: in the
incident, the missing log line cost hours of diagnosing that the command had never
started.

#### Scenario: The meeting in the command does not exist

- **WHEN** a command refers to a meeting that does not exist
- **THEN** the reason for the refusal is logged
- **AND** the sender gets a refusal, not silence

#### Scenario: Data the command needs is missing

- **WHEN** the command cannot run because the audio is missing
- **THEN** the sender gets that specific reason

### Requirement: The sender reports the outcome, not the delivery

A tool that starts an action in the app SHALL report the outcome of that action.
Successful delivery of a command SHALL NOT be reported as its execution.

This requirement exists because the MCP server used to treat the exit code of the
system URL opener as success. That code only meant the system had accepted the link,
and it was zero in the incident where nothing happened.

#### Scenario: A command delivered but not executed

- **GIVEN** a command has been delivered to the app
- **WHEN** it did not start or ended in an error
- **THEN** the sender reports that, not success

#### Scenario: A command executed

- **WHEN** the app has finished the requested action
- **THEN** the sender reports the outcome of this very request
- **AND** the outcome is not confused with that of another attempt on the same meeting
