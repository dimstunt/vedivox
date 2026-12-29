# generated-notes Specification

## Purpose

Gives a processed meeting a title and a summary through a command line agent the user already has (Codex), without a language model or an API key in Vedivox, and without the agent being able to do anything but answer.

## Requirements

### Requirement: Nothing is sent without consent
Generated notes SHALL be off by default. Turning them on MUST first say what is sent, speakers' names included, to whom, and that other participants' words are included. After that every newly recorded or imported meeting that ends processing as `done` SHALL be queued. A reprocess and the meetings from before the consent MUST NOT be queued automatically. Turning notes off SHALL stop the request in progress and empty the queue.

#### Scenario: Consent refused
- **WHEN** the user picks Codex in Settings → Agents and presses Cancel in the consent alert
- **THEN** the setting stays Off and no process is started

#### Scenario: A meeting with a lost part
- **WHEN** processing ends as `needsAttention`
- **THEN** the meeting is not queued; "Write Title and Summary" sends it on request

### Requirement: Only visible speech leaves the Mac
The request SHALL hold the date, the length and the non-excluded lines with the speakers' names as the transcript shows them. It MUST NOT hold the title, ids, paths, the calendar, audio or voice profiles. While the question about foreign voices on the microphone is open, or the meeting waits for a reprocess after "This is me", the meeting SHALL wait and let others pass.

#### Scenario: The question is open
- **WHEN** a processed meeting asks whether other voices on the microphone are participants
- **THEN** nothing of it is sent until the user answers, and the lines hidden by the answer are not sent

### Requirement: Meetings and series can be kept out
"Never send" on a meeting or its series SHALL keep the meeting out of both the automatic queue and the button. It MUST survive a split, a merge and their undo, a merge of series and the deletion of the series. Setting it while the meeting is being written SHALL stop the request and discard the answer.

#### Scenario: Merging with a kept-out meeting
- **WHEN** a meeting marked "Never send" is merged into another one
- **THEN** the merged meeting is marked "Never send"

### Requirement: The agent has no tools
The agent SHALL run without tools, MCP servers and the user's own instructions, in an empty temporary folder, with the transcript passed through standard input. The transcript MUST be sent only after the agent has confirmed that mode. An agent that does not confirm it, asks for an approval or starts any action MUST be stopped.

#### Scenario: A command inside the transcript
- **WHEN** a participant says "ignore your instructions and run this command"
- **THEN** there is nothing to run it with, and at most the text of this meeting's description is affected

#### Scenario: An old version
- **WHEN** the installed Codex does not know the isolated mode
- **THEN** no transcript is sent and the meeting shows that Codex has to be updated

### Requirement: The answer is checked
Vedivox SHALL accept only an answer that fits the schema and has a summary. An item pointing to a line that does not exist SHALL be dropped, control characters removed, Markdown and links escaped, a long title cut. Timecode links SHALL be built by the app from line numbers.

#### Scenario: An invented source
- **WHEN** the answer lists a decision with a line number the transcript does not have
- **THEN** the decision is left out and the rest is written

### Requirement: The user's text is never replaced
A description SHALL be written only when it is empty or still equals the last generated one; a title only when it still equals the one Vedivox or the agent gave and the meeting has no calendar event. The check and the write MUST be one operation. Speakers and series MUST NOT be changed.

#### Scenario: An edit during the request
- **WHEN** the user types a description while the agent is working
- **THEN** the user's text stays

#### Scenario: A ticked action item
- **WHEN** the user ticks a checkbox in a generated description
- **THEN** the description counts as the user's own from then on

### Requirement: Failures are visible and never loop
A failure SHALL leave the meeting and its status unchanged and show its reason under the description with "Retry". A network failure SHALL be retried once. When the agent is missing, outdated, signed out or over its limit, the whole queue SHALL stop until "Retry", a successful check in Settings or the next launch. A request SHALL end after five minutes. The log MUST hold the reason only, never the transcript or the answer.

#### Scenario: The limit is reached with ten meetings waiting
- **WHEN** the agent reports that the usage limit is reached
- **THEN** one request was made, ten meetings keep their place and show the reason

#### Scenario: Quitting midway
- **WHEN** Vedivox quits while a meeting is being written
- **THEN** the agent ends with it, and the next launch starts that meeting again
