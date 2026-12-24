# Glossary

The words AutoHush's code and docs use for its parts, so that each name
means one thing. Code names are in backticks. See
[DEVELOPMENT.md](DEVELOPMENT.md) for how the parts work together.

**Chosen player**: the media player the user picked for AutoHush to pause
and resume: an app such as Spotify, a Safari web app, or an app added with
Add an App (a checked app). There is one at a time, or none until the user
picks one. In the code it's a `MusicPlayer`.
_Avoid_: music app, target.

**Player session** (`PlayerSession`): the chosen player from its start
until AutoHush quits. It starts the player, tries again after a failed
start, checks again that AutoHush may still control it, runs its
monitoring with the monitoring settings, and keeps the held pauses and the
hand-over. Choosing a player, noticing whether it's installed, and
learning a web app's controls happen outside it and call it. The menu and
Settings show its state.

**Start**: checking that AutoHush may control the chosen player, then
starting its monitoring. A start that fails says why in the health, and is
tried again by itself. One that finds the player not running still starts
its monitoring while Auto-Pause is on, only to list the apps playing (at
the idle rate, as it can pause nothing), until the player opens. _Avoid_:
bootstrap.

**Health** (`AppHealthState`): whether the chosen player's monitoring
runs, and if not, why: starting, ready, not running or not installed,
retrying, a permission needed, or failed. With no player chosen, it asks
for one. The menu's status line says it. _Avoid_: status (that's
everything the menu and the windows show, `AppStatus`).

**Status** (`AppStatus`): everything the menu and the windows show about
AutoHush, as one value: the chosen player and the players to choose from,
the health, the music's state, the apps playing, seen and ignored,
Auto-Pause, learning, an update found. Its rules turn it into words and
icons: the status line, its orange, the menu bar icon.

**App state** (`AppState`): the one place the status is kept. AppDelegate
writes it; Settings and the welcome, learning and Add a Web App windows
read it part by part, each window drawn again only when a part it shows
changes; the menu gets a copy each time it changes (its card follows it
while open, its rows when it next opens). Add an App's windows (the window,
Choose an App and the check's panel) read their own model instead,
`AddAppModel`: its steps, from choosing the app to Use, which Add an App's
own module (`AddAppFeature`) holds with them. _Avoid_: model
(Settings' model is the windows' own: what they alone show, and their
actions).

**Learning session** (`LearningSession`): learning the chosen web app's
controls with the user, from choosing it until it's learned, and again
when asked. It follows the player's learning status, takes the user's
steps (It's Playing, Try Again, Pause It Yourself, It's Paused), and counts
down the minute the user has to pause it, with a note when a step can't be
taken. The windows that show the steps read it from the app state.
_Avoid_: learner (that's the player's own part, which reads the page).

**Window watch** (`WindowWatch`): while AutoHush's windows are open,
follows once a second what they show that macOS doesn't announce: the
permissions, whether notifications are on, launch at login, Diagnostics,
and the players installed while none is chosen (once one is, the
Applications folders are watched instead). Each window says what it
needs; the watch refreshes only what the open ones need, and stops when
none is open.

**Keys' highlight** (`KeyHighlight`, each control `Highlightable`): the
control the arrow keys, Tab and the pointer light, as in macOS's own menus,
whatever the keyboard navigation setting: in the menu and its side window,
Settings' sidebar and page (`SettingsKeys`), the guiding windows and the
logs (`WindowKeys`). Space presses it, and Return where no main button
takes Return; it follows VoiceOver's cursor. _Avoid_: focus (that's
macOS's keyboard focus, which the highlight goes on from).

**User settings** (`UserSettings`): the user's own settings and what
follows from them: Auto-Pause and its snooze, the apps ignored and the
apps seen, the timings, the detection method, the order of Settings' list
of apps. It stores them, and the monitoring, the menu and Settings show
them: Settings reads what only it shows (the timings, detection, the
list's order) here, the rest from the app state. _Avoid_: preferences
(that's where they're stored, `Preferences`).

**Sound Sources** (`SoundSourcesSettingsView`, the page
`SettingsPage.soundSources`, its list `AppListModel`):
Settings' page of the apps heard playing sound, each switched to pause
the chosen player or to be ignored, in the order the user chose
(`AppListOrder`). In the menu, the same apps are under Playing Now,
Recently Played and Ignored Apps.
_Avoid_: the Apps page or tab (its name until 2026-10-19).

**Monitoring** (`MonitoringPipeline`): the engine of one start. It follows
which apps play, decides when to pause and resume the player, and does it.
Each start makes a new one, and it stops as a whole.

**Monitoring settings** (`MonitoringSettings`): what the monitoring
follows from the user's settings: whether Auto-Pause is on now, the
ignored apps, the timings, and the detection method (normal or AntiDot
mode).

**Pause state** (`PlaybackArbiter.PauseState`): where AutoHush's pause of
the player stands: the pause being taken, the pause held (which one, when
it took, a call in it), and whether the player was left to the user after
one. It changes only through its methods, as the mute's state
(`MuteState`) does.

**Held pause** (`HeldPauses`): a pause AutoHush made on a player that the
user then left for another. That player's monitoring runs on only to end
the pause, as it would have with the settings the user sets meanwhile, and
stops once the player has played again and faded back in, or the user
takes it over.

**Parked monitoring** (`HeldPauses.Parked`, `handOver`, `endParked`): a
held pause's monitoring once its player is taken back (chosen again,
checked again or its permission lost). It runs on, its resumes held, until
the next start has taken the pause back, then stops, so a mute standing
for the pause is never lifted in between. With no start, it stops too.

**Hand-over** (`PauseHandover`): the pauses AutoHush holds as it quits,
written down so that the AutoHush opened next (an update, a reopen) ends
them. One older than a minute is ignored.

**Pause hold** (`PauseHold`): how AutoHush holds a pause it made: muted in
its place, by its tap or by the player's own mute (a tap made while the
player said it doesn't play is only lifted at the resume, never played);
the mute kept after the apps stop; a call in it; its real pause pressed as
the output went away, not answered yet.

**Output-gone pause** (`handleOutputDisconnected`,
`PauseHold.outputGone`): with Pause on disconnect and Auto-Pause on, the
player paused at once, without a fade, as the output it plays through goes
away. It's the user's from then on, so it stays paused. A player muted in
its place has its real pause pressed, the mute held until that press is
answered.

**Take over, take back**: a monitoring that starts treats a pause as its
own. It takes over a pause from the hand-over, and takes back a held pause
when its player is chosen again (or checked again, or started again once a
permission taken away is back). The monitoring that held a pause taken back
runs on until the new one has it, so a mute standing for it is never lifted
in between. Taken over or back, a pause keeps a call that came into it, so
Stay paused after calls still applies. Taken back while its real pause is
pressed as the output went away, the new monitoring presses it again.

**Heard, silent** (`PlayerHearing`): what the player's own sound says,
measured through a tap on it: heard lately, or measured long enough with
nothing heard. In AntiDot mode nothing is measured, so neither can be told.

**Playing silently** (`playsSilently`): the player says it plays here, but
isn't heard, like a muted trailer. AutoHush leaves it alone, and the menu
says "Playing silently".

**The user's play** (`PlayerInput`): a key pressed or a click while the
player was already the frontmost app, or a click in one of its own windows
while it isn't (its menu bar icon, its menu: `PlayerWindowClicks`), just
before it played. A play after
it is the user's, so AutoHush doesn't pause it again; without it, a start
is the app's own (an autoplay, the next trailer). Media keys and events
other apps post don't count.

**Restart** (`watchRestart`, `handleRestart`): the player playing again
while AutoHush holds its pause: the pause didn't take, or it started again
by itself. It's muted until the pause is over (unless it's the user's
play); one that can't be muted plays on, and its pause failed.

**Muted instead of paused** (`PauseMute`): AutoHush's mute of the player,
standing for its pause after a restart. It's lifted at the resume; once the
player is paused under it, it's kept until the player plays again, so a
restart by itself is never heard.

**Page mute** (`pageMutesItself`, `isMutedForPause`): a web page muting
its own app in place of a pause it refuses (its mute while an ad plays,
its button saying paused). AutoHush's restart watch and its mute leave
such a player to it. Not a Chromium web app's, nor one whose backup
controls are in use.

**Kept mute** (`MuteState.outlastsApps`, `keptMuteStands`): the mute in
place of a pause that's kept rather than resumed (Resume playback off, Stay
paused after calls, the output gone with Pause on disconnect) while the
player refuses its real pause. It stays with no app playing, the Mac's sleep
included, shown on the chosen player's card as Muted with Unmute, its pause
still tried, until the player pauses, the user pauses or quits it, AntiDot
mode pauses it, or Unmute is pressed: then it's the user's, unmuted. A held
player's, with nothing to show it, ends once no app plays; so does one
muted because it was heard while it said it was paused (kept only as the
output goes away), which the Mac's sleep ends too.

**Quiet listen** (`quietProcesses`, `quietListenInterval`): an app silent
for 10 seconds has its tap released, so it's quiet and no longer counts as
playing. Every 30 seconds while the player plays, and once before each
resume, AutoHush listens to the quiet apps it doesn't ignore for half a
second, to hear whether one plays again.

**Level the volume** (`SystemVolumeLeveler`, `ResumeLeveling`): at a
resume, the Mac's volume lowered to match the apps the player was paused
for when they were quieter, within the Volume Limits, and never raised
again. One for the whole app, so it lowers once per pause of the music,
whichever monitoring resumes. An output with no volume control is left
alone.

**Shortcuts action** (`SetAutoPauseIntent`, `TurnOffAutoPauseForIntent`,
`GetAutoPauseIntent`): something the Shortcuts app can ask AutoHush to do
with Auto-Pause: set it on or off or toggle it, turn it off for one of the
menu's durations, or tell whether it's on now. It acts on the running
AutoHush through `AutoPauseControlling`. _Avoid_: intent (Apple's name for
the code behind one, an App Intent).

**App Shortcut** (`AutoHushShortcuts`): a ready-made shortcut that runs a
Shortcuts action with nothing to set up, offered in Shortcuts, Spotlight
and Siri. AutoHush has two: turn Auto-Pause off, and turn it on. Each
phrase names the app, as Siri requires.

**Focus filter** (`AutoPauseFocusFilter`): a Focus's setting for
Auto-Pause, On or Off, added in System Settings → Focus. While that Focus
is on, Auto-Pause follows it; when it ends, `FocusAutoPause` puts back how
Auto-Pause was, unless the user changed it meanwhile.

**Check** (playercheck, `PlayerCheckRun`): finding out how AutoHush can
pause and play an app it has no support of its own for: its AppleScript,
its playback menu, its page's Play/Pause and its row in the Now Playing
panel are each tried, pausing the app and playing it again, with its window
in each window state. AutoHush runs it in its helper, playercheck
(`Contents/Helpers`), from Add an App; Player Check runs the same in a
window. _Avoid_: test (that's the code's tests), scan.

**Way** (`PlayerSetup.Way`, `CheckResult.WayKind`): one means of pausing
and playing an app: its script, its menu, its page or the panel; or, when
none works and the user chooses it, muting it while other apps play
(`.mute`, its state kept by `MutedAppState`). A check says how each did: in
every window state, in those it could test, in some, in none (or with its
windows closed), not there, not tried or not checked.
_Avoid_: method.

**Window state**: where an app's window is while a check presses it: in
view, covered, on another desktop, covered there, full screen,
minimized or hidden. A way that works in every state works wherever the
user leaves the window. The check's **trip** (`WindowState.trip`) moves the
window through these 7, in the order that takes the fewest moves. **Windows closed** is a state of its own: no
window on screen or within reach (a menu bar player's), where each way
that needs none is tried once.

**Main control, backup controls** (`PlayerControls`, `WayOrder`,
`BackupRouting`): the way AutoHush pauses and plays a player first (its own,
the **recommended** one, unless another that worked is chosen in Settings →
Fine-Tuning, `BackupSwitches.mainControl`; never the Play/Pause key), and its
other ways, pressed when the main one fails, by its window's state: an added
app's the other ways its check found; a built-in player's those measured for
it (`BackedUpPlayer`, `BuiltInBackups+Measured`), a learned Safari web app none; then,
for each, the keyboard's Play/Pause key, and the Now Playing panel last (an
added app's only when it worked in its check). A refused pause is
muted first when it can be, and they're tried while it's muted. Used while
their switch is on (**Use backup controls**, `usesBackups`; **Use the Now
Playing panel while muted**, `panelWhileMuted`, for the panel as a backup;
as the main control it's pressed while muted too); an app added before them has
none until it's checked again. Diagnostics marks the one that paused and
played it last (`LastControls`).
_Avoid_: backup ways, fallbacks.

**Checked app** (`AddedAppPlayer`, kind `.checkedApp`): an app added with
Add an App, offered under "Other Apps" with its "Checked by you" badge, and
controlled the way the user chose among those its check found, the others
that worked kept as its **backup controls** (the keyboard's Play/Pause key too),
pressed by its window's state
(`WayOrder`; a setup kept before that choice may hold several, a press
handed to the next when one fails): pressed by them (`CheckedPlayer`), or
muted instead of paused (`MutedApp`). They're kept as its **player setup**
(`PlayerSetup`).
_Avoid_: custom player.

**Needs reopening** (`MusicPlayer.needsReopen`): the chosen player runs,
but was opened without what it needs to be controlled wherever its window
is (an Electron app's launch option); `reopen()` quits it and opens it
again as it needs. The menu and Settings → General say so, with a Reopen
button; a player the user chose to reopen always (`ReopenChoices`) is
reopened without asking.

**Release candidate** (`AppVersion.releaseCandidate`, `isReleaseCandidate`):
a version published to test the next release before it's out, tagged
`v<version>-rc.<n>` (a GitHub pre-release, never in the Homebrew tap) and
shown as “1.2.7 RC 1”. Only copies with Get release candidates on
(`getsReleaseCandidates`) are offered one, and one is only offered, never
installed by itself. _Avoid_: beta.
