# screen-state-memory Specification

## Purpose
What a main window screen remembers between leaving it and coming back within one app session (the meeting player position, the selected speaker, the settings section), so going back continues the work from the same place instead of from scratch.

## Requirements

### Requirement: A meeting comes back at the player position where it was left

When the user leaves a meeting, for another meeting or another screen, the position of its player SHALL be remembered. On returning to that meeting by any path, back/forward or a click in the sidebar, the player SHALL stand at the remembered position, paused; playback SHALL NOT start by itself, even if the meeting was playing when the user left. A position that reached the end of the recording SHALL be restored as the start of the recording. A meeting not yet opened in this session SHALL open at the start, as before.

A quick switch, where the meeting was left before its sound had time to load, SHALL NOT overwrite the position remembered for that meeting earlier.

#### Scenario: Back to a meeting after another meeting

- **GIVEN** the user was listening to meeting A and paused at 12:30
- **WHEN** they open meeting B, then press back
- **THEN** meeting A is open, its player stands at 12:30, paused

#### Scenario: Return through the sidebar after leaving during playback

- **GIVEN** meeting A is playing at 5:10
- **WHEN** the user opens Speakers, then clicks meeting A in the sidebar
- **THEN** the player of meeting A stands at about 5:10 and is not playing

#### Scenario: A quick pass through a meeting

- **GIVEN** meeting A has a remembered position of 8:00
- **WHEN** the user opens A and, before its sound loads, moves on to meeting B, then returns to A
- **THEN** the player of meeting A stands at 8:00

#### Scenario: First opening of a meeting

- **WHEN** the user opens a meeting for the first time in the session
- **THEN** the player stands at 0:00, paused

### Requirement: A link to a moment wins over the remembered position

Opening a meeting through a link to a moment (`vedivox://meeting/{id}?t=`) SHALL behave as if there were no remembered position: the remembered position of that meeting SHALL NOT be applied over the moment from the link.

#### Scenario: A link to a meeting with a remembered position

- **GIVEN** meeting A has a remembered position of 12:30, and the Speakers screen is open
- **WHEN** the user opens a link to meeting A with `t=220`
- **THEN** meeting A is open, and its player does not stand at 12:30: the link is handled as without memory

### Requirement: Speakers comes back to the selected speaker

On returning to the Speakers screen, by back/forward or from the sidebar, the speaker selected when leaving SHALL be selected, with their details and meetings shown. If that speaker is no longer in the list (merged, deleted), the first speaker of the list SHALL be selected, as on the first opening.

#### Scenario: Back to the speaker

- **GIVEN** the third speaker of the list is selected on the Speakers screen
- **WHEN** the user opens a meeting, then presses back
- **THEN** the same speaker is selected on the Speakers screen, and their meetings are shown

#### Scenario: The speaker is gone

- **GIVEN** speaker X was selected on the Speakers screen, then X was merged into another speaker
- **WHEN** the user returns to Speakers
- **THEN** the first speaker of the list is selected

### Requirement: Settings comes back to the last section

On returning to Settings, the section open when leaving SHALL open. Every way into settings, from the sidebar, by back/forward or with ⌘, SHALL open that same section.

#### Scenario: Back to settings

- **GIVEN** the Recording section is open in Settings
- **WHEN** the user opens a meeting, then presses back
- **THEN** the Recording section is open in Settings

### Requirement: Screen memory lives only for the session and adds no history steps

The remembered screen state SHALL live until the app quits; after a relaunch the screens SHALL open in their initial state (a meeting at 0:00, Speakers on the first speaker, Settings on General). Selecting a speaker or a settings section and seeking the player SHALL NOT add steps to the back/forward history.

#### Scenario: Switching speakers does not lengthen the history

- **GIVEN** the user came to Speakers from meeting A
- **WHEN** they select three different speakers one after another and press back once
- **THEN** meeting A is open

#### Scenario: A relaunch resets the memory

- **GIVEN** meeting A has a remembered position of 12:30
- **WHEN** the user relaunches Vedivox and opens meeting A
- **THEN** the player stands at 0:00
