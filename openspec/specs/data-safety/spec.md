# data-safety Specification

## Purpose

Keeping user data safe while the app is being developed: which processes may touch which database, and what the system never does to the data, even in a debug build.

## Requirements

### Requirement: Tests do not touch the live database

A process started by the test runner SHALL use a separate database file. It SHALL NOT open the live database for reading or writing, whatever the build configuration.

This requirement exists because the host of app-hosted tests is the app itself: without separate paths, tests work on the user's real meetings. That is how 158 meetings and 115 thousand segments were destroyed on 2026-08-08.

#### Scenario: Tests run with the app as host

- **GIVEN** the test target runs with the app as its host
- **WHEN** the tests access the database
- **THEN** a separate test database file is used
- **AND** the live database is not changed

#### Scenario: Normal app launch

- **WHEN** the user launches the app
- **THEN** the live database is used

### Requirement: The database is never recreated automatically

The system SHALL NOT delete and recreate the database when its schema does not match the migrations, in a debug build or any other.

Migrations here only add structures and are reviewed. Automatic recreation looks like a development convenience right up to the day the "debug build" turns out to be a test host pointed at the user's data.

#### Scenario: A new migration is added

- **GIVEN** a new migration is added to the code
- **WHEN** the app opens an existing database
- **THEN** the migration is applied to the existing data
- **AND** the existing data is kept

#### Scenario: The schema does not match

- **GIVEN** the database schema has diverged from the set of migrations
- **WHEN** the app opens the database
- **THEN** no data is deleted
- **AND** the problem stays visible instead of being "fixed" silently

### Requirement: One app instance works with a data directory

At most one app instance SHALL work with a data directory at a time. An instance that finds the directory already taken SHALL NOT open the database, apply migrations, recover unfinished meetings or register global hotkeys.

This requirement exists because there used to be no protection against a second instance at all, and the consequences were observed: on 2026-08-14 a second copy, started by accident, picked up an orphaned meeting at launch and began processing it alongside the running app. Whether a directory is taken is decided by the data directory, not by the app identifier: two builds with different identifiers and one directory are exactly as dangerous.

#### Scenario: The app starts while the directory is taken

- **GIVEN** another instance is already working with the data directory
- **WHEN** one more instance starts
- **THEN** it does not open the database and starts no background work
- **AND** no second window appears
- **AND** focus is not taken from whatever the user is doing

#### Scenario: The running instance crashed

- **GIVEN** the instance working with the directory crashed
- **WHEN** a new one starts
- **THEN** it gets the directory
- **AND** no manual cleanup after the previous run is needed

#### Scenario: Different data directories

- **GIVEN** two instances are set up with different data directories
- **WHEN** they run at the same time
- **THEN** both work

### Requirement: The database is backed up before migrations

Before applying migrations the system SHALL make a backup of the database. Migrations SHALL NOT start if the backup could not be made.

This requirement exists because a migration is the one operation that changes the structure of the user's data as a whole and irreversibly, and the incident of 2026-08-08 showed what a mistake on that path costs: 158 meetings and 115 thousand segments. A backup turns such a mistake from lost data into lost time.

#### Scenario: A new migration appears

- **GIVEN** the database is behind the set of migrations
- **WHEN** the app opens it
- **THEN** a backup is made first
- **AND** only then are the migrations applied

#### Scenario: The backup cannot be made

- **WHEN** the backup cannot be made
- **THEN** no migrations are applied
- **AND** the reason is visible to the user

#### Scenario: No migrations

- **WHEN** the database schema matches the expected one
- **THEN** no backup is made

### Requirement: The app does not open a database with a newer schema

If the database schema is newer than the one the app knows, the app SHALL refuse to work with that database and SHALL tell the user. It SHALL NOT try to bring such a database in line with its own idea of the schema.

This requirement exists because the most destructive case needs no concurrency at all: a debug build with a new migration, opened alone, changes the live database, and the regular app then faces a structure it knows nothing about. A single instance does not help here: the copies run one after another, not at the same time.

#### Scenario: The database was migrated by a newer build

- **GIVEN** the database carries a schema newer than the app knows
- **WHEN** the app opens it
- **THEN** it refuses to work with this database
- **AND** the data stays untouched

#### Scenario: A database of the same or an older version

- **WHEN** the database schema matches the known one or is behind it
- **THEN** the app works as usual

### Requirement: The data directory comes from the launch configuration

The directory where the system keeps the database, audio and log SHALL be determined by the launch configuration: the `-VedivoxDataDirectory <path>` argument or the `VEDIVOX_DATA_DIR` environment variable, the argument winning when both are set. Without either the production directory SHALL be used.

This requirement exists because debugging needs a way to work on a copy of real data without putting the original at risk. The path used to be a constant in code, so every build inevitably looked at the live data, and a different app identifier did not change that.

#### Scenario: The directory is given explicitly

- **GIVEN** a data directory is given at launch
- **WHEN** the app opens the database, audio and log
- **THEN** the given directory is used

#### Scenario: The directory is not given

- **WHEN** no configuration is set
- **THEN** the production directory is used

### Requirement: Only the app writes to the database

A data change started outside the app SHALL be carried out by the app. An external process SHALL NOT write to the database directly.

This requirement exists because external writes had already leaked: the MCP server made changes to speakers, segments, meetings and series itself, from a connection the code called read-only, and the app interface had to be brought up to date by a separate database-changed broadcast, because the write went around its state. Nineteen such processes were once seen running at the same time on the user's machine, and every further external tool doubles both the contention for the database and this leak.

#### Scenario: An external tool changes data

- **WHEN** an external tool asks for a data change
- **THEN** the app carries out the change
- **AND** its interface shows the change without a separate database-changed notification

#### Scenario: A change is asked for while the app is unavailable

- **WHEN** the app cannot carry out the change
- **THEN** the external tool gets a refusal with the reason
- **AND** the data does not change

### Requirement: A read does not fail because of a write in progress

A read by an external process SHALL succeed while the database is being written. A busy database SHALL NOT cause an immediate read error, and a failed read SHALL NOT look like missing data.

This requirement exists because monitoring is built on reads: a loop polls the processing state until a meeting is done. An error that cannot be told apart from an empty result would end such a loop with a false success exactly when it was needed.

#### Scenario: A read during a write

- **GIVEN** the app is writing to the database
- **WHEN** an external process reads data
- **THEN** the read succeeds

#### Scenario: The data could not be read

- **WHEN** a read fails
- **THEN** the reason is reported as a refusal
- **AND** the refusal is not passed off as an empty result

### Requirement: Database backups are rotated, hand-made ones are left alone

Of the automatic database backups the three newest SHALL be kept; the order comes from the timestamp in the name, not from the file modification date. Rotation SHALL run at every app launch, not only before a migration. The journal sidecar files (`-wal`, `-shm`) of a deleted backup SHALL be deleted with it. Backups whose name does not match the automatic format (`Vedivox-<yyyyMMdd-HHmmss>.sqlite` or `Vedivox-<yyyyMMdd-HHmmss>-before-<migration>.sqlite`; copies made under the app's old name with the `Vox-` prefix rotate in the same set) SHALL NOT ever be deleted by the system. The name format SHALL be described for developers, so a hand-made copy can take part in rotation if its author wants it to.

This requirement exists because the "newest three" rule used to apply only on migration. Of six copies on disk it covered two, and four hand-made copies of 220–310 MB each piled up without limit.

#### Scenario: Launch without migrations

- **GIVEN** the backups directory holds five automatic backups
- **WHEN** the app launches and there are no migrations
- **THEN** the three newest automatic backups remain
- **AND** the sidecar files of the deleted backups are deleted too

#### Scenario: Launch with a migration

- **GIVEN** the backups directory holds three automatic backups
- **WHEN** the app makes a backup before a migration
- **THEN** the oldest automatic backup is deleted
- **AND** the new backup remains

#### Scenario: A hand-made copy with an arbitrary name

- **GIVEN** the directory holds a copy made by hand under an arbitrary name
- **WHEN** rotation runs
- **THEN** that copy stays in place

#### Scenario: A hand-made copy named in the automatic format

- **GIVEN** a developer made a copy following the described name format
- **WHEN** rotation runs
- **THEN** the copy takes part in rotation like the automatic ones
