# call-translation Specification

## Purpose
What the other side of a call says, shown translated one to two seconds behind the voice, for a short
call in a language the owner does not speak. Defines how it is turned on, what is shown, when a
translation is final, what it must not harm, and what it says when it cannot work.

## Requirements

### Requirement: Translation is turned on by hand during a recording

The system SHALL offer to turn the translation of the call on and off at any moment of a running
recording, from the menu bar and with an optional global shortcut. It MUST NOT turn on by itself.
Turned on in the middle of a recording, it SHALL start with the speech of the last half-minute, as far
as that was not translated yet. It SHALL turn off when the recording stops. The languages SHALL be
chosen in Settings → Recording, from Spanish to Russian by default. Instead of the language of the other side
the owner MAY choose to have it detected, among the languages offered: then every phrase SHALL be translated
from its own language, and a phrase too short to tell SHALL be taken as the language of the phrases before it.

This requirement exists because calls in a foreign language are rare, and the owner finds out that
they need help when the call is already going.

#### Scenario: Turned on in the middle of a call

- **GIVEN** a recording with system audio has run for ten minutes, and call translation is allowed in Settings
- **WHEN** the owner chooses Translate the Call in the menu bar
- **THEN** a panel appears with the translation of what the other side said in the last half-minute
- **AND** new speech is translated as it goes

#### Scenario: Turned off and on again

- **WHEN** the owner turns the translation off and on again at once
- **THEN** the new panel shows nothing of what the old one heard, except speech that was not translated yet

#### Scenario: The other side changes the language

- **GIVEN** the language of the other side is detected, and they spoke Spanish
- **WHEN** they say a whole sentence in English
- **THEN** it is translated from English
- **AND** a phrase in a language whose pack is missing says in its place which one to download

#### Scenario: Call translation is switched off in Settings

- **GIVEN** the call is being translated
- **WHEN** the owner switches call translation off in Settings
- **THEN** the panel disappears, and a load of the speech model still waiting for its turn does not start

#### Scenario: The recording stops

- **GIVEN** the call is being translated
- **WHEN** the recording stops
- **THEN** the panel disappears

#### Scenario: Nothing is recording

- **WHEN** the shortcut is pressed with no recording running
- **THEN** a notification says there is no recording to translate

### Requirement: The phrase being spoken is a draft until a pause

The translation of the phrase being spoken SHALL be updated with every new piece of recognised text and
SHALL look different from final text. The whole phrase MAY change until the pause; no part of it SHALL be
shown as final because it came out the same twice. After a pause the phrase SHALL be translated whole and
stay. A phrase longer than 25 words without a pause SHALL be finished in parts, at the end of a sentence
or, failing that, at a comma.

This requirement exists because the word order of a translation changes as the phrase goes on: in a
measurement, in 24 phrases of 30 a beginning that had come out the same twice was different in the end.

#### Scenario: A phrase grows

- **WHEN** the other side speaks and has not paused yet
- **THEN** the panel shows the translation of what was said so far as a draft
- **AND** the draft is replaced as a whole when more words are recognised

#### Scenario: A pause

- **WHEN** the other side falls silent
- **THEN** the phrase is shown as final and the next words start a new one

#### Scenario: Words right after a pause

- **WHEN** the other side starts the next phrase soon after a pause
- **THEN** its first words are not lost because of the pause

### Requirement: The panel stays in view and does not take the focus

The translation SHALL be shown in a panel above the windows of all apps, full-screen ones included, with
the translation large and the original small above it. The panel MUST NOT take the keyboard focus, and it
SHALL be movable and appear next time where it was left.

This requirement exists because during a call the owner looks at the call or at their papers, not at Vedivox.

#### Scenario: A document is open during the call

- **GIVEN** the call is being translated and the owner types in another app
- **WHEN** a new phrase appears in the panel
- **THEN** typing goes on in that app, and the panel is visible above it

### Requirement: Call translation does not harm the recording or the live text

Call translation SHALL read the system audio from a bounded queue of its own, filled from the start of the
recording. When it falls behind, it SHALL lose its own oldest audio. It MUST NOT change the recorded files,
the live text, its speaker labels or the final transcript. When it is turned off, the system SHALL write to
the app log how much audio it recognised and skipped and how long recognition and translation took, without
the text.

This requirement exists because the recording is the main product, and the translation runs next to it on
the same Neural Engine.

#### Scenario: The translation falls behind

- **GIVEN** the translator does not answer
- **WHEN** the call goes on
- **THEN** the recording and `vedivox live` go on as without translation

#### Scenario: Live text during translation

- **WHEN** the live text is requested while the call is being translated
- **THEN** the answer has the same lines and fields as without translation

### Requirement: The translation stays on this Mac and in memory

Recognition and translation SHALL run on this Mac. The recognised text and the translation SHALL be kept in
memory only while the translation is on; of a request macOS never answers, its one phrase stays until it
returns, and no other request is made meanwhile. They MUST NOT be written to the database or the log, and `vedivox
live` MUST NOT return them.

#### Scenario: After the call

- **WHEN** the translation is turned off
- **THEN** its text is found neither in the database, nor in the log, nor in the output of the command line

### Requirement: A reason is shown when the call cannot be translated

When translation cannot work, the panel SHALL say why instead of staying empty: macOS is older than 26, call
translation is off in Settings, live transcript is off for this recording, the recording has no system
audio, the language pack is not installed, macOS does not translate this pair, the speech model is loading
or could not be loaded, the model stopped working, the translator does not answer, the
model is still busy with the previous translation. A phrase the translator
failed on SHALL be shown in the original. The rest of the app SHALL work on every macOS version it supports.

This requirement exists because an empty panel during a call reads as "they are silent".

#### Scenario: The language pack is missing

- **GIVEN** the language pack for the chosen pair is not installed
- **WHEN** the owner turns the translation on
- **THEN** the panel says which languages to download and where

#### Scenario: The speech model fails during the call

- **WHEN** the model fails on the same audio twice in a row, the second time from a fresh state
- **THEN** the translation stops and the panel says so
- **AND** the recording and the live text go on

#### Scenario: No system audio

- **GIVEN** the recording runs from the microphone only
- **WHEN** the owner turns the translation on
- **THEN** the panel says the other side cannot be heard

### Requirement: The speech model is loaded ahead of the call

With call translation allowed in Settings, the system SHALL load its speech model in the background at launch
and when the setting is turned on, after the model of dictation at launch. With it off, nothing SHALL be
downloaded or loaded for it. A model that crashes the app while it loads SHALL be recovered on its own count,
whatever other models load well.

#### Scenario: The first call after launch

- **GIVEN** call translation is allowed, and the app finished loading its models
- **WHEN** the owner turns the translation on
- **THEN** listening starts without waiting for the model
