# window-focus Specification

## Purpose

The keyboard focus model of the main window: which area owns it when the window opens, how to hand it to the meeting search, and how to take it back. It exists because focus stuck in the search field makes all keyboard control of the app unreachable.

## Requirements

### Requirement: When the window opens, keyboard focus is not in the search field

The system SHALL NOT give keyboard focus to the meeting search field when the main window opens.

#### Scenario: First key press after the window opens

- **GIVEN** the app has just launched, the main window is open, search has not been used
- **WHEN** the user presses Space with a meeting with audio open
- **THEN** playback toggles
- **AND** no typed character appears in the search field

### Requirement: Meeting search gets focus on demand

The system SHALL give keyboard focus to the meeting search field on the Find shortcut (⌘F by default) and on a click in that field.

#### Scenario: Focus by shortcut

- **GIVEN** keyboard focus is not in the search field
- **WHEN** the user presses ⌘F
- **THEN** keyboard focus moves to the meeting search field
- **AND** text typed next filters the meeting list

#### Scenario: Focus by click

- **GIVEN** keyboard focus is not in the search field
- **WHEN** the user clicks in the meeting search field
- **THEN** keyboard focus moves to that field

### Requirement: Focus can be taken back from search

The system SHALL clear the meeting search field on Esc when it holds text, and SHALL release keyboard focus from the field on Esc when it is empty.

#### Scenario: Leaving search

- **GIVEN** keyboard focus is in the meeting search field, and the field is empty
- **WHEN** the user presses Esc
- **THEN** keyboard focus no longer belongs to the search field
- **AND** player shortcuts work again

#### Scenario: Esc clears the query first

- **GIVEN** keyboard focus is in the meeting search field, and the field holds text
- **WHEN** the user presses Esc
- **THEN** the field is cleared and keeps focus
- **AND** a second Esc releases focus from the field

### Requirement: Working with the window content takes focus from search

The system SHALL move keyboard focus from the search field to the main area of the window when the user starts working with its content.

#### Scenario: Click on the transcript

- **GIVEN** keyboard focus is in the meeting search field
- **WHEN** the user clicks the transcript area
- **THEN** keyboard focus no longer belongs to the search field

#### Scenario: Choosing a meeting in the list

- **GIVEN** keyboard focus is in the meeting search field, and the field is empty
- **WHEN** the user chooses a meeting in the list
- **THEN** keyboard focus no longer belongs to the search field
