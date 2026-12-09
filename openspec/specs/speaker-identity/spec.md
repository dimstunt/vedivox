# speaker-identity Specification

## Purpose

Defines what a speaker record is: an identity created for one voice in one meeting; how it gets
its label, what its canonical voiceprint is built from and in which embedding space, and why
automatic labels are not shared across meetings.

## Requirements

### Requirement: A new identity for every unrecognised voice
A voice that attribution matched to no known person and that passed the mass threshold SHALL
become a new speaker record. The system MUST NOT bind such a voice to an existing record because
its automatic label (`speaker_N`) is the same. A name typed by a person SHALL still be looked up
among existing records by name.

#### Scenario: Two strangers in two meetings
- **WHEN** meeting A and meeting B each have one unrecognised voice, both labelled `speaker_1`
- **THEN** these are two different speaker records, each with exactly one meeting

#### Scenario: Reprocessing a meeting
- **WHEN** a meeting with an unrecognised voice is reprocessed
- **THEN** the voice gets a new record, and the meeting's previous record, left with no lines and no links, is deleted

#### Scenario: A person types an existing name
- **WHEN** the user names a voice with a name that already has a record
- **THEN** the lines move to the existing record, and no new one is created

### Requirement: Labels are unique within a meeting
Automatic labels `speaker_N` SHALL be unique within a meeting whatever the track: a voice created
on the mic track gets the number after the highest one already taken in that meeting.

The label under which speech is bound to a speaker record SHALL point to exactly one record within
the meeting — for whole clusters, sub-groups of a split cluster, moved lines and the mic track. If
the display name is already bound in the meeting to another record, the second record MUST get a
distinct label without a person's help: an automatic label gets the next free `speaker_M`, a name
given by a person gets `Name (2)`, `Name (3)`, …; the speech of two records MUST NOT merge into one
record because their names match.

#### Scenario: A stranger on the system and on the mic track
- **WHEN** the system track produced `speaker_1` and `speaker_2`, and an unrecognised voice is found on the mic track
- **THEN** it is labelled `speaker_3`, and all three are different records

#### Scenario: Two confirmed records with the automatic label `speaker_1`
- **WHEN** two clusters of a meeting are recognised as two different confirmed records, both labelled `speaker_1`
- **THEN** the first is labelled `speaker_1`, the second `speaker_2`, and a new stranger in the same meeting `speaker_3`

#### Scenario: Two records with one name in one meeting
- **WHEN** two clusters of a meeting are recognised as two different confirmed records, both named "Nora"
- **THEN** the first is labelled "Nora", the second "Nora (2)", and each cluster's speech is bound to its own record

#### Scenario: A line moved to a namesake
- **WHEN** "Nora" is already bound to record A in the meeting, and rescue moves a line to another record B with the same name
- **THEN** the line is labelled "Nora (2)" and bound to record B, and the segments of record A do not change

#### Scenario: The same record twice
- **WHEN** two clusters of a meeting are recognised as one and the same record "Nora"
- **THEN** both are labelled "Nora", and there is one record

### Requirement: An automatic record belongs to one meeting
An unconfirmed record with an automatic label SHALL be linked to exactly one meeting. Accumulated
records that break this MUST be split on update: each meeting gets its own record with the same
label, lines and links move over, labels in transcripts do not change, and the canonicals of the
split records are cleared. A database backup MUST be taken before the split.

#### Scenario: Update with shared automatic records
- **WHEN** the database has a record `speaker_1` linked to 70 meetings
- **THEN** after the update there are 70 records `speaker_1`, each with one meeting; no line is lost or relabelled; none of these records has a canonical

#### Scenario: An automatic record with one meeting
- **WHEN** an unconfirmed automatic record is linked to one meeting
- **THEN** the update leaves it alone: same id, colour and lines

#### Scenario: Speaker list without a meeting
- **WHEN** the list of speakers is requested without a meeting filter (the Speakers screen, MCP `list_speakers`)
- **THEN** unconfirmed automatic records are not in it; in a list filtered by meeting they are

### Requirement: The canonical is built from meeting voices
A speaker's canonical voiceprint SHALL be built from "meeting voices": the lines of one meeting fold
into one vector — the mean of the speaker's line vectors, weighted by the speech seconds of each
line. The number of lines, distinct vectors or moved pieces MUST NOT give a meeting or a piece
weight beyond its seconds. A meeting's weight SHALL grow with the speaker's speech in it only up to
a cap — talking past the cap adds no votes. A meeting with negligible speech of the speaker SHALL
stay out of the canonical; a meeting whose voice sharply stands out from the rest MUST be dropped
whole. Only a limited number of the most recent meetings by date enter the canonical — older ones
are pushed out by newer ones.

#### Scenario: A talkative old meeting and fresh short ones
- **WHEN** a speaker has an old meeting with hundreds of times more lines than five fresh short ones
- **THEN** the old one weighs no more than the cap, and the canonical reflects all six meetings, not the one old meeting

#### Scenario: A stray line in someone else's meeting
- **WHEN** a few seconds of someone else's speech are attributed to the speaker in a meeting by mistake
- **THEN** that meeting does not enter the canonical: it either has too little mass or is dropped as an outlier

#### Scenario: Old meetings are pushed out
- **WHEN** a speaker has more meetings than the limit
- **THEN** the canonical is built from the most recent ones by meeting date

#### Scenario: A moved piece does not outweigh the cluster
- **WHEN** in a meeting the speaker has five minutes of speech from their cluster and five seconds moved to them by rescue
- **THEN** the meeting voice practically equals the voice of the five minutes, and the piece weighs by its five seconds

### Requirement: The canonical space survives a meeting split
The mark of which diarizer processed a meeting SHALL be kept by every operation that creates a new
meeting out of an existing one: split and undo of a split. The new meeting's lines MUST take part
in canonical recalculation in the same space as before the operation.

#### Scenario: Splitting a processed meeting
- **WHEN** a processed meeting is split in two, and then the split is undone
- **THEN** at every step both halves carry the same diarizer mark as the original meeting

### Requirement: Detaching meetings from a speaker record
The system SHALL be able to detach meetings from a speaker record: the speaker's lines in each given
meeting move to a new anonymous record of that meeting with an automatic label unique within the
meeting; the meeting's link to the previous record goes with them. The labels of detached lines in
the transcript SHALL become the new record's automatic label — the previous speaker's name does not
stay on them. The text and timing of the lines MUST NOT change.

#### Scenario: Detaching wrongly attributed meetings
- **WHEN** 25 meetings attributed to a confirmed record by mistake are detached from it
- **THEN** each of the 25 meetings gets its own new anonymous record with all the detached lines; the previous record no longer has these meetings; no line is lost or changes its text

#### Scenario: The automatic label does not clash
- **WHEN** a meeting already has records `speaker_1`…`speaker_4`, and a speaker is detached from it
- **THEN** the new record gets the label `speaker_5`

### Requirement: The canonical follows the set of voices
An operation that changes a record's set of voices — merging records, detaching meetings — SHALL
recalculate the canonical of every affected record in the same operation. A space left with no
voices SHALL be cleared: the old canonical in it is deleted, not frozen.

#### Scenario: A merge enriches the target
- **WHEN** anonymous records are merged into a confirmed speaker
- **THEN** the target's canonical is recalculated with the merged meeting voices

#### Scenario: An orphaned space is cleared
- **WHEN** all meetings of one space are detached from a speaker, while meetings of the other space remain
- **THEN** the canonical of the orphaned space is empty, and the other space's canonical is recalculated from the remaining voices

### Requirement: Recording the owner's voice
The system SHALL let the owner record their voice from Settings (My Voice): a recording of at least
20 seconds is processed like an ordinary meeting, all its lines belong to the record "me", and the
recording takes part in the owner's canonical as an ordinary meeting voice — under the general
canonical rules, the identity invariant included. A new recording SHALL replace the previous one:
the database keeps one enrollment recording, and only it takes part in the canonical (together with
real meetings). The recording MUST NOT replace the voices of real meetings in the canonical.

#### Scenario: First launch on an empty database
- **WHEN** an install has no meetings, and the owner records 30 seconds of speech in Settings
- **THEN** "me" gets a canonical built from the recording, and the owner's voice on the mic track of the next meeting is recognised as "me"

#### Scenario: Recording again
- **WHEN** the owner records their voice a second time
- **THEN** the previous enrollment recording is deleted with its lines, and only the new one takes part in the canonical

#### Scenario: Someone else's voice in the recording
- **WHEN** the owner's recording contains a voice that makes the new canonical match another confirmed speaker's canonical above the threshold
- **THEN** the canonical of "me" is not updated, the previous canonical is kept, and the reason is in the log

#### Scenario: Recording too short
- **WHEN** the owner stops the recording before the minimum length
- **THEN** the recording is not saved, and Settings explain the minimum length

### Requirement: Rescue does not carry off the speech of an unrecognised cluster
Rescuing lines after recognition SHALL NOT move a piece of speech from a cluster to a named speaker
if that piece is closer to its own cluster's voice than to the receiving speaker's canonical, with a
margin to spare. The rule applies also when the cluster stayed unrecognised and has no canonical of
its own in the pool. From an unrecognised cluster with less than 10 s of speech, and from a window
that ends within the last 5 s of the track, rescue SHALL NOT move speech at all. The system SHALL log
how many seconds of speech per processing were moved out of unrecognised clusters and how many
windows were skipped by each rule.

This requirement exists because the owner of an unrecognised cluster has no canonical that rescue
could compare a piece with, and without this rule the speech of an unnamed participant is pulled
apart into similar canonicals, which are then built further from it.

#### Scenario: A uniform unrecognised cluster
- **WHEN** a cluster is not recognised because of a thin margin between two similar canonicals, and all its pieces are closer to the cluster's own voice than to either canonical
- **THEN** no piece goes to a named speaker; the cluster stays an anonymous record of the meeting

#### Scenario: A cluster glued two people together
- **WHEN** an unrecognised cluster contains a long stretch that is clearly closer to a named speaker's canonical than to the cluster's voice as a whole
- **THEN** that stretch goes to the speaker, the rest of the speech stays in the cluster

#### Scenario: Accounting for what was carried off
- **WHEN** processing of a meeting is finished
- **THEN** the log has the number of seconds rescue moved out of unrecognised clusters, zero included

#### Scenario: The tail of a recording from a stranger
- **WHEN** a voice message from someone outside the pool ends in a fade-out, and the last window resembles someone's canonical more than the cluster's voice
- **THEN** the window is not moved, and the whole recording stays with one anonymous voice

#### Scenario: An unrecognised micro-cluster
- **WHEN** a cluster shorter than 10 s is not recognised, and one of its windows resembles a known speaker's canonical
- **THEN** the window is not moved; the cluster joins a recognised cluster of the meeting or goes to UNKNOWN under the micro-cluster rules

### Requirement: A new record gets a canonical despite a collision
If a recalculation is caused by a person's action on the attribution (rename with confirmation,
reassigning lines, merge, detaching meetings) and the record has no canonical in the recalculated
space, the system SHALL save the new canonical even when the identity invariant would reject it, and
SHALL log a warning with the other speaker's name and the rejection numbers. Automatic
recalculations — processing a meeting, reprocess, recording the owner's voice, changing marks —
SHALL reject such a canonical even when the canonical is empty.

This requirement exists because otherwise a new person created next to a polluted canonical never
gets a canonical of their own and never enters recognition. The automatic paths are excluded because
nobody vouched for their voices: an owner's recording with someone else's speech must still be
rejected.

#### Scenario: A new speaker next to a polluted one
- **WHEN** lines are assigned to a speaker with no v2 canonical, and their new canonical has similarity 0.78 to another confirmed speaker's canonical
- **THEN** the canonical is saved, and the log has a collision warning

#### Scenario: Automatic recalculation with an empty canonical
- **WHEN** the recording of an owner who has no canonical yet contains another confirmed speaker's voice
- **THEN** the recalculation is rejected, and the owner's canonical stays empty

#### Scenario: An existing canonical is protected
- **WHEN** a speaker already has a v2 canonical, and the new canonical fails the identity invariant
- **THEN** the recalculation is rejected, and the previous canonical stays

### Requirement: The outcome of a canonical recalculation is visible to the sender
Commands that recalculate a canonical — rename with confirmation, merging records, detaching
meetings — SHALL report to the sender the outcome of the recalculation for every affected record:
canonical saved, rejected or skipped (no voices). A rejection SHALL name the speaker the voices
cannot be told apart from, and either the similarity of the canonicals or the share of speech and
the meetings whose voices are closer to that speaker than to their own. A rejected recalculation
SHALL NOT make the command itself fail: its main action is done. The recalculation in a reprocess
SHALL also cover records that have only a v2 canonical.

#### Scenario: Recalculation rejected on rename
- **WHEN** a speaker is renamed with confirmation, and their recalculation is rejected by a canonical collision
- **THEN** the command succeeds, and its response states the rejection, the other speaker and the similarity

#### Scenario: A rejection names the meetings
- **WHEN** a recalculation is rejected because the voices of two of the speaker's meetings are closer to another speaker
- **THEN** the command's response names the other speaker, the share of speech and the ids of both meetings

#### Scenario: A merge with a saved canonical
- **WHEN** anonymous records are merged into a speaker, and their canonical is recalculated
- **THEN** the command's response says that the canonical is saved

#### Scenario: A record with only v2 in a reprocess
- **WHEN** a meeting is reprocessed, and it has a speaker with a canonical only in v2
- **THEN** their canonical is recalculated along with the others

### Requirement: A name only with a margin to spare
On the system track and in imports a cluster SHALL get the name of a known speaker only if its voice
has similarity of at least 0.70 to the canonical, the best candidate leads the second by at least
0.10, and the cluster has at least 10 s of speech. Otherwise the cluster SHALL stay an anonymous
voice of the meeting (`speaker_N`, or, below the mass threshold, under the micro-cluster rules),
except for the same-voice rule below. If the best candidate scored 0.50 or more, the system SHALL log
a hint "looks like X" with the similarity. The rule MUST NOT add confirmation steps for a person.
On the mic track the same rules apply to every candidate except the owner's canonical (isMe): for it
the old thresholds stay — similarity from 0.55, margin from 0.05, no mass rule.

On the system track and in imports, a cluster that the pool rejected but whose centroid reaches 0.80
to the cluster of a person already recognised on the same track of the meeting, leading every other
recognised person there by at least 0.10, SHALL get that person's name instead of becoming a new
`speaker_N`: the diarizer split one voice in two. The rule SHALL NOT apply on the mic track.

#### Scenario: A stranger who sounds like someone known
- **WHEN** a stranger's cluster scores 0.56 to Vera's canonical with a margin of 0.28
- **THEN** the cluster is labelled `speaker_N`, and the log has the hint "looks like Vera" with 0.56

#### Scenario: A known speaker
- **WHEN** a cluster scores 0.90 to Boris's canonical with a margin of 0.6 and a mass of 54 s
- **THEN** the cluster is labelled "Boris"

#### Scenario: A short line
- **WHEN** a 3 s cluster scores 0.80 to Boris's canonical
- **THEN** it gets no name on its own: it joins Boris's cluster of this meeting if the centroids' similarity is 0.70 or more, otherwise it goes to UNKNOWN

#### Scenario: Close candidates
- **WHEN** the best candidate scored 0.75 and the second 0.68
- **THEN** the cluster stays anonymous

#### Scenario: The other half of a split voice
- **WHEN** on the system track one cluster is recognised as Boris, and a second cluster falls short of the thresholds against Boris's canonical but its centroid has similarity 0.83 to the first cluster, and no other recognised person comes within 0.10
- **THEN** the second cluster is labelled "Boris" too

#### Scenario: The owner on the built-in mic
- **WHEN** a mic-track cluster scores 0.69 to the owner's canonical with a margin of 0.3
- **THEN** the cluster is labelled with the owner's name

#### Scenario: Someone else's canonical on the mic
- **WHEN** a mic-track cluster scores 0.65 to another person's canonical with a margin of 0.2
- **THEN** the cluster stays anonymous, and the log has the hint "looks like X"

### Requirement: Identity invariant by separability of voices
Recalculating a confirmed speaker's canonical in the v2 space SHALL check not the similarity of their
canonical to someone else's, but whether their meeting voices can be told apart from other confirmed
speakers. Every meeting voice that entered the new canonical SHALL be compared with the same
speaker's canonical built without that voice, and with the nearest of the other confirmed speakers'
canonicals. The voices of recent meetings that the outlier filter kept out of the canonical SHALL be
compared the same way: they are still speech attributed to this speaker. The recalculation SHALL be
rejected if the voices closer to someone else's canonical than to their own are too many by count or
by mass of speech, or if the typical gap between the own voices and the other canonical is too small.
Independently of that, the recalculation SHALL be rejected if the new canonical nearly coincides with
another confirmed speaker's canonical: similarity above 0.90.

In this check the other speaker's canonical MUST be built from their current meeting voices the same
way as the own one, not taken from the stored value. Only for a speaker with no voices in the space
is the stored canonical used. Which speakers to check SHALL be decided by their stored canonicals: at
most the five closest to the new canonical or to the meeting voices are checked; a stored canonical
only picks neighbours and rejects nobody on its own.

If a speaker has fewer than three meeting voices, the old rule SHALL apply: rejection when the new
canonical's similarity to another confirmed speaker's current canonical is above the space's
threshold (0.75 for v2). In the v1 space the old rule against stored canonicals with threshold 0.6
SHALL apply. The drift monitor SHALL work in the recognition space; in v2 it SHALL report only pairs
whose canonicals nearly coincide (similarity above 0.90).

This requirement exists because different people with similar voices sit at the same canonical
similarity as poisoned pairs, and the comparison with a stored canonical of someone else let two
stale canonicals block each other forever.

#### Scenario: An honest lookalike
- **WHEN** the canonicals of two confirmed speakers have similarity 0.79 in v2, and every meeting voice of the first is clearly closer to their own canonical than to the second
- **THEN** the first one's recalculation is saved

#### Scenario: Poisoned meetings
- **WHEN** the voices of two of a speaker's meetings, carrying a noticeable share of their speech, are closer to another confirmed speaker's canonical than to their own canonical built without them
- **THEN** the recalculation is rejected, the previous canonical stays, and the rejection names the other speaker and both meetings

#### Scenario: Foreign meetings dropped by the outlier filter
- **WHEN** the outlier filter kept two of a speaker's meetings with a noticeable share of their speech out of the canonical, and their voices are closer to another confirmed speaker's canonical
- **THEN** the recalculation is rejected, and the rejection names the other speaker and both meetings

#### Scenario: Stale canonicals do not block each other
- **WHEN** the stored canonicals of two speakers are close to each other, while canonicals built from their current voices are separable
- **THEN** the recalculation of each of them is saved, in whatever order they run

#### Scenario: Nearly coinciding canonicals
- **WHEN** a speaker's new canonical has similarity 0.91 to another confirmed speaker's current canonical
- **THEN** the recalculation is rejected whatever the gaps of individual voices

#### Scenario: Few voices
- **WHEN** a speaker has two meetings, and their new canonical in v2 has similarity 0.78 to another confirmed speaker's current canonical
- **THEN** the recalculation is rejected, as under the old rule

#### Scenario: The v1 space unchanged
- **WHEN** a new canonical in v1 has similarity 0.65 to another confirmed speaker's stored canonical
- **THEN** the recalculation is rejected, as before the change

#### Scenario: The drift monitor sees v2
- **WHEN** a speaker has only a v2 canonical, and its similarity to another confirmed speaker's canonical is 0.80
- **THEN** the drift monitor judges the pair by the v2 canonicals and does not report it; a pair at 0.92 it reports

### Requirement: A line carries its own voice
Every line of a meeting processed by a diarizer with per-window voice vectors SHALL store a vector
built from the sound of its own interval within its cluster, not the cluster's shared vector: the
mean of the cluster's windows of at least two seconds that overlap the line, weighted by the length
of the overlap. A line that no such window overlaps SHALL get the vector of the nearest window in
time of the same cluster. Lines of a cluster that has no such window at all SHALL keep the cluster's
shared vector. A line moved by rescue to another speaker SHALL get the vector of the moved sound.
The labels of lines MUST NOT change because of this.

This requirement exists because with the cluster's shared vector everything after clustering sees
two glued people as one: moving lines drags the mixed voice to both, and there is nothing to cut the
glue with.

#### Scenario: A cluster that glued two people
- **WHEN** the diarizer produced one cluster for two people with different voices
- **THEN** the lines of the first person carry vectors close to each other and far from the vectors of the second person's lines; all lines of the cluster have one label

#### Scenario: A line without its own window
- **WHEN** no window of its cluster at least two seconds long overlaps a line
- **THEN** it gets the vector of the nearest such window of its cluster in time

#### Scenario: Moved by rescue
- **WHEN** rescue moved a line to another speaker
- **THEN** the line's vector is built from the moved sound, not from the voice of the original cluster

### Requirement: A manual verdict on a range wins over automatic attribution
Moving lines to a speaker by hand SHALL save a verdict — intervals of meeting time and a track bound
to the speaker. This covers moving from the queue, from the transcript and from the command line.
The verdict MUST NOT depend on line ids.

After every processing of a meeting, a repeated one included, the system SHALL apply the verdicts to
the new lines again. A line goes to the verdict's speaker if the verdicts of its track cover at least
half of its length. Where verdicts overlap, the later one wins. A verdict SHALL win over automatic
attribution, including a confident recognition of another confirmed speaker.

After the verdicts are applied, the canonicals of the affected speakers SHALL be recalculated. The
log SHALL show how many lines and seconds the verdicts moved and how many of them the pipeline had
given to another confirmed speaker.

This requirement exists because reprocessing creates lines anew and used to wipe out manual
attribution: a meeting fixed by ear could not be rerun through an improved pipeline.

#### Scenario: Reprocessing an attributed meeting
- **WHEN** a voice in a meeting was moved by hand to "Alice", and the meeting is processed again, and the pipeline again produced that voice as anonymous
- **THEN** after processing the lines of that interval belong to Alice, and her canonical is recalculated with them

#### Scenario: The pipeline confidently named someone else
- **WHEN** a verdict gives an interval to Alice, and the repeated processing recognised "Mira" there
- **THEN** the lines of the interval belong to Alice, and the log names the number of lines and seconds taken from a confirmed speaker

#### Scenario: Line boundaries shifted
- **WHEN** after reprocessing a line sits on a seam, and the verdict covers 30 % of its length
- **THEN** the line stays with whoever processing gave it to

#### Scenario: A later verdict corrects an earlier one
- **WHEN** an interval was given to Alice, and later part of the interval was moved to Eva
- **THEN** both at once and after reprocessing that part belongs to Eva, the rest to Alice

### Requirement: A verdict follows the speaker record and the meeting
Merging speaker records SHALL move the donor's verdicts to the receiver. Detaching meetings from a
record SHALL delete that record's verdicts in the detached meetings. Deleting a record SHALL delete
its verdicts. Trimming, splitting and merging meetings, and undoing them, SHALL keep verdicts aligned
with the audio, as for "not in transcript" marks. Verdicts MUST NOT affect which lines are excluded
from the transcript.

#### Scenario: A merge after attribution
- **WHEN** a voice in a meeting was given to the record "Zoe", and "Zoe" was then merged into "Zoe Lee"
- **THEN** after the meeting is processed again the lines of the interval belong to "Zoe Lee"

#### Scenario: Detaching a meeting
- **WHEN** a meeting where a speaker had verdicts is detached from them
- **THEN** after that meeting is processed again, the verdicts do not give the lines back to them

#### Scenario: Splitting a meeting
- **WHEN** a meeting with verdicts on both sides of the cut point is split in two
- **THEN** each half carries the verdicts of its range, shifted to its start

#### Scenario: A verdict over an excluded interval
- **WHEN** a verdict is written over an interval excluded from the transcript
- **THEN** the interval stays excluded
