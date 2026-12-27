# dictation Specification

## Purpose

System-wide dictation: the user presses a shortcut, speaks, presses it again, and the text lands in whatever field has focus, in any app. This capability describes what the user sees along the way and what happens when the text cannot be inserted.

## Requirements

### Requirement: One shortcut starts and stops dictation

The system SHALL start recording on a global shortcut and finish it on a second press of the same shortcut, whichever app is active.

#### Scenario: Full cycle from another app

- **GIVEN** any app other than Vedivox is active and focus is in a text field
- **WHEN** the user presses the dictation shortcut, speaks and presses it again
- **THEN** the recognized text appears in that text field

#### Scenario: Pressing again while processing

- **GIVEN** recording has stopped and recognition is running
- **WHEN** the user presses the shortcut again
- **THEN** no new recording starts and the current processing is not interrupted

### Requirement: Hold to dictate

The system SHALL offer a second dictation key, Hold to Dictate (Settings → Dictation, none by default): recording starts when the key goes down and the text is inserted when it is released. When Hold to Dictate is set to the same key as Dictation, that key SHALL do both: a press shorter than 0.3 s keeps recording until the next press, a longer hold inserts on release. With no hold key set, dictation SHALL work as with the toggle alone.

#### Scenario: Hold, speak, release

- **GIVEN** a Hold to Dictate key is set
- **WHEN** the user holds it, speaks and releases it
- **THEN** recording ends on release and the recognized text is inserted

#### Scenario: One key, tap and hold

- **GIVEN** Dictation and Hold to Dictate share one key
- **WHEN** the user taps the key quickly
- **THEN** recording keeps going until the next press of the key
- **AND** when the user instead holds the key while speaking, the text is inserted on release

### Requirement: fn works as a dictation key beside the shortcut

The system SHALL let either dictation key also be fn (🌐), through a checkbox next to its shortcut; fn and the recorded shortcut SHALL both work. Another key pressed while fn is held (fn+F1, fn+←) SHALL drop a dictation that this fn press started. When macOS itself acts on fn (Keyboard → "Press 🌐 key to" is not "Do Nothing"), Settings SHALL say so.

#### Scenario: fn beside the shortcut

- **GIVEN** "Also use the fn (🌐) key" is on for Dictation
- **WHEN** the user presses fn, speaks and presses fn again
- **THEN** the text is inserted, and the recorded shortcut still works as well

#### Scenario: fn used as a modifier

- **GIVEN** fn is a Hold to Dictate key and the user holds it, which starts a dictation
- **WHEN** the user presses another key with fn still down
- **THEN** that dictation is dropped and nothing is inserted

### Requirement: Recording is visible while it runs

While recording, the system SHALL show, above the active app, an indicator of the recording state and its duration, without requiring an open Vedivox window.

This requirement does not depend on live text being available. Before it, the only sign of recording was the macOS microphone indicator: the app said nothing about its own work.

#### Scenario: Indicator during recording

- **GIVEN** another app is active
- **WHEN** the user has started a dictation
- **THEN** it is visible on screen that recording is running
- **AND** the recording duration is visible

#### Scenario: Indicator disappears when recording ends

- **WHEN** the user ends recording with a second press of the shortcut
- **THEN** the indicator is hidden

#### Scenario: Silence is distinguishable from a broken recording

- **GIVEN** recording is running
- **WHEN** the user stays silent for a few seconds
- **THEN** the indicator keeps showing that recording is running, and the duration keeps growing

### Requirement: Live text is shown when available

When the live recognizer is ready, the system SHALL show in the indicator the text recognized so far, growing as the user speaks.

#### Scenario: Text grows as the user speaks

- **GIVEN** the live recognizer is ready
- **WHEN** the user speaks
- **THEN** the recognized text is visible in the indicator
- **AND** it grows as the user goes on

#### Scenario: Live recognizer still loading

- **GIVEN** the live recognizer is loading
- **WHEN** the user has started a dictation
- **THEN** the indicator shows that recording is running, and its duration
- **AND** the indicator makes clear that live text is not available yet, and why
- **AND** this is visible without opening the Vedivox window

### Requirement: Live text is a draft; the main recognition is what gets inserted

The system SHALL insert the main recognition of the recorded file, not the text shown while speaking. The shown text SHALL be marked as provisional, so that a difference does not look like a substitution.

An exact match would only be possible by inserting the streaming recognition, and a measurement on the same recording showed it to be clearly weaker: in one phrase streaming garbled several words that the main recognition got right. Paying with insertion quality for a match with the draft is not worth it: the draft exists to show that speech is being recognized, not to be the result.

#### Scenario: Final text is more accurate than the shown one

- **GIVEN** provisional text is visible in the indicator during a dictation
- **WHEN** recording ends and the text is inserted
- **THEN** the main recognition result is inserted
- **AND** it may differ from what was shown

#### Scenario: Provisional status is visible

- **WHEN** live text is shown in the indicator
- **THEN** the indicator makes clear that it is provisional, not final text

#### Scenario: Inserted text matches the history

- **WHEN** a dictation has finished
- **THEN** the text that reached the app and the text of the history entry are the same

### Requirement: The user picks the live recognition chunk size

The system SHALL let the user choose the size of the audio chunk the live recognizer works with, from the supported options, and SHALL say how the options differ.

The choice is a trade-off with no single right answer: the smaller the chunk, the sooner text appears and the worse it is. Measured on a 30-second recording: 560 ms gives text after 0.6 s and it is garbled; 2240 ms gives text after 2.2 s with coherent phrases; 4480 ms gives text after 4.5 s at the best quality, but a short dictation may be over first.

Each option is a separate model download, so switching options SHALL behave like a first install: show the download and not break dictation while it runs.

#### Scenario: Changing the chunk size

- **GIVEN** the user has picked another chunk size
- **WHEN** they start the next dictation
- **THEN** live recognition works with the new size
- **AND** if its model is not loaded yet, that is visible, and the dictation is still recorded and inserted

### Requirement: Unavailable live text does not break dictation

When live text is unavailable, the system SHALL record, recognize and insert text as usual, without live text.

Live text is an add-on. Dictation must not become worse than it was before it, in any scenario.

#### Scenario: Live text not ready yet

- **GIVEN** live text is unavailable
- **WHEN** the user goes through a whole dictation
- **THEN** the text is recognized and inserted into the target app
- **AND** the indicator shows that recording is running, and its duration
- **AND** the missing live text does not look like an error

### Requirement: Dictated text always stays on the clipboard

The system SHALL leave the recognized text on the clipboard whether insertion succeeded or not.

The clipboard used to be restored a fraction of a second after the paste, and the text existed only in the field it landed in. If it went to the wrong window, or the app quietly refused it, there was nowhere to get the text back from. The cost is that the previous clipboard contents are replaced; this is a deliberate choice.

#### Scenario: Successful insertion

- **WHEN** the text has been inserted into the app
- **THEN** the same text stays on the clipboard

#### Scenario: Insertion failed

- **WHEN** the text could not be inserted
- **THEN** the text stays on the clipboard
- **AND** the user is told they can paste it by hand

### Requirement: The target app is chosen at insertion time

The system SHALL insert the text into the app that is active when **recognition finishes**, not when recording starts.

This way the user decides where the text goes after dictating: they can start a dictation in one place, switch to the right one and get the text there. It looks like an unfixed race, but it is deliberate behavior: do not "fix" it into capturing the target on the shortcut press.

#### Scenario: Switching windows during a dictation

- **GIVEN** the user started a dictation in one app
- **WHEN** they switch to another app and finish recording
- **THEN** the text is inserted into the app they switched to

#### Scenario: The indicator shows the current target app

- **GIVEN** a dictation is recording and the indicator shows the app the text will go to
- **WHEN** the user switches to another app without stopping the recording
- **THEN** the indicator shows the app they switched to

The indicator is the only thing the user can judge the target by before insertion. Showing in it the app chosen at the shortcut press would state something false in exactly the scenario for which choosing the target is postponed to the end.

### Requirement: A started dictation can be cancelled

The system SHALL let the user abandon a started dictation with the Escape key: recording stops, nothing is recognized or inserted, and the audio is deleted.

Without this there was no way out of a started dictation: the shortcut only ended it, and ending it meant inserting the text.

While recording, Escape SHALL go to the dictation only: the active app does not receive it. The press with which the user abandons a dictation must not also close their dialog or leave their editor's mode.

Outside recording the system SHALL NOT touch Escape at all.

Capturing Escape needs the Accessibility permission (`kTCCServiceAccessibility`), separate from the permission to paste (`kTCCServicePostEvent`). Without it the system SHALL still cancel the dictation on Escape, but Escape also reaches the active app; the system SHALL say so in the dictation indicator, once per app launch, not on every dictation.

#### Scenario: Cancelling while recording

- **GIVEN** a dictation is recording
- **WHEN** the user presses Escape
- **THEN** recording stops
- **AND** the text is not recognized and not inserted anywhere
- **AND** the indicator disappears

#### Scenario: Escape does not reach the active app

- **GIVEN** a dictation is recording while the user works in another app
- **WHEN** they press Escape
- **THEN** the dictation is cancelled
- **AND** the app does not receive Escape

#### Scenario: Without Accessibility cancelling works and the user knows about the degradation

- **GIVEN** Vedivox has no Accessibility permission, while pasting is allowed
- **WHEN** the user starts the first dictation of the launch
- **THEN** the indicator warns that Escape will also reach the active app
- **AND** Escape still cancels the dictation
- **AND** later dictations of the same launch show no warning

#### Scenario: Outside recording Escape works as usual

- **GIVEN** no dictation is running
- **WHEN** the user presses Escape
- **THEN** the active app receives it

#### Scenario: Cancelling has no effect after recording stops

- **GIVEN** recording has stopped and recognition is running
- **WHEN** the user presses Escape
- **THEN** recognition and insertion go on

### Requirement: Capturing Escape leaves no trace in the system after recording

When a dictation recording ends, by a stop, a cancel or an error, the system SHALL fully release the Escape event tap's registration in the macOS window server, not just disable it. The number of event tap registrations owned by Vedivox SHALL NOT grow with the number of dictations made.

A disabled but unreleased tap stays in the system table until the process exits, and every input event in the whole system passes through that table. Vedivox runs for weeks without a restart, and hundreds of such entries make the keyboard and trackpad stall in all apps, not only in Vedivox.

#### Scenario: A series of dictations does not pile up taps

- **GIVEN** Vedivox is running and has N entries in the system event tap table
- **WHEN** the user makes several dictations in a row, ending them with the shortcut or with Escape
- **THEN** after the last recording ends Vedivox still has N entries in that table

#### Scenario: Outside recording dictation has no tap

- **GIVEN** no dictation is running
- **WHEN** the event taps owned by Vedivox are listed
- **THEN** there is no Escape tap among them, neither enabled nor disabled

### Requirement: A too-short recording is ignored

The system SHALL NOT send a recording shorter than the minimum duration to recognition, and SHALL NOT report it as an error.

#### Scenario: Accidental double press

- **WHEN** the user presses the shortcut twice in quick succession
- **THEN** nothing is inserted and no error notification is shown

### Requirement: A failed insertion is reported to the user

When the text could not be inserted into the target app, the system SHALL keep it on the clipboard and tell the user, with the reason, in a way that does not need an open Vedivox window.

By then the indicator is already hidden, so the message cannot rely on it.

#### Scenario: No permission to control input

- **GIVEN** the app has not been granted permission to post input events
- **WHEN** a dictation finishes and the text is recognized
- **THEN** the text is put on the clipboard
- **AND** the user gets a message with the reason and a hint that the text can be pasted by hand
- **AND** the message is visible without opening the Vedivox window

#### Scenario: No active app

- **GIVEN** there is no active app to insert the text into
- **WHEN** a dictation finishes and the text is recognized
- **THEN** the text is put on the clipboard and the user gets a message with this reason

#### Scenario: Focus in a password field

- **GIVEN** focus is in a password field, and the system blocks synthetic input
- **WHEN** a dictation finishes and the text is recognized
- **THEN** no insertion is attempted
- **AND** the text is put on the clipboard and the user gets a message with this reason

Without this check the failure is invisible altogether: the system silently drops synthetic events, and posting an event returns nothing, so a failure looks exactly like a success.

#### Scenario: A Vedivox window is active

- **GIVEN** during a dictation the user opened a Vedivox window, and it is active at insertion time
- **WHEN** the dictation finishes and the text is recognized
- **THEN** the text is not inserted into the Vedivox window
- **AND** it is put on the clipboard and the user gets a message with this reason

#### Scenario: Nothing recognized

- **WHEN** a recording of sufficient length produced no text
- **THEN** the user gets a message saying so
- **AND** the clipboard is not changed

#### Scenario: Nothing recognized because the microphone was almost silent

- **WHEN** a recording of sufficient length produced no text and not one second of it reached the speech level
- **THEN** the message names the input device and says it was almost silent
- **AND** the log line has the device name, the peak and the RMS of the clip in dBFS

### Requirement: Permission is requested before recording starts

When insertion needs a system permission that has not been requested yet, the system SHALL request it **before** recording starts and not start recording this time.

Otherwise recording runs under an open system dialog: the user speaks into the microphone while the screen is busy asking about a permission.

#### Scenario: First dictation without permission

- **GIVEN** permission to post input events has not been granted and has not been requested yet
- **WHEN** the user presses the dictation shortcut
- **THEN** the system permission prompt is shown
- **AND** recording does not start
- **AND** the recording indicator does not appear

#### Scenario: Next dictation after a refusal

- **GIVEN** the permission has already been requested and not granted
- **WHEN** the user presses the dictation shortcut
- **THEN** recording starts as usual
- **AND** the system prompt is not shown again

### Requirement: Settings show the dictation state truthfully

The system SHALL show in Settings the actual dictation state and the shortcut in effect, and SHALL NOT show controls that do nothing.

#### Scenario: Dictation section in Settings

- **WHEN** the user opens the Dictation section of Settings
- **THEN** it shows the shortcut in effect
- **AND** there are no disabled controls promising the feature as future when it already works

### Requirement: Background playback is paused for the dictation

In the "Pause playback" mode, the system SHALL pause, as dictation recording starts, the app macOS shows as the current Now Playing source if it is playing at that moment, and SHALL resume its playback as soon as recording ends, without waiting for recognition and insertion. The system SHALL resume only a source it paused itself, and SHALL NOT touch the source if it changed by the end of recording. The system SHALL NOT start playback if nothing was playing when recording started. The start of recording SHALL NOT wait for the player state to be known.

#### Scenario: Music plays during a dictation

- **WHEN** a track is playing in Spotify and the user starts a dictation
- **THEN** the track pauses
- **AND** as soon as the user stops recording, the track plays again, before the text is inserted

#### Scenario: Nothing was playing

- **WHEN** the player is paused or nothing is open, and the user makes a dictation
- **THEN** nothing starts playing when it ends

#### Scenario: The source changed

- **WHEN** Vedivox paused Spotify, and during the dictation the user started a video in the browser
- **THEN** when recording ends Vedivox touches neither the video nor Spotify

#### Scenario: The source is already playing

- **WHEN** Vedivox paused a track, and during the dictation the user started it again themselves
- **THEN** when recording ends the track keeps playing without a stop

#### Scenario: Any end of recording brings playback back

- **WHEN** a recording during which Vedivox paused a track ends with a cancel by Escape, a too-short recording or a failed start
- **THEN** the track plays again just as after a normal stop

#### Scenario: A very short dictation

- **WHEN** the user stops the dictation before Vedivox has managed to pause the track
- **THEN** in the end the track is playing, not left paused

#### Scenario: Two dictations in a row

- **WHEN** the user starts a new dictation right after the end of a previous one during which the track was paused
- **THEN** the track stays paused for the second dictation and plays again after it

#### Scenario: Player state unavailable

- **WHEN** Vedivox cannot learn what is playing
- **THEN** dictation works as usual, playback is not touched, and the reason is logged

#### Scenario: Vedivox's own player

- **WHEN** a meeting recording is playing in Vedivox and the user starts a dictation
- **THEN** the Vedivox player pauses and plays again when recording ends

#### Scenario: A call or a meeting recording is in progress

- **WHEN** the playback source is a meeting app (Zoom, Slack, Microsoft Teams, Yandex Telemost), or Vedivox is recording a meeting at that moment
- **THEN** dictation pauses nothing and logs it
- **AND** a messenger (Telegram, WhatsApp) is paused like any other player

### Requirement: The alternative mode mutes system sound

In the "Mute sound" mode the system SHALL mute the default output device as recording starts and SHALL unmute the same device when recording ends. If the device was already muted before recording started, or does not support muting, the system SHALL NOT change its state. A mute left behind by Vedivox exiting mid-recording SHALL be undone when Vedivox quits and at the next launch.

#### Scenario: Sound is muted for the recording

- **WHEN** "Mute sound" is selected and the user starts a dictation
- **THEN** system sound goes away for the recording and comes back after it ends

#### Scenario: Sound was turned off by the user

- **WHEN** system sound was muted before the dictation started
- **THEN** it stays muted after the dictation

#### Scenario: A device without mute

- **WHEN** output goes to a device whose sound cannot be muted
- **THEN** dictation behaves as in the "Do nothing" mode, and the reason is logged

#### Scenario: Output device changes during recording

- **WHEN** during recording the user switched output to other headphones
- **THEN** at the end the mute is lifted from the original device, and the new device is not muted

#### Scenario: Vedivox crashed during recording

- **WHEN** Vedivox exited while system sound was muted by a dictation, and the user launches Vedivox again
- **THEN** if the original device is still muted, Vedivox unmutes it and logs that

#### Scenario: A meeting recording during a dictation

- **WHEN** Vedivox is recording a meeting and the user dictates in the "Mute sound" mode
- **THEN** the meeting's system audio track has no gap for the dictation

### Requirement: Background sound behavior is chosen in the dictation settings

The system SHALL offer in the Dictation section of Settings (While dictating) a choice of what happens to background sound during recording: "Pause playback", "Mute sound", "Do nothing". By default, and for a missing or unrecognized stored value, "Pause playback" SHALL apply. The choice SHALL apply from the next dictation without restarting the app.

#### Scenario: Default value

- **WHEN** the user has never changed the setting
- **THEN** "Pause playback" is selected in Settings and dictation pauses music

#### Scenario: Turning it off

- **WHEN** the user picked "Do nothing"
- **THEN** the next dictation touches neither playback nor volume
