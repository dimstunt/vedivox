# meeting-search Specification

## Purpose
How the sidebar search finds meetings by the words of a query.

## Requirements

### Requirement: A meeting is found when every word of the query occurs somewhere in it

Meeting search SHALL find a meeting when every word of the query occurs somewhere
in it: in any transcript line, in the title or in the description, not necessarily
in one place. The number of matching lines SHALL NOT limit the meetings returned: a
frequent word in a long meeting does not push other meetings out. A word that occurs
only in hidden speech SHALL NOT find a meeting.

This requirement exists because a person remembers two or three words from different
parts of a meeting, and a search within a single line did not find them.

#### Scenario: Words in different places

- **GIVEN** one line of a meeting contains "budget", and its description contains "hiring"
- **WHEN** the user searches for "budget hiring"
- **THEN** the meeting is found

#### Scenario: A frequent word

- **GIVEN** a long meeting has hundreds of lines with the word "basically", and one short meeting has it too
- **WHEN** the user searches for "basically"
- **THEN** both meetings are found

#### Scenario: A word only in hidden speech

- **GIVEN** a word was said only in an interval excluded from the transcript
- **WHEN** the user searches for that word
- **THEN** the meeting is not found
