# meeting-detection Specification

## Purpose
Which calls Vedivox notices on its own, to offer a recording or start one by
itself; how the user limits detection to particular apps; and what happens
when a meeting has ended while the recording goes on.

## Requirements

### Requirement: An app switched off in Settings is not detected

A call in an app or service (Zoom, Google Meet, Slack Huddles, Microsoft
Teams, Yandex Telemost, Telegram, WhatsApp, FaceTime and Phone) whose toggle in
Settings → Meetings → Meeting detection is off SHALL NOT trigger a recording
offer. A call in an app whose toggle is on SHALL be detected as it would be
without this setting. Google Meet obeys its toggle like the native apps, even
though it is recognised through the browser rather than a separate app. The
toggles of Zoom, Google Meet, Slack Huddles and Microsoft Teams are on by
default; Yandex Telemost, Telegram, WhatsApp and FaceTime and Phone are off
until the user switches them on.

#### Scenario: Meet is off

- **GIVEN** meeting detection is on and the Google Meet toggle is off
- **WHEN** the user talks in a Google Meet call in a browser
- **THEN** Vedivox does not offer a recording

#### Scenario: Meet is on

- **GIVEN** meeting detection is on and the Google Meet toggle is on
- **WHEN** the user talks in a Google Meet call in a browser
- **THEN** Vedivox offers a recording, as before this requirement existed

#### Scenario: Teams is off

- **GIVEN** meeting detection is on and the Microsoft Teams toggle is off
- **WHEN** the user talks in a call in the Teams app
- **THEN** Vedivox does not offer a recording

### Requirement: App toggles apply without a relaunch

A change to an app toggle in Meeting detection SHALL affect detection within
one poll cycle, without relaunching Vedivox and without switching the main
detection toggle off and on again.

#### Scenario: Meet switched off while detection runs

- **GIVEN** Vedivox is running, meeting detection is working, and Google Meet is on
- **WHEN** the user switches Google Meet off in Settings and then starts a Meet call
- **THEN** Vedivox does not offer a recording

### Requirement: A call in the Microsoft Teams app is detected

A call in the Microsoft Teams app for macOS SHALL trigger a recording offer the
same way as a call in Zoom or Slack: when Teams is running and holds the
microphone. If the microphone is opened not by the main Teams process but by
one of its nested processes, the call SHALL be recognised the same way. A
Teams call in a browser SHALL NOT count as this app: there is no tab
recognition for it.

#### Scenario: A Teams call

- **GIVEN** meeting detection is on and the Microsoft Teams toggle is on
- **WHEN** the user joins a call in the Teams app
- **THEN** Vedivox offers a recording titled from the calendar, or else from the call window, or else "Microsoft Teams"

#### Scenario: Teams open with no call

- **GIVEN** the Teams app is running, there is no call, and Teams does not use the microphone
- **WHEN** a detection poll cycle passes
- **THEN** Vedivox does not offer a recording

### Requirement: A call without a calendar event is named after its window

A detected meeting SHALL be titled after its matching calendar event. Only when
no event matches, the title SHALL be the meeting's name taken from the title of
the Zoom or Microsoft Teams window the call runs in, from the topic in the top
bar of the Zoom window, or from the title of the Google Meet or Telemost tab, without the service's own words around it. The app's name SHALL
stay when the title holds no meeting name (empty, the app's or service's name, a
section of the app, a generic word such as "Meeting", a room code or an address,
a Zoom personal meeting room),
when it is not clear which window or tab the call is in, and when the permission
to read it is missing; Vedivox SHALL NOT ask for a permission for this.
Calls in other apps SHALL keep the app's name: a messenger's window is
named after the other person.

The title SHALL be read when the call is detected and, if that gave no name,
once more about 30 seconds later. In Zoom, which shows the topic only while its
top bar is visible, it SHALL instead be looked for on every poll during the first
5 minutes, and only once the call's audio is joined. A later look SHALL rename only a recording
of this call that still carries the app's name: never a title from the calendar
or one the user edited. A name from a window SHALL match series rules like any
other title. Titles SHALL NOT leave the Mac.

This requirement exists because a work calendar often cannot be added to macOS,
and every recording was then called "Zoom".

#### Scenario: No calendar event

- **GIVEN** no calendar event matches, and the Teams call window is titled "Garden Planning | Microsoft Teams"
- **WHEN** the call is detected and recorded
- **THEN** the recording is titled "Garden Planning"

#### Scenario: A calendar event matches

- **GIVEN** a calendar event "Seed Order" matches, and the call window has another name
- **WHEN** the call is detected and recorded
- **THEN** the recording is titled "Seed Order"

#### Scenario: Only a room code

- **GIVEN** no calendar event matches, and the tab is titled "Meet - abc-defg-hij"
- **WHEN** the call is detected and recorded
- **THEN** the recording is titled "Google Meet"

#### Scenario: The name shows up after the join screen

- **GIVEN** a recording started from a detected Teams call is titled "Microsoft Teams"
- **WHEN** 30 seconds later the call window carries the meeting's name
- **THEN** the recording gets that name, unless the user has changed the title meanwhile

#### Scenario: Zoom shows its top bar

- **GIVEN** a recording started from a detected Zoom call is titled "Zoom"
- **WHEN** the user moves the mouse over the call two minutes later and the top bar shows the topic "Garden Planning"
- **THEN** the recording is titled "Garden Planning"

#### Scenario: A personal meeting room

- **GIVEN** no calendar event matches, and the top bar of the Zoom call names a personal meeting room
- **WHEN** the call is detected and recorded
- **THEN** the recording is titled "Zoom"

### Requirement: Calls in Telegram, WhatsApp, FaceTime and Phone are detected

A call in Telegram (the App Store app or Telegram Desktop), WhatsApp, FaceTime
or Phone SHALL trigger a recording offer when its toggle is on. For these apps
a call SHALL be the microphone in use and sound playing at once: the
microphone alone (a voice message being recorded) or playback alone (a video)
SHALL NOT count as a call. FaceTime and Phone share one toggle and one name,
because their call audio runs in the same system process.

This requirement exists because a call is only one of the things these apps
do, and a voice message must not start a recording.

#### Scenario: A Telegram call

- **GIVEN** meeting detection is on and the Telegram toggle is on
- **WHEN** the user talks in a Telegram call
- **THEN** Vedivox offers a recording

#### Scenario: A voice message

- **GIVEN** meeting detection is on and the WhatsApp toggle is on
- **WHEN** the user records a voice message in WhatsApp, with nothing playing
- **THEN** Vedivox does not offer a recording

### Requirement: A call is noticed when it takes the microphone

When macOS reports that a microphone was taken, the detector SHALL look for a
call at once, without waiting for the next poll. The regular poll SHALL stay,
for what gives no such signal (a call in a browser tab, a microphone another
app already holds, a call that starts while Vedivox dictates or records). The
poll SHALL run every 5 seconds, and every second during a call in a native
app and for a minute after its end.

#### Scenario: A Zoom call starts

- **GIVEN** meeting detection is on and the Zoom toggle is on
- **WHEN** a Zoom call takes the microphone
- **THEN** Vedivox notices the meeting within about a second, not on the next 5-second poll

### Requirement: Meeting detection is opt-in

On a new install meeting detection SHALL be off until the user switches it on
in onboarding or in Settings → Meetings: until then the system SHALL NOT query
browsers or ask for permissions for detection. The detection toggle SHALL show
its actual state. The app toggles, the meeting start and end options and the
calendar list SHALL be shown only while detection is on.

This requirement exists because detection queries browsers through Apple
Events and sends notifications: on a fresh install these are permission
prompts the user did not ask for.

#### Scenario: A new install

- **GIVEN** the user has not switched detection on in onboarding or in Settings
- **WHEN** they open Settings → Meetings
- **THEN** the detection toggle is off
- **AND** there are no app, meeting option or calendar rows

#### Scenario: Detection switched on

- **WHEN** the user switches detection on in Settings → Meetings
- **THEN** the app toggles, the meeting start and end options and the calendars appear

### Requirement: A detected meeting can start the recording itself

Settings → Meetings SHALL have a choice of action when a meeting starts
("When a meeting starts"): a notification (the default) or starting the
recording. In auto-start mode a detected meeting, when no recording is
running, SHALL start the recording through the same path as the recording
shortcut (with the same title, calendar event and series) and SHALL say so in
a notification. If the user stopped a recording by hand less than 10 minutes
ago, auto start SHALL NOT fire; the usual meeting-detected notification comes
instead. A failed auto start SHALL be reported in a notification with the
reason.

This requirement exists because people forget to record at the start of a
call, and a call that dropped and came back right after a manual stop must not
start recording again.

#### Scenario: Auto start

- **GIVEN** auto start is on and no recording is running
- **WHEN** the system detects a meeting
- **THEN** a recording starts with the title and series of the detected meeting
- **AND** a notification says the recording started

#### Scenario: The call came back after a manual stop

- **GIVEN** auto start is on and the user has just stopped a recording by hand
- **WHEN** the call is detected again a minute later
- **THEN** no recording starts
- **AND** a meeting-detected notification arrives

### Requirement: The end of a meeting: a reminder or an automatic stop

Settings → Meetings SHALL have a choice of action when a meeting ends ("When a
meeting ends"): a reminder ("Remind me to stop", the default) or stopping the
recording ("Stop recording").

In reminder mode the meeting SHALL count as ended when the call app has not
used the microphone for longer than "Meeting counts as ended after" (15 s by
default). If the recording is still running, the first reminder to stop it
SHALL come at once and then SHALL repeat every "Reminder interval" (1 minute
by default) until the meeting comes back or the recording stops.

In auto-stop mode the recording SHALL stop "Stop recording after" (10 s by
default, 5 s to 2 minutes) after the call stops using the microphone, with a
warning and a countdown before the stop. A call that comes back within 2
minutes of an automatic stop SHALL record again, even with auto start off,
unless the user has stopped a recording by hand since.

While the microphone has heard speech within "Wait after speech" (10 s by
default; Off turns it off), a repeat reminder SHALL NOT come and the recording
SHALL NOT stop automatically. The user's own dictation SHALL NOT count as such
speech. The call coming back SHALL clear the reminders and cancel a pending
stop.

This requirement exists because a recording left on after a call records
unrelated conversations, while a room change or a reconnect must not lose the
meeting.

#### Scenario: A short drop

- **GIVEN** auto stop is on with "Stop recording after" at 10 s, and a recording is running
- **WHEN** the call disappears for 5 seconds and comes back
- **THEN** the recording is not stopped and the warning is cleared

#### Scenario: A room change

- **GIVEN** auto stop is on with "Stop recording after" at 10 s, and a recording is running
- **WHEN** the call disappears for 30 seconds and comes back
- **THEN** the recording stops about 10 seconds after the call disappeared
- **AND** a new recording starts when the call comes back, even with auto start off

#### Scenario: The conversation goes on without the call

- **GIVEN** the call has ended, auto stop is on, and the owner keeps talking into the microphone
- **WHEN** "Stop recording after" passes
- **THEN** the recording does not stop while the microphone hears speech within "Wait after speech"

#### Scenario: Reminders without auto stop

- **GIVEN** auto stop is off, the call has ended, the recording is running, and the microphone is silent
- **WHEN** the end-of-meeting threshold passes, and then two more reminder intervals
- **THEN** three reminders have come and the recording goes on
