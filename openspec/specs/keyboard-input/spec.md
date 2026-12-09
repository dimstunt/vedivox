# keyboard-input Specification

## Purpose

The rules by which a key press goes either to an app shortcut or to the text being edited. It exists because taking a key press away from a text field once deleted a meeting together with its three-hour recording.

## Requirements

### Requirement: An editable field takes priority over an app shortcut

When keyboard focus belongs to an editable text field and the press can be handled by that field, the system SHALL give the press to the field and not run the app action assigned to the same shortcut.

#### Scenario: Deleting to the start of the line in the title field

- **GIVEN** the user is editing a meeting title, with the caret after the text
- **WHEN** the user presses ⌘⌫
- **THEN** the text from the start of the line to the caret is deleted
- **AND** the meeting is not deleted and no delete confirmation is asked for

#### Scenario: An arrow moves the caret, not the playback

- **GIVEN** keyboard focus is in any editable field of the app
- **WHEN** the user presses ← or →
- **THEN** the caret moves by one character
- **AND** the playback position does not change

#### Scenario: Deleting selected text in the title field

- **GIVEN** the user selected the meeting title with a double click
- **WHEN** the user presses ⌘⌫
- **THEN** the selected text is deleted
- **AND** the meeting is not deleted and no delete confirmation is asked for

#### Scenario: A printable character goes into the field

- **GIVEN** keyboard focus is in the meeting search field
- **WHEN** the user presses Space, ⌥[ or ⌥]
- **THEN** the character is typed into the field
- **AND** playback is not toggled and the speed does not change

#### Scenario: A printable character goes into the meeting title field

- **GIVEN** the user is editing the meeting title in the transcript header (the field sits inside the player area)
- **WHEN** the user presses Space, ⌥[ or ⌥]
- **THEN** the character is typed into the title field
- **AND** playback is not toggled and the speed does not change

### Requirement: A press the field cannot handle runs the app action

When keyboard focus belongs to an editable field, but the press cannot change its contents, the system SHALL run the app action assigned to that shortcut.

#### Scenario: Deleting a meeting with an empty search field

- **GIVEN** keyboard focus is in the meeting search field, and the field is empty
- **AND** a meeting is selected
- **WHEN** the user presses ⌘⌫
- **THEN** a confirmation to delete the selected meeting is asked for

#### Scenario: Caret at the start of the line

- **GIVEN** the user is editing a meeting title, the caret is at the start of the line, no text is selected
- **WHEN** the user presses ⌘⌫
- **THEN** a confirmation to delete the selected meeting is asked for

### Requirement: Player shortcuts work when text is not being edited

When keyboard focus does not belong to an editable field and a meeting with audio is open, the system SHALL run the assigned player shortcuts.

#### Scenario: Pause with Space

- **GIVEN** a meeting with audio is open, keyboard focus is not in a text field
- **WHEN** the user presses Space
- **THEN** playback toggles between pause and play

#### Scenario: Seeking with arrows

- **GIVEN** a meeting with audio is open, keyboard focus is not in a text field
- **WHEN** the user presses ← or →
- **THEN** the playback position moves by the configured seek step

#### Scenario: Changing the speed

- **GIVEN** a meeting with audio is open, keyboard focus is not in a text field
- **WHEN** the user presses the Slower or Faster shortcut (⌥[ and ⌥] by default)
- **THEN** the playback speed changes

### Requirement: The shortcut list in Settings matches the behavior

The system SHALL show in Settings only the shortcuts that actually work, and with the action they actually perform.

#### Scenario: Checking the list against the behavior

- **GIVEN** the user opened the Settings section with the list of shortcuts
- **WHEN** they use each listed shortcut in the conditions described by the requirements above
- **THEN** each of them performs the action stated in the list
