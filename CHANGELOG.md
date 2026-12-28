# Changelog

All notable changes to AutoHush are documented here.
This project follows [Semantic Versioning](https://semver.org/).

---

## [1.4.27] — 2026-12-28

### Fixed

- Security: AutoHush starts its helper only if AutoHush’s developer signed
  it, so another program put in its place can’t use AutoHush’s permissions.
- Security: when AutoHush reopens itself, the program that had opened it
  can’t slip in a command to run with AutoHush’s permissions.
- Security: what apps report to Now Playing is read only from macOS’s own
  service, not from a program with the same name.

## [1.4.26] — 2026-12-27

### Fixed

- On macOS 27.3 and later, an app controlled through Now Playing could take
  about 1.5 seconds longer than needed to resume.

## [1.4.25] — 2026-12-27

### Fixed

- In **Add an App**, when a check that tried a way with a window open ended
  early (the app stopped playing), or couldn’t show Now Playing, **Check
  Again** now waits for a window too: without one, a less complete result
  could replace the last one.
- On macOS 27.3 and later, an app controlled through Now Playing is paused
  up to 3 seconds sooner.

## [1.4.24] — 2026-12-27

### Fixed

- In the Logs window, going to the end with the scroll bar or the **End** key
  no longer sometimes hides the newest entries, or shows an empty list.

## [1.4.23] — 2026-12-26

### Fixed

- On a busy Mac, the Logs window no longer sometimes opens above its newest
  entry: it scrolls again until that entry shows, or until you scroll.
- In the Logs window, the **End** key no longer sometimes stops above the
  newest entry, or shows an empty list.
- A player that AutoHush mutes because its pause didn’t work no longer
  sometimes plays on: its **Play/Pause** could be pressed twice as the Mac
  went to sleep, as the output went away, as **AntiDot mode** was turned on,
  or as the other apps stopped with **Resume playback** off (or after a call,
  with **Stay paused after calls** on).

## [1.4.22] — 2026-12-25

### Fixed

- **Add an App…** also says that its check ended early, and offers **Check
  Again**, when the app stops playing as its window closes.
- **Settings → Fine-Tuning** no longer says that TIDAL’s control works in
  every window state: it wasn’t tested in some.

## [1.4.21] — 2026-12-24

### Fixed

- **Add an App…** says when its check ended early because the app stopped
  playing. A way that failed in some window states also says when others
  weren’t tested.
- If the app stops playing during **Check Again** before a way works,
  **Add an App…** brings back the ways that worked before. The way and the
  switches you had chosen come back too, also when that check is stopped or
  can’t finish.
- **Settings → Fine-Tuning** no longer says that VLC’s and QuickTime
  Player’s controls work in every window state: they weren’t tested in full
  screen.

## [1.4.20] — 2026-12-23

### Fixed

- On macOS 27.3, the **Now Playing panel** works again as a way to pause and
  resume a player: AutoHush opens it from its new icon in the menu bar or,
  when nothing plays, in Control Center.
- A web app, or an app controlled by its page, that doesn’t answer for a
  moment no longer keeps the music from coming back.
- **Add an App…** no longer makes macOS ask to install the developer tools
  on Macs without them.
- **Add an App…** says when a way was only tested in some window states,
  offers **Check Again** when its check was cut short, ends the check when
  the app quits, and no longer reopens AutoHush if you quit it during one.
- **Pause on disconnect** also works when the output goes away while the Mac
  sleeps: the music doesn’t wake up on the speakers. If the output is back
  as the Mac wakes, nothing is paused. It also works when the output goes
  away just as AutoHush pauses the music for a second app, and no longer
  leaves a web app muted.
- The music no longer stays paused for good when the other apps stop just as
  AutoHush pauses it again, or when you unmute it just then.
- An update installed automatically waits while you’re playing music over
  other apps, and a pause handed over to the new version isn’t lost when
  the player is slow to answer.
- A player that doesn’t answer just as another app starts is asked again, and
  paused.
- Going to sleep pauses a muted player that you’ve since changed for another.
- Turning on AntiDot mode over a player that was playing silently pauses it
  as usual.
- Auto-Pause changed by hand during a Focus comes back as you set it when
  another Focus follows and ends.
- Installing an update while it’s downloading waits for that download, and
  **Check Now** is dimmed during an install. A quit during an install no
  longer leaves its disk image mounted.
- Return in the menu’s player search no longer chooses another player when
  the highlighted one is dimmed, and the highlight stays there as Option is
  pressed or released.
- VoiceOver says the step with a time limit when AutoHush learns an app’s
  Play/Pause.
- Two QuickTime Player movies at different volumes each fade back to their
  own.

## [1.4.19] — 2026-12-15

### Fixed

- On macOS 14, clicking a value in Settings (Diagnostics, About) or a line
  in the Logs window no longer leaves a control lit that Space or Return
  would press.
- On macOS 14, the Logs window opens at its newest entry when long lines wrap.
- A slow scroll up in the Logs window is no longer pulled back to the newest
  entry.
- On a busy Mac, the Logs window no longer stops short of its newest entry
  as it opens.
- On a busy Mac, Tab in Settings → Sound Sources no longer stops where the
  magnifier was once the search opens.
- **Pause on disconnect** handles a few more rare cases: the music stays
  paused when AntiDot mode is turned on as the output goes away, or a web
  app is muted for an ad just then; music you start yourself just then
  stays playing, even when two pauses of it are refused.

## [1.4.18] — 2026-12-11

### Fixed

- On macOS 15, the Logs window no longer sometimes opens above its newest
  entry.
- The Logs window, opened again while following new entries, shows the
  newest entry, not where it was left.

## [1.4.17] — 2026-12-11

### Fixed

- Changing the Mac’s time no longer cuts short or stretches AutoHush’s
  waits, or miscounts output disconnects.

## [1.4.16] — 2026-12-10

### Fixed

- Changing the Mac’s time no longer confuses AutoHush about whether you or
  the player started the music, or whether its pause took.

## [1.4.15] — 2026-12-09

### Fixed

- The menu’s player search no longer drops some typed characters, such as
  full-width letters.
- **Reopen** on the player’s card, pressed while AutoHush is already
  reopening the player, says so if the reopen fails.
- **Add a Web App** no longer brings Safari to the front or opens its Add to
  Dock dialog after you cancel, and changing the Mac’s time no longer cuts
  its waits short or stretches them.

## [1.4.14] — 2026-12-09

### Fixed

- The music resumes on time when the Mac’s clock changes while another
  app plays.
- A player AutoHush is reopening no longer shows **needs reopening** when
  the menu opens before the old copy has quit.
- Choosing another web app while one is learning no longer shows a stray
  “didn’t pause in time” note.
- The **Logs** window lists an app AutoHush only mutes under **Player**.
- Player names in Thai, Hindi and other scripts keep their own line
  height and line breaks.
- **Add a Web App** cancels Safari’s Add to Dock dialog when it comes
  soon after AutoHush stopped waiting for it.
- **Stopping Add an App’s check** during a window drag lets the mouse
  button go, so the window no longer follows the pointer.
- **Add an App**, **Add a Web App** and the learning window leave room
  under their last step’s buttons, so they no longer touch the card’s
  edge.

## [1.4.13] — 2026-12-08

### Fixed

- **Pause on disconnect** keeps the music paused in a few more rare
  cases: another app starting just as the output goes away, two outputs
  going away within seconds, Auto-Pause turned off and on again as the
  music resumes, AutoHush quitting or another player chosen just as a
  resume stops for the output going away, the output going away as
  AntiDot mode is turned on, or the Mac’s clock set back or forward.
- With **Pause on disconnect**, a player muted while it said it was
  paused now shows as paused while AutoHush checks it, and as **Not
  playing** once its pause took, never as **Playing**.
- The music started in the player just as AutoHush pauses it for an app
  stays playing when you started it.
- A **web app** muted because it refused a pause is paused, when it can
  be, before AntiDot mode lifts its mute, so it isn’t heard over the
  other app.
- **Stopping Add an App’s check** puts the app’s window back even when a
  step ends just as the stop’s time runs out, and its log no longer says
  a switch wasn’t taken when the stop turned it off.
- **Add an App** recognizes more scriptable apps’ Play and Pause.
- **Level the volume** no longer logs a lowering that the output’s driver
  undid at once, as eqMac’s can.
- The keyboard’s highlight keeps the right order after a row scrolls out
  and back.

## [1.4.12] — 2026-12-06

### Changed

- **TIDAL, Apple Podcasts and apps controlled through their menu** cost less
  while chosen: AutoHush reads only their Play/Pause item each second, not
  their whole menu bar.

### Fixed

- **Choosing players quickly one after another** no longer lifts a
  web page’s mute over the other app, nor drops AutoHush’s pause.
- **Try Again** while a player AutoHush paused is starting again no
  longer leaves its pause to you.
- **Level the volume** keeps a volume key pressed just as it lowers the
  volume, and lowers routing apps’ outputs, such as eqMac’s and Rogue
  Amoeba’s Loopback, at higher levels too, not only low ones.
- **Add an App’s check** leaves a switch for assistive tools as it was
  when the app refused it without saying whether it was on, and no
  longer leaves eqMac’s output muted when ended right after it started.
- **Pause on disconnect:** a muted player that refuses its pause, even
  slowly or as its sound moves to the next output, is no longer unmuted
  there; one heard while it said it was paused stays muted while other
  apps play, if it’s still heard after its pause. Music AutoHush is
  resuming as the output goes away now stays paused.
- **Player tiles** (Settings → Media Player, the welcome window): a long
  name is no longer hyphenated, and no line starts with a dash.
- **VoiceOver** reads each fact and each app in Settings → Diagnostics
  in one stop: a fact’s label and value, an app’s name, judgement and
  evidence.

## [1.4.11] — 2026-12-03

### Fixed

- **Choosing a paused player again, then quickly another**, no longer drops
  AutoHush’s pause.
- **Add an App’s check:** a switch for assistive tools that the app said it
  refused is set back off at the end all the same, in case it took. A check
  still running 90 seconds after Stop is ended by AutoHush.
- **Level the volume** no longer misreads an output that sets its channels a
  moment apart.

## [1.4.10] — 2026-12-03

### Fixed

- **Add an App’s check:** stopped while it turns a switch for assistive
  tools on or off, it puts that switch back as it was.

## [1.4.9] — 2026-12-02

### Fixed

- **Level the volume** no longer leaves the volume higher on an output that
  takes a change a moment late.
- **When the output goes away** while your player is muted, it shows as
  paused only once it really is; if it can’t be paused while other apps
  play, the menu says Couldn’t pause, with Try Again.
- **A web page muted by AutoHush** when the output goes away has its mute
  lifted once it’s paused or quiet; for an added app that tells its state,
  within a second, not at the next pause.
- **An app that starts while AutoHush retries a pause** now pauses your
  player too.
- **Add an App’s check:** a switch for assistive tools turned on while the
  check stops is turned off again.
- **Hungarian:** the hint for a player kept muted uses the formal form, as
  the rest of the app.

## [1.4.8] — 2026-12-01

### Fixed

- **A player kept muted while Auto-Pause is off** or snoozed says “Muted” on
  its card, with Unmute in Settings too, as in the menu; Sound Sources says
  “Mutes your player” then too.

## [1.4.7] — 2026-11-29

### Fixed

- **A player paused by muting** stays quiet when you choose it again or use
  Check Again.
- **A player you stop** while AutoHush mutes it stays stopped.
- **The music pauses from its low volume** when another app starts just as
  it was fading back in, instead of coming back up for a moment.
- **A web page muted during an ad** resumes after the video, and its mute
  is lifted when its resume is skipped.
- **Tab into the players' search** always puts the caret in it.
- **Right-to-left languages:** ↓ and Home start a row at its first control
  in reading order, as Tab does.
- **A player kept muted** after the other apps stopped stays muted when you
  choose it again or use Check Again.
- **A muted player** is no longer faded and pressed again each time another
  app starts.
- **A previous player AutoHush played again** after quitting or updating
  is no longer paused by the next app, and choosing players in quick
  succession keeps a pause.
- **Level the volume** lowers the volume as much as the other app was
  quieter, no longer a little less, and never to 0 %.
- **Typed letters** no longer beep in AutoHush's windows, and keys typed
  as the players' search opens keep their order; Home and End scroll the
  lit row into view.
- **Add a Web App:** cancelling right after Safari's Add takes the web app
  away again.
- **QuickTime Player:** a movie opened or closed during a pause no longer
  mixes up which one to play again.
- **Add an App's check:** Stop leaves the keyboard and the app's page as
  they were, AutoHush's other windows take no clicks while it runs, and
  Start reads the permissions again. Change… asks in Add an App's own
  window.
- **VoiceOver** says what the menu's app switches do, About's version and
  General's Change Player, and the check's requests are no longer cut off.
  With Option held, an app's Remove row no longer gives the dimmed reason.
- **Contrast:** Settings' version line and the warning badges are easier to
  read.
- **An update notice that no longer applies** no longer shows when it was
  already on its way.
- **Stay paused after calls** also holds when the paused player is chosen
  again, gets its permission back, or AutoHush updates during the pause.

## [1.4.6] — 2026-11-23

### Fixed

- **Level the volume** lowers the volume again on outputs that report only
  decibels, such as Background Music's and BlackHole's.

## [1.4.5] — 2026-11-23

### Fixed

- **Level the volume** never turns the Mac's volume up: on headphones that
  report their volume wrongly (Sony WF-1000XM6, for one) it raised it
  instead of lowering it.

## [1.4.4] — 2026-11-19

### Fixed

- **Add a Web App** never closes a Safari window of yours, also when Safari
  is slow to answer or you switch tabs just as it finishes; cancelled, it
  stops waiting for Safari at once, and a busy Safari no longer cuts naming
  the web app short.
- **Headphones unplugged during a pause:** the music stays paused, also
  when the other app stops at the same moment.
- **The music no longer stays quiet** when another app starts just as a
  pause was called off.
- **Level the volume** no longer lowers the Mac's volume while another app
  still plays (Auto-Pause turned off, say).
- **AntiDot mode** unmutes a web app muted during an ad as you turn it on.
- **A pause AutoHush holds** is taken back, and resumed, once a player's
  lost permission is given back.
- **Add an App's check** puts back the page switch of an app on another
  desktop as it was, plays documents as AutoHush does, and Check Again no
  longer asks to reopen an app that doesn't need it or checks the app
  chosen before.
- **The menu bar icon** is no longer taken for hidden on a second display.
- **Diagnostics** shows a player's version after it updates itself.
- **Keyboard:** the highlight follows the focus better in Settings and the
  menu, and input methods without modes and Logs' search compose as they
  should.

## [1.4.3] — 2026-11-19

### Fixed

- **Add a Web App** never closes a tab of yours of the same site, also one
  you went to while the site asked you something first.

## [1.4.2] — 2026-11-18

### Fixed

- **In Arabic and Hebrew,** AutoHush's menu and windows now read right to
  left, as macOS's own apps do; before, only the windows' title bars did.
  The arrow keys follow: a slider and a row of choices step the way the
  arrow points, and ← opens the menu's side windows, as in macOS's menus.
- **A player kept muted** because it refused its pause now stays muted
  while the Mac sleeps, instead of waking up playing out loud.
- **Add a Web App** closes the Safari tab it opened when it fails, so
  trying again no longer leaves one tab behind each time; a tab of the
  same site you had open stays.
- **Auto-Pause turned off** now shows in the menu bar icon and in
  Diagnostics even while your player isn't running.
- **Long player names** cut short in the menu and Settings show the whole
  name when you point at them, also on a player that isn't installed.
- **An app added with Add an App** and paused through the Now Playing panel
  only remembers its row once a press there worked, so a press on another
  app's row isn't repeated later.
- **A pause your player refuses** no longer brings the music back at full
  volume for a moment before AutoHush mutes it, nor leaves it playing at a
  partly faded volume; and when your headphones go away during a fade,
  AutoHush tries all of the player's ways to pause it.
- **Reopen AutoHush** (after allowing Audio Recording) puts the volume back
  and lets your player go before quitting, as any quit does.
- **Players installed** in an Applications folder that was deleted and made
  again are noticed again.
- **The first key typed** into the players' search reaches its field, after
  what's typed there, so accents and other input methods work there on a
  busy Mac.
- **Keyboard:** Return and the highlight keep working in a window shown
  again; the highlight starts following VoiceOver later if it couldn't at
  first; End and Page Down reach every player tile, however many; Delete
  with nothing to remove no longer beeps; VoiceOver reads Try Again's
  result reliably; and Logs' time column follows a change of time zone.

## [1.4.1] — 2026-11-13

### Fixed

- **Level the volume** lowers the Mac's volume as your player resumes and
  leaves it there: AutoHush never raises it again, so it no longer goes
  back up by itself later.

## [1.4.0] — 2026-11-11

### Changed

- **Tab and Shift-Tab** now stop at every control, one by one, in the
  menu, Settings and the other windows: each tile, duration and button in
  a row, not only the row, right to left in Arabic and Hebrew. The arrow
  keys work as before.
- **In Settings, Tab** goes through the sidebar and the page as one loop,
  in reading order: Back and Forward, a search, then the page. Tab on a
  sidebar row lights it; Return or Space shows its page.
- **Shift-Tab and Tab** reach a window's search field too.
- **The keys** go on from the control that has the focus, and follow
  VoiceOver's cursor, so Return and Space act on what it's on.
- **↓ on AutoHush's menu bar icon** (after Control-F8) opens the menu.
- **Every control is reachable by keyboard:** a search's clear button,
  Settings' Back and Forward, long release notes, and the Logs window.
- **Holding Option in the menu** turns Settings into Diagnostics and an
  added app's row into Remove; Option-Return or Option-Space presses them.

### Fixed

- **With Increase Contrast in light mode,** the menu's card is light,
  so its words can be read.
- **The menu's section titles and Settings' sidebar notes** are easier to
  read.
- **Turning Auto-Pause off** while the music comes back up no longer
  leaves it quieter.
- **With Level the volume on,** an app that pauses your player as it
  starts now plays at your volume, not lowered.
- **Unplugging headphones** right as a fade starts now pauses at once,
  without a fade on the speakers.
- **Turning Pause for VoiceOver off and back on** while VoiceOver speaks
  pauses the music again.
- **The Now Playing panel** now controls apps whose sound comes from a
  helper, such as WebKit apps and Safari web apps.
- **Check Again and then Use** on your paused player no longer leaves it
  paused after the other app stops.
- **A web app paused across an update** gets its browser's switch turned
  off when its pause ends.
- **The welcome window** fits short screens: its players scroll.
- **The menu** shows one highlighted row at a time when you use the keys.
- **Diagnostics** no longer says notifications are allowed when macOS
  never asked.
- **A pause under way as the Mac sleeps** is forgotten after waking, as a
  paused one is, and the music is paused again if apps still play.
- **Pausing a player through its menu** no longer fails while the app
  rebuilds that menu.
- **A pause through the Now Playing panel** that didn't work is now
  noticed when the app can tell another way.
- **Automatic update checks** resume after the Mac's clock went back.
- **Opening a second copy** no longer raises the volume or unmutes the
  output while the first still uses them.
- **The Logs window** keeps following new lines after a day of running.
- **A player chosen again** while another starts keeps the pause
  AutoHush held for it.
- **Add a Web App,** cancelled and tried again, no longer covers
  Safari's dialog.
- **The pointer resting on a dimmed control** no longer hides the
  focused control's highlight or takes its keys.
- **Add an App's check** says why a press through the Now Playing panel
  failed, counts each way it tried, and reads app names with “: ” in
  permission lines; Stop with the app's windows closed plays it again
  first, and a song's tile no longer replaces the app's Play/Pause button.

## [1.3.4] — 2026-11-09

### Fixed

- **An update pulled and published again** gets its notification again.

## [1.3.3] — 2026-11-09

### Fixed

- **Add an App:** Choose an App… opens the list without the note left by
  a pick you cancelled.
- **Going back from a release candidate,** the update text no longer says
  "release candidate" twice.

## [1.3.2] — 2026-11-08

### Fixed

- **Add an App, an app picked with Other App…:** after AutoHush reopens for
  it, if the app doesn't open, the list still shows it selected, not
  another app.
- **VoiceOver** says why an app can't be checked each time, also when the
  list opens with the note.

## [1.3.1] — 2026-11-08

### Changed

- **Shorter update texts:** the update window says only the version you
  have, since its title names the new one, and no longer explains what a
  release candidate is.

### Fixed

- **Check Again… on an app moved or deleted since it was added** opens the
  list of apps and says AutoHush can’t find it, instead of seeming to do
  nothing.

---

## [1.3.0] — 2026-11-07

### Highlights

- **Backup controls:** when your player's usual control fails, AutoHush
  tries its other ways to pause and play it.
- **Choose your player's main control** in Settings → Fine-Tuning.
- **Pause for VoiceOver:** VoiceOver speaking pauses your player too; you
  can turn it off.
- **The keyboard and VoiceOver** reach everything in the menu, Settings and
  AutoHush's windows.
- **A Help menu, and Undo in Settings.**

The details follow.

### Added

- **Pause for VoiceOver** (Settings → Fine-Tuning → Detection): VoiceOver
  speaking pauses your player, as any app heard does; turn it off to
  keep listening while it speaks.
- **Backup controls for an app added with Add an App:** the other ways
  that worked in its check now back up the one you chose. With its window as
  it is now (minimized, hidden, on another desktop…), a way that didn't
  work there in the check is passed over for one that did, the Now
  Playing panel last; the keyboard's Play/Pause key backs it up too,
  before the panel, only while macOS says the app is Now Playing. A pause
  that doesn't take is muted instead, as before, and the other ways are
  then tried while it's muted (the key and the panel once); when it can't be muted (AntiDot mode, no Audio Recording) and
  for a refused resume, at once. An Electron app whose page is a backup
  control is reopened with its option too, as one whose page is its main
  control. Apps added before keep their one way until they're checked
  again.
- **Backup controls for the built-in players and web apps:** Spotify,
  Apple Music, VLC, Apple Podcasts, TIDAL, QuickTime Player and Safari web
  apps (once learned) get them too, the ways that worked for each when checked: Spotify,
  Apple Music and VLC their playback menu, Spotify its page (learned by
  AutoHush itself the first time it pauses Spotify), every player the
  keyboard's Play/Pause key and the Now Playing panel. They're used as an
  added app's are; a web app's refused pause is muted by AutoHush, which
  tries them meanwhile. Where no mute can follow a pause (the output went
  away, the Mac going to sleep), any player's backups are tried at once.
- **Backup controls stand in for a missing permission:** when your
  player's main control needs a permission that isn't allowed (Automation
  for its AppleScript, Accessibility for its menu, its page or the Now
  Playing panel), and its backup controls can do without it (one that
  tells whether it plays, its menu or its page, among them), AutoHush
  controls it by its backups instead of saying it can't control it, and
  goes back to its main control once you allow it. Meanwhile the menu
  shows "Allow … Access…" with "Until then, its backup controls are
  used.", and Settings says AutoHush controls it by its backup controls. A main control chosen
  in Fine-Tuning while backup controls are off needs its own permission.
- **Use backup controls** and **Use the Now Playing panel while muted**
  (while the panel is a backup control), the first on and the second off
  by default, in Settings → Fine-Tuning for your player (Media Player has a
  row to them, with what they're set to) and in Add an App's last step; a
  change takes effect at the next pause or play, and **Restore Defaults**
  sets them back. **Details…** in Settings lists
  its main control and its backup controls, with how each works; an app
  added before them says to check it again. Diagnostics lists its main control and, while they're used, its backup controls, the ones that paused
  and played it last marked, then the switches.
- **Choose your player's main control** in Settings → Fine-Tuning,
  among the ways that worked for it, the recommended one first; **Restore
  Defaults** puts it back. A page AutoHush hasn't learned yet shows
  dimmed until it has.
- **Page Up, Page Down, Home and End** move the keyboard's highlight in
  the menu and Settings, a page at a time or to the first and last row.
- **VoiceOver** follows the arrow keys' highlight, and Zoom shows where
  it is. VoiceOver says which permission each Allow… button in the
  welcome window asks for, when one is allowed, when Add an App's check
  blocks the keyboard (and that Escape stops it), and how many results a
  search found.
- **Reasons for the keyboard:** while the arrow keys are on a control
  whose reason was only in its tooltip, it shows under it: why a player
  is dimmed in AntiDot mode (the keys now stop on it), why to reopen
  the player, what the update choice does.
- **The arrow keys in the welcome window** and in Add a Web App, the
  learning window, Add an App and the check's warning, as in Settings
  (Space presses the lit control, Return the main button; typing goes to
  the welcome's search), with VoiceOver and Zoom following.
- **The welcome window starts with your player picked** when it can
  tell which one it is (the one playing, else the one open, else the
  only one installed), and a double-click on a tile chooses it.
- **The welcome window says AutoHush lives in the menu bar**, and what
  Use AntiDot Mode Instead trades ("No purple dot; a little less
  precise."), there, in the menu and in Settings. Audio Recording's
  notes say audio is never recorded.
- **A Help menu** while a window is open, with macOS's search, and
  **AutoHush Help** (⌘?), which opens the README's tips and
  troubleshooting; Settings → About's **Help** link (in place of GitHub)
  opens it too.
- **Undo in Settings:** Edit → Undo (⌘Z) and Redo bring back what a
  card's **Restore Defaults** changed, on that card's page, and apps
  removed from Sound Sources, each in its place and still ignored if it
  was. What can be undone is forgotten when Settings closes.

### Changed

- **Settings → Fine-Tuning's card for your player** offers Learn
  Controls… for a web app whose controls aren't learned yet, and says when
  its backup controls stand in for a missing permission, before you turn
  them off.
- **Settings → Sound Sources** lists VoiceOver only while Pause for
  VoiceOver is on.
- **The menu's warning while backups stand in** says the other way to end
  it: choosing another main control in Fine-Tuning.
- **Add an App's warning for an app with all its windows closed** says
  what happens then: nothing is moved, the mouse and keyboard stay free,
  each way is tried once, under a minute.
- **More reachable with the keyboard and VoiceOver:** the logs window
  scrolls with Page Up, Page Down, Home and End; VoiceOver says a
  pop-up's choice as the arrow keys reach it, what an app does now when
  Return switches it in Sound Sources, and the menu's row it goes back to
  as the players close (← in their empty search closes them too), and the
  menu no longer closes as they open with
  VoiceOver on; About's Help, What's New and Report an Issue say they
  open in your browser instead of reading out their address; Add a Web
  App's address field is outlined with Increase Contrast.
- **The menu and Settings highlight in grey:** what's under the pointer
  takes macOS's faint grey, as the rows of the Sound, Wi-Fi and Bluetooth
  menus do, instead of the accent color; the arrow keys' highlight keeps
  its accent outline.
- **Audio Recording is asked for only when you click its Allow…**
  (in the welcome window, the menu, Settings or Add an App): macOS's
  prompt no longer opens by itself at the first launch, over the
  welcome window. Until then, the menu offers it as when it's turned off.
- **After Allow… opens System Settings** for Audio Recording, AutoHush
  says to turn it on there, then reopen, instead of "Allowed" before
  it's on.
- **Tab and Shift-Tab** move the highlight as ↓ and ↑ do, in the menu,
  Settings and AutoHush's windows, with the same highlight.
- **Easier to read and reach:** Add an App's ways can be chosen from the
  keyboard, the chosen one shown as a selected player; the Main control
  list says in words how each control did in its check; faint texts are
  easier to read, and a search's ✕ easier to click.
- **A click anywhere on a row with a list** shows its choices, as a click
  on a switch's row turns it: "When an update is found" in Settings →
  About, "Your account's country" in Add a Web App.
- **When something goes wrong, AutoHush says what to do:** a web app
  whose controls aren't learned says "Controls not learned" in orange,
  with Learn Controls… under it; the alert after a failed pause or
  control offers the one fix that can help (Learn Again…, Check Again…,
  Try Again, Check for Updates, Turn Off AntiDot Mode, Allow Audio
  Recording Access… or Reopen AutoHush), without error numbers; a failed
  update check says "GitHub didn't answer. Try again later."
- **In AntiDot mode**, Playing Now marks an app that counts only because
  its sound is on ("Sound on, may be paused"), and the menu's surprising
  status lines say why in a tooltip and to VoiceOver.
- **The keyboard's highlight is easier to see:** outlined where the
  arrow keys put it, and only one control lit at a time (the pointer's or
  Tab's, whichever moved last).
- **Selected apps** in Settings → Sound Sources and in Add an App's list
  show in the accent color, as in macOS's lists, so they no longer look
  like the pointer's highlight.
- **Increase Contrast** outlines AutoHush's own faint tints too.
- **Countdowns and Add an App's "keys are blocked" line** are in the
  normal text color, easier to read; their icon stays orange.
- **The menu bar icon** is slashed while Auto-Pause is off, not only
  dimmed.
- **Adding a player from the welcome window** no longer leaves the
  welcome waiting behind the new app for Done: it closes by itself when
  nothing is missing, or comes forward to ask for what is.
- **Settings explain themselves:** General's Auto-Pause says what it
  does ("Pauses your player while other apps play."), with a **Sound
  Sources** row under it; Media Player says when the chosen player still
  needs a permission, with the button that allows it, as General does.
- **Detection's ways** say what counts in a sentence each, and **Open
  audio streams only** is now **Any app with sound on**; the silence
  threshold says "Off in AntiDot mode" while it's greyed out.
- **Turn off for** hides while Auto-Pause is off; while AutoHush is
  turned off for a while, it reads "Turned off for", with the chosen
  time selected and the time left.
- **Settings → Sound Sources** says "ignored", as the menu does, and
  Sort by's **On/Off** is now **Status**; while the list is empty, it
  says **Ignore an App…** adds one now.
- **Diagnostics** says "other desktops", and what to do when a web
  app's window there can't be reached; the menu says "Starting…" while
  AutoHush starts, and Diagnostics says it once.
- **The chosen player's tile** is filled with the accent color, its text
  white, and a highlighted button in the accent color shows a ring around it, so neither looks like
  the keyboard's highlight. Settings says "purple dot" for macOS's
  recording indicator.

### Fixed

- **Settings → Sound Sources' search** closes with its ✕, which only
  cleared it, and a click in its field no longer closes it. Its "Search"
  is a placeholder that goes as you type, as in the other searches, no
  longer a label in front of what you type.
- **A player kept paused when you choose another** follows the settings
  you change meanwhile (Resume playback, fades and the rest).
- **A "Turn off for" that ends while the Mac sleeps** ends as it wakes,
  not up to its whole length later.
- **Keys with nothing to act on in the menu** (Delete, letters) no longer
  beep.
- **An update being installed from its kept download** is no longer
  deleted midway by a settings change.
- **Keyboard:** a clicked Settings sidebar row no longer takes the
  keys' outline; ↓ reaches every row of General (with Reopen showing)
  and Diagnostics; ↓ and Tab leave Sound Sources' search for the apps it
  found, and Escape closes it; typing goes back into Add a Web App's
  address; Return, Space, ← and → act on the highlighted control; the
  country pop-up and Buy me a coffee can be reached by keys.
- **VoiceOver:** it follows a row or button that shows another page in
  Settings, hears a player row's line ("Not installed", "Click to
  add"…), the app chosen with ↑ ↓ in a search, Auto-Pause on the menu's
  card, which permission Diagnostics' Allow… asks for, and "Restored"
  after Restore Defaults; titles aren't read twice; Voice Control matches
  the names shown; closing the players puts it back on Change Player, and
  typing in Sound Sources' search drops the keys' outline.
- **Add a Web App** moves beside Safari's Add to Dock window while it
  shows, and back after: it could cover its Add button.
- **Escape** presses Cancel (or Later) again in Add an App, Choose an
  App, Add a Web App, the check's warning and the learning window: it
  did nothing there, while a click on Cancel worked.
- **Add an App's check** no longer marks an app's page as not working
  minimized or hidden when AutoHush can press it there: it keeps the
  page readable through every window state, as AutoHush does. It also
  keeps how each way did in each window state, and why one failed or
  wasn't tested.
- **An added app paused through its page while its window is out of
  sight** (minimized, hidden or on another desktop) plays again when the
  other app stops within 10 s of the pause; it stayed paused. Minimized
  or hidden, its pause is no longer taken for a refusal that muted it
  too: what it reports to Now Playing, or its sound, tells.
- **Clicking a row with a switch** in Settings, or an app's row in the
  menu, switches it wherever you click on the row, not only on the
  switch.
- **Settings → Sound Sources:** Return switches the highlighted app on or
  off; Space still selects it for Remove.
- **An app that can only be muted** no longer blames AntiDot mode for
  it while AntiDot mode is off: muting needs Audio Recording.
- **Settings → Diagnostics** scrolls to the arrow keys' highlight; it
  went below the window's edge.
- **Reduce Motion:** the highlight scrolls into view without an
  animation, and Sound Sources' rows don't slide.
- **Release candidates, where AutoHush can't update itself** (outside
  Applications, or installed with Homebrew): the update window says when
  it offers a release candidate, and why it offers the latest release on
  one. With Homebrew, which has no release candidates, it says to
  download one from GitHub, and to go back with `brew reinstall`. The
  way back that installs itself says why in fewer words.
- **Unplugging headphones while the player fades back up** (an app
  stopped just as AutoHush paused it) pauses it, as Pause on disconnect
  says.
- **A player muted because it wouldn't pause** no longer keeps the
  earlier "Couldn't pause" behind the card's info button.
- **A player removed or deleted while chosen** shows again in Settings →
  Sound Sources and the menu's Ignored Apps.
- **Add an App's check** plays the app again after its last test, so it
  never ends with the app paused; it judges each way by every window
  state it tried, and reads an app's menus as AutoHush does.
- **Add a Web App** takes only a web app of the site being added, not
  another one made meanwhile.
- **Players controlled through Now Playing** pause and resume faster while
  Now Playing is hidden in the menu bar.
- **The arrow keys** reach an added app whose reason for being dimmed
  goes away while the list is open.
- **A player that refused its pause stays muted** rather than playing out
  loud after you unplug headphones (Pause on disconnect), with Resume
  playback off, or once the apps stop: the card says "Muted" with Unmute
  (also after you turn Auto-Pause off), AutoHush keeps pressing its pause,
  and once it pauses, it's unmuted and stays paused. Pausing, stopping or
  quitting it yourself ends it too. A player you switched away from in that
  state is unmuted once no app plays, as any pause cut short by switching.
- **Check Again…** (in Settings → Fine-Tuning and in the alert after a
  failed pause) opens Add an App on your player, even while it shows
  another app; another app's unused result is kept.
- **An update downloaded while you change Updates' settings** follows them
  once the download ends, rather than being kept and announced anyway.
- **Typing with an input method** (Japanese, Chinese…) in the searches of
  the welcome window and Add an App: ↑, ↓ and Tab stay with what you
  compose.
- **Diagnostics** shows Automation as allowed once it's read so, and reads
  Accessibility as the rest of AutoHush does.
- **The Play/Pause key as a backup** is pressed without waiting for an
  answer it doesn't need.
- **Music you start with a media key, AirPods or Control Center** while
  another app only holds its sound open is no longer paused for a moment:
  AutoHush first listens whether that app really plays.
- **Switching player or quitting AutoHush while it pauses your player**
  plays it again instead of leaving it paused.

---

## [1.2.9] — 2026-11-01

### Changed

- **Settings → About** describes AutoHush as the README does: “Whatever’s
  playing steps aside when something else needs your ears.” Its icon, name,
  version and description are centered, each on a line of its own, the
  icon and the name sized to the window (the icon beside the name in a
  short window), and the page stays centered. Settings is at least 650
  points tall again, so About fits in nearly every case.

### Fixed

- **Add an App:** an app that quits after it started playing, before the
  check starts, is told at once, with Open and, after Check Again, Back
  to Result, instead of only when you start the check; the warning before
  the check closes with it. After Check Again with its windows closed, a
  window closed again before the check goes back to waiting for one.
- **Add an App, with Mission Control's desktop shortcuts off:** the
  warning dims the two desktop states the check can't reach.
- **Add an App, after Check Again with the app's windows closed:** once a
  window is open on screen, the wait for it to play no longer looks at
  every desktop's windows twice a second.
- **Add an App's check, stopped:** its log says its window was put back
  and the app unmuted, as a finished check's does.
- **Release candidates:** the update window says when what it offers is a
  release candidate, a test version of the next release, and, while
  you're on one with Get release candidates off, why it offers the latest
  release; turned back on, it stops offering that release.

---

## [1.2.7] — 2026-10-31

### Added

- **Release candidates:** turn on **Get release candidates** (Settings →
  About → Updates) to be offered the versions published to test the next
  release before it's out. One is never downloaded or installed by
  itself, only offered, and AutoHush moves on to the release that follows.
  Turned off while you're on one, AutoHush offers the latest release
  instead. A release candidate shows as, for example, “1.2.7 RC 1”.
  Turned off while one is offered, the offer goes at once.

### Fixed

- **Level the volume:** the Mac's volume now goes back up once your
  player is paused, not as it starts fading out, so a pause called off
  (the other apps stopped during the fade-out) or one that fails keeps
  the music at the volume it was playing at. A player muted in place of
  a pause puts it back at once too.
- **Resuming:** an app that's ignored no longer delays the resume when it
  says it plays during the quiet listen; a player whose state is read
  once a second is asked again after its resume even if another app
  played and stopped meanwhile; a player that starts as AutoHush starts
  shows as playing at once.
- **A web app muted during an ad** while the Mac fell asleep no longer
  leaves the next pause taken for a mute.
- **Opening a second copy of AutoHush** while the first holds your
  player paused: the new copy waits for the old one to hand the pause
  over before it starts, so the music comes back.
- **Add a Web App:** a web app whose adding you stopped (choosing another
  site, or Learn Again) no longer becomes your player anyway.
- **The menu's card:** after a resume that gave up, turning Auto-Pause
  off keeps “Couldn’t resume” with its Try Again, which still works; the
  highlight goes back to the card when the Try Again under the pointer
  goes away.
- **Add an App:** a Check Again that ends because the app quit brings the
  earlier result back, with **Use**; the permissions shown are always the
  chosen app's; the warning before **Change…** opens in front.
- **An app added with Add an App controlled through the Now Playing
  panel:** a press the panel refuses counts as failed, so AutoHush tries
  the next way or mutes it, instead of taking it for done; pausing and
  playing no longer listen first when every way checks its own presses
  (up to half a second sooner); the AppleScript command and properties
  kept are chosen the same way at each check.
- **Error alerts** say their text once when AutoHush has no words of its
  own for the error.
- **The welcome window:** with many players, the tiles keep the height
  they have while you type in the search.
- **Settings → Diagnostics** no longer reads a menu player's words on the
  main thread (a pause of the window with a large app).
- **The Logs window:** the player's mute, Pause on disconnect and Level
  the volume's lines are filed under Player.
- **Add an App, with Mission Control's desktop shortcuts off:** the
  check can't show another desktop without **Move left a Space** and
  **Move right a Space**, so the warning before it now says to turn them
  on, with **Open Keyboard Settings…**; the note goes once they're on.
  The check presses the keys they're set to, so it works with other keys
  than Control-← and Control-→ too.
- **Add an App, after Check Again with the app's windows closed:** the
  wait for a window looks at the window list first, so it does much less
  work until a window opens.
- **Add an App's check, in Chrome:** a page using Chrome's own media
  controls is pressed in the first window state too, so its way isn't
  marked as not working with the window in view; the check's verdict
  judges the page by every window state.
- **Release candidates:** turning **Get release candidates** on or off
  while a check runs asks again once it ends; a release candidate offered
  again after the switch went off and on is announced again.
- **The Logs window:** Level the volume's loudness measurements are filed
  under Player too.
- **Add an App's check:** it no longer asks for Audio Recording or
  Automation when you went on without them in the second step.
- **Player Check:** the switches it turned back on are reported so, and it
  brings the right app back to the front after a page check.

## [1.2.6] — 2026-10-29

### Fixed

- **Add an App, after Check Again:** **Back to Result** brings the last
  result back, with **Use**, until the new check starts, also if the app
  quits meanwhile; **Change…** asks first, since it forgets that result.
- **Add an App, for an app checked with its windows closed:** a note says
  to open one of its windows before checking again, and after **Check
  Again** AutoHush waits for a window as well as for it to play, so the
  check doesn't find them closed again.
- **Add an App:** while it waits for the app to play after **Check
  Again**, the keyboard focus is on **Back to Result**, not **Change…**;
  VoiceOver says “Works” once on a way's card, and says when AutoHush
  waits for a window too.
- **The check:** an app whose window can't go full screen (its green
  button only zooms) skips that window state at once, saying so, instead
  of waiting 6 seconds for it. Run from Terminal with the checked app in
  front, it comes back to the desktop it started on, so a window moved to
  another desktop is tested there instead of reading as on screen.

## [1.2.5] — 2026-10-29

### Fixed

- **Add an App, for an app checked with its windows closed:** when a way
  didn't work, or wasn't checked for want of a window, **Check Again**
  shows beside **Use**, to check the app again with a window open.
- **Add an App:** VoiceOver says “Works” for a way that worked in some
  window states too.

## [1.2.4] — 2026-10-28

### Fixed

- **Add an App, for an app checked with its windows closed:** a way that
  didn't work says it was tried with its windows closed, the page's
  Play/Pause says "its windows were closed", and VoiceOver says "Works"
  for a way that worked.
- **PlayerCheck:** for an app with no AppleScript and no playback menu,
  its verdict names its row in the Now Playing panel when that row paused
  and played it, instead of saying AutoHush can't control it.

## [1.2.3] — 2026-10-27

### Fixed

- **Add an App, for an app checked with its windows closed** (a menu bar
  player): a way that worked says "With its windows closed", not "In every
  window state", since it was tried once; its page's Play/Pause says why it
  wasn't checked (its window was closed).

## [1.2.2] — 2026-10-27

### Changed

- **Add an App** warns on every way that works only in some window
  states, not only on the recommended one.
- **About**'s Updates row says when the last check was, instead of
  repeating AutoHush's version.

### Fixed

- **macOS's power chime and Mail's sounds** no longer pause your player.
- **A player played from its menu bar icon** (with its windows closed) is
  yours: AutoHush no longer mutes it as if it had started by itself.
- **Add an App's check** finds the ways that work for an app playing with
  its windows closed (a menu bar player), trying each once without moving
  anything; before, it read its closed window as on another desktop and
  approved none.
- **A muted player whose pause keeps failing** is tried less and less often,
  at most once a minute, instead of every second.
- **Added apps paused through the Now Playing panel** resume reliably while
  their row shows the track's time.
- **Sound Sources' Sort by** opens with Return or Space once the arrow
  keys reach it, as About's update pop-up does.
- **Added apps read through Now Playing** get it back a few minutes after
  macOS's log stops answering for a while; before, only a restart of
  AutoHush did.

## [1.2.1] — 2026-10-27

### Changed

- **A calmer About page.** AutoHush's icon sits beside its name and
  version, and **When an update is found** is a pop-up menu, so the page
  fits without scrolling.
- **Tidier Settings.** **Stay paused after calls** sits under **Resume
  playback**, as a part of it, and Sound Sources' list is headed **Apps**.
- **Restore Defaults** under a card shows only once one of its settings
  differs from its default. **Launch at login** is yours: it doesn't
  count, and Restore Defaults leaves it alone. VoiceOver reads each with
  its card's name and says “Restored” once it's pressed; pressed from the
  keyboard, the highlight moves to the card's first row.
- **Clearer messages.** The alerts behind the ⓘ ("Can't control",
  "Couldn't pause", "Couldn't resume") say why once, in English, and Add
  an App's recommended way says, beside an orange warning sign, where it
  doesn't work.
- **Quiet apps heard again.** An app that goes quiet but keeps its sound
  open, as games and audio apps do, is heard again while your player plays
  (a short listen every 30 s), and just before AutoHush resumes it, so the
  music doesn't come back over it. Apps you ignore aren't listened to, and
  nothing is in AntiDot mode.

### Fixed

- **No purple dot as you open the menu.** Opening the menu while your
  player plays on its own no longer measures its sound. A player playing
  silently shows as playing again once the other apps stop, since nothing
  measures it then.
- **The menu's card lights up again** under the pointer after the pointer
  has been on **Change Player**.
- **Opening AutoHush again** while it runs (from Finder, Spotlight or
  Launchpad) opens Settings → General, which says when the notch or other
  icons hide its menu bar icon, or brings back a window of its own you
  minimized, Settings on its page. Before, nothing happened.
- **About's update pop-up** opens with Return or Space once the arrow keys
  reach it, as a pop-up does.
- **Add an App's check** judges a pause or play through an app's script,
  page or menu by the same signs, in the same order, as AutoHush then
  reads the app, so a way it approves works the same afterwards.

## [1.2.0] — 2026-10-25

### Added

- **Back and Forward in Settings**, as in System Settings: the arrows
  before the page's name, or ⌘[ and ⌘] in the View menu.

### Changed

- **A shorter menu.** The settings are in Settings only, and you choose
  your player from **Change Player**, the card's last row.
- **Simpler Settings.** The players have a page of their own, **Media
  Player**, and General keeps your player with **Change…**. AntiDot mode
  is in **Behavior**, and the update settings are in **About**. Every card
  with settings has its own **Restore Defaults**.
- **Everyday and Advanced settings.** The sidebar groups what most people
  change apart from fine-tuning and checks. Behavior keeps the switches;
  the timings, fade lengths, volume limits and detection are in the new
  **Fine-Tuning** page, and each Behavior card shows what they're set to,
  one click away.

## [1.1.0] — 2026-10-25

### Added

- **Muting what won't pause.** If your player keeps playing after AutoHush
  pauses it, starts again by itself (an autoplay, the next trailer),
  refuses to pause, or is heard while it says it's paused, AutoHush mutes
  it until the other apps stop and keeps trying to pause it. The menu says
  **Muted**, with **Unmute**. Needs Audio Recording; not in AntiDot mode.
- **Playing silently.** A player that says it plays but can't be heard (a
  muted trailer) is no longer paused for nothing; it's paused the moment
  it's heard.
- **Your play counts; an autoplay doesn't.** If your player starts while
  other apps play, AutoHush leaves it playing only when you clicked or
  pressed a key in it just before. Media keys and the click that brings it
  forward don't count.
- **Couldn't resume.** When your player doesn't answer AutoHush's resume,
  the menu and Settings say so, with **Try Again**.
- **The menu bar icon starts beside the system's icons,** where the notch
  or other icons don't hide it; **Keep icon next to system icons**
  (Settings → General) keeps it there.

### Changed

- Settings → General's last card is titled **Startup and Menu Bar**.
- macOS's Audio Recording prompt says AutoHush measures your player too.

### Fixed

- Add an App now sees Apple TV playing.
- A player that stops right after AutoHush resumes it no longer shows as
  playing on another device.
- An added app reporting "Unknown" to Now Playing (Apple TV's trailers) is
  no longer taken as paused.

## [1.0.0] — 2026-10-22

### Changed

- **Updating from 0.12.1 or earlier takes one install by hand.** AutoHush
  is now signed with an Apple developer certificate, because macOS runs an
  app's Shortcuts actions only when a developer team signed it. Copies
  before 1.0.0 accept only their old certificate, so they can't install
  this version themselves and say they couldn't install the update.
  Download it once from the [releases
  page](https://github.com/hfustercabre/AutoHush/releases) (**Open Release
  Page** goes there), quit AutoHush and drag the new one onto Applications,
  replacing the old one (`brew upgrade --cask autohush` does it too). Later
  versions update themselves as before. After this install:
  - macOS asks you once more to confirm opening it, as on your first
    install: **Open Anyway**, in System Settings → Privacy & Security
    (Homebrew handles this).
  - macOS may ask again for AutoHush's permissions: Audio Recording, and
    Accessibility if your player needs it.
  - If AutoHush says a permission is missing while System Settings shows
    AutoHush switched on, that switch belongs to the old copy: select
    AutoHush there, remove it with **−**, then allow it again.
- **AutoHush is now free software under the GNU GPL,** version 3 or any
  later version (GPL-3.0-or-later). Versions up to 0.12.1 stay under the
  MIT License.
- **AutoHush looks like the macOS it runs on.** Its text uses macOS's text
  styles and sizes, its switches, buttons, choices and sliders are macOS's
  own, and its colors are macOS's, in light and dark mode. Settings' pages
  are macOS's grouped forms, as System Settings', with each section's title
  over its box, and the players in Settings → General are grouped the same
  way, each group's note under its title. The other windows use macOS's
  group boxes. Liquid Glass stays for the menu's card.
- **The menu is AutoHush's own panel,** so its parts fold and unfold
  smoothly, the panel's height following (at once with Reduce Motion). The
  card and the buttons stay put, and only what's between them scrolls when
  the menu is taller than the screen, as in macOS's own menus. The card
  also shows what AutoHush can do with your player, as Settings → General
  does: its permission allowed, and whether it fades. Media Player and
  Ignored Apps are parts like the settings', a title over a row: your
  player and what kind it is; the ignored apps' icons and names. Each row
  opens a window beside the menu as the pointer rests on it, as a submenu,
  until the pointer moves to another part: the players, under their
  groups' titles with a checkmark on yours (type to search, accented
  letters and input methods too; ↑ and ↓ move through them and Return
  chooses the one highlighted, or, while you search, the first left; the
  menu stays open as the card follows the new player), or the ignored apps,
  each with its switch. Escape or a click elsewhere closes it, and it
  follows Reduce Transparency and Increase Contrast, as menus do. Its
  section titles are those of macOS's own menus: smaller, semibold and
  grey. As in macOS's menus, ↑ and ↓ move through every control in order,
  scrolling ones included, whatever your keyboard navigation setting, and
  Return or Space presses it; → and ← open and close a side window, or
  change a slider; a key with nothing to do doesn't beep. The control the
  keys or the pointer are on shows a tint of your accent color, the
  players' rows too, and with keyboard navigation on, Tab reaches each
  control too. A click anywhere on the card turns Auto-Pause on or off.
- **Remove several apps at once.** In Settings → Sound Sources, ⌘-click
  or ⇧-click selects several apps, as in macOS's lists, and Remove takes
  them all off the list, as does Remove from List when you right-click one
  of them. Apps turned off are asked about once, by name when it's one.
- **Ignore several apps at once.** Ignore Another App… picks several apps
  in one go, in Settings → Sound Sources and now in the menu too, under
  the ignored apps; one alert names any it can't ignore. Ignored Apps is
  always in the menu, saying None until you ignore one, and what ignoring
  does.
- **The menu is more compact.** Less space around its titles, rows and
  lines, and smaller switches: it shows as much in less height. Every
  row's icon and text line up down the menu. A part's title, Detection's
  and Fades', shows or hides its other settings.
- **Smoother menu.** A part folds by fading its settings out before the
  rows under it move up; a side window stays open while the pointer heads
  toward it; → opens it on its first row, or lights that row when the
  pointer opened it; ← and → move along the durations and the buttons; the
  card's tint shows better over its glass.
- **Settings takes the arrow keys and the pointer as the menu does.** ↑
  and ↓ move through the page, ← and → along a row of tiles; elsewhere ←
  goes to the sidebar, where ↑ and ↓ show each page, and → comes back;
  Return or Space presses, ← and → change a slider or a choice. The row
  the keys or the pointer are on shows a tint of your accent color, and so
  does the one Tab reaches, which then takes Return, Space, ← and → itself.
- **Options that don't apply are greyed out, never hidden**, in Settings
  and in the menu: the fade lengths while fades are off, the silence
  threshold in AntiDot mode, AntiDot mode's ways of detecting while it's
  off, and what happens when an update is found while automatic checks
  are off. A switch that can't be changed shows off, whatever it was set
  to (Fade playback for a player AutoHush can't fade, Level the volume in
  AntiDot mode), and comes back as it was once it can. In the menu, a
  line under it says why ("TIDAL can’t be faded.").
- **The menu shows when more is below.** Taller than the screen, its last
  rows fade out over a small arrow until you scroll to the end (the arrow
  alone on macOS 14 and 15), and so do the players in their window beside
  it. It opens with nothing focused, even with keyboard navigation on.
- **Settings is at least 650 points tall**, so its sidebar shows About
  whole, and a long player name takes two lines on its tile instead of
  being cut.
- **Without Audio Recording, a chat tone no longer pauses your player.**
  With AntiDot mode off and Audio Recording not allowed, AutoHush judges
  apps as AntiDot mode does, and now waits as long as it does too: 3
  seconds for sound without video, 2 for an app that tells macOS nothing.
- **An update that couldn't be swapped in goes to the Trash.** The new
  version's copy, prepared for the swap, stayed in a hidden folder; the
  next try prepares a new one.
- **Settings' Apps page is now Sound Sources.** It lists every app heard
  playing sound, each switched to pause your player or be ignored.
- **AutoHush runs on macOS 14.4 and later,** not only macOS 15: every
  feature works there. An update that needs a newer macOS than your Mac's
  isn't installed, and says so.
- **Deleting your chosen Safari web app opens the window to choose
  another,** as removing an app you added does, instead of only saying
  that none is chosen.
- **Every pause and play is checked.** After pausing or playing your
  player, AutoHush reads its state for up to 3 seconds; one that didn't
  take is made once more, and if the player still didn't follow, the menu
  says it didn't respond, rather than AutoHush taking it as paused. Safari
  web apps already checked theirs.
- **Every update choice works with notifications off.** **Notify me** and
  **Download it and notify me** could only be chosen with notifications
  on, and turning them off moved the choice to **Install it
  automatically** and turned automatic checks off. Now nothing changes:
  the menu bar icon shows when an update is found, and Settings → Updates
  says notifications are off, with a button to turn them on.
- **Learning a web app asks you to play something.** Its first step said
  to play a song; it now says "Play something in" the web app, since a
  podcast or a video does just as well.
- **"Learn Controls…" and "Learn Again…"** now end with an ellipsis, as
  buttons that open a window do.
- **The step that asks for a permission is the step to do now.** While the
  permission is missing, it shows as the current step, so it's clear what
  comes first.
- **Suggested web apps say "Click to add" in the menu too.** The menu
  marked them "Not installed", like a missing app; it now says what their
  tiles in Settings and the welcome window say.
- **Settings → General says "None chosen"** while no media player is
  chosen, where it showed "AutoHush".
- **The menu's Updates button says "Checking…".** The menu stays open
  while AutoHush checks, then closes for the alert with the result, also
  when a check was already under way. When AutoHush's version is unknown,
  so it can't check, the alert says so.
- **Status lines use contractions,** as the rest of AutoHush does:
  "Spotify isn't running", "isn't responding", "isn't installed".
- **Clearer words.** With no other app making sound, Diagnostics says "No
  other app is playing sound right now.", and "Starting…" until it knows
  your player's state, rather than "Working normally"; the permission is
  called "Audio Recording" there, as in System Settings; and Settings →
  Updates says "AutoHush's version is unknown." rather than "the app's";
  the card's Retry button says "Try Again", as everywhere one tries again.
- **A missing permission is said once.** The menu's card says "Needs
  Automation access" (or Accessibility), with **Allow…** under it, instead
  of asking again in a row under the media player.
- **A smaller download.** The app ships without its debugging symbols:
  less than half the size.
- **A closed player no longer reads as a problem.** Started before it (at
  login, say), the card says "Spotify isn't running" in grey, the menu bar
  icon is as with no music, and Diagnostics says it's working: AutoHush
  starts on once the player opens.
- **AntiDot mode keeps its way.** Turned off and on again, it uses the way
  you chose last (**Open audio streams only**, say).
- **Shorter texts.** The 30 longest say the same in fewer words, in every
  language: Settings' Detection and Sound Sources, Add an App's steps and
  check, adding and learning web apps, and choosing a player.
- **Settings: Behavior and Detection.** When your player pauses and
  resumes, the fades and the volume are on one page, **Behavior**, in four
  cards (Pausing, Resuming, Fades, Volume), each with its own Restore
  Defaults; **Detection** keeps AntiDot mode and the silence threshold.
  The menu's settings follow, every switch on one line under **Settings**,
  by section (Pausing, Resuming, Fades, Volume, Modes), the rest unfolding
  under it, and so does Diagnostics, whose Behavior section shows the fade lengths and Level the
  volume's limits too. The Settings window can be 600 pt tall again.
- **The menu's folding title has a bigger chevron, in the middle of
  its line,** as big as the one on rows that open a side window, and both
  are in the accent color, easier to see.
- **What Add an App's check asks of you is blue.** Start it playing, pause
  it with its own Pause, allow Accessibility: the panel's request is in the
  accent color, so it stands apart from the orange warning that clicks and
  keys are blocked. Player Check's panel does the same.

### Added

- **Pause on disconnect** (Settings → Behavior, under Pausing, and the
  menu; off by default): when the headphones or another output your player
  plays through are unplugged or go out of range, it pauses at once,
  without a fade, instead of moving to the speakers, and stays paused
  until you play it. Choosing another output yourself doesn't count.
  Some players already do this themselves.
- **Resume playback** (Settings → Behavior, under Resuming, and the
  menu; on by default): turned off, AutoHush only pauses your player, and
  it stays paused until you play it. What only matters when resuming is
  greyed out then: Resume playback after, the fade-in, Level the volume
  and Stay paused after calls.
- **Hebrew, Malay and Thai.** AutoHush speaks 38 languages, every one
  macOS comes in; in Hebrew, as in Arabic, it reads right to left.
- **Pause for the microphone** (Settings → Behavior, under Pausing, and
  the menu; off by default): an app that turns on its microphone pauses your
  player after a second, before it plays any sound, as a call that starts
  muted or in a waiting room does. The card says "Paused — zoom.us is
  using the microphone" until it makes a sound, and your player resumes
  once no app uses the microphone. AutoHush only reads whether an app's
  microphone is on, which needs no permission, so it works in AntiDot mode
  too.
- **More settings in the menu.** Under Ignored Apps and a **Settings**
  title, every switch on one line, under Settings' card titles (Pausing,
  Resuming, Fades, Volume, Modes) with a line between them, its symbol in
  the accent color while it's on. Click **Settings** to unfold the
  timings, the fade lengths, Level the volume's limits, AntiDot mode's ways
  and the silence threshold. Folded at first, it stays as you left it
  while AutoHush runs. In the menu, a click anywhere on a row with a
  switch (a setting, an app) turns it on or off, not only on the switch.
- **Level the volume** (Settings → Behavior, under Volume, off by
  default). When the apps your player was paused for were quieter than it
  (by 2 dB or more: **Only when quieter by**, 1 to 10 dB), it resumes with
  the Mac's volume lowered to match (10 dB at most: **Lower by at most**,
  2 to 20 dB; the menu's Behavior unfolds both too), until the next pause,
  when the volume goes back up as it fades out. Calls don't count, and a volume
  you change meanwhile stays yours. It needs an output with a volume
  control, and isn't available in AntiDot mode.
- **Stay paused after calls** (Settings → Behavior, under Resuming, off by
  default): your player isn't resumed when a call (an app using the
  microphone) came while it was paused.
- **Recently Played in the menu.** Under Playing Now, the apps that
  played in the last 30 minutes (the last four), each with its switch, so
  one that stopped before you could switch it off is still there. Both
  list the apps while your player isn't open too, with Auto-Pause on.
- **QuickTime Player is a supported player.** Choose it among the
  Supported Apps: AutoHush pauses every movie or recording it plays, and
  plays again only those it paused, through its AppleScript (macOS asks for
  Automation the first time), fading them out and back in as Apple Music.
- **Add any app that plays as your media player.** **Add an App…**, under
  the new **Other Apps** among the players (in the menu, Settings → General
  and the welcome window), checks how AutoHush can pause and play an app it
  doesn't support itself, then makes it your player. Choose the app from a
  list (or any app on your disk with **Other App…**), allow what the check
  needs, play something in it, and AutoHush tries every way it finds: its
  AppleScript, its playback menu, its page's Play/Pause button (for apps
  built with Electron, Chromium or Flutter too, such as Deezer's app) and
  its row in the menu bar's Now Playing panel, with its window in view,
  covered, on another desktop, covered there, in full screen, minimized and
  hidden. A window says first what the check does: for about 3 minutes it
  moves the app's window, blocks the mouse and keyboard and dims the
  screen, except a small panel with its progress and **Stop** (or Escape).
  The app is muted meanwhile: on its own with Audio Recording outside
  AntiDot mode, else with the Mac's sound, as the window and the check's
  step say. Everything is put back as it was, and a player AutoHush paused
  stays paused until the check ends (**Paused while a check runs**). Once
  it has run, **Change…** asks before forgetting what it found. You then
  choose how AutoHush pauses and plays it among the ways that worked (the
  recommended one is chosen unless you pick another), and the app is listed
  under Other Apps, marked **Checked by you**. The Now Playing panel works
  with Now Playing hidden in the menu bar too: AutoHush shows it for the
  moment of a press, then puts your setting back (unless you changed it
  meanwhile), even after a quit mid-press; if it can't, the check and the
  menu say where to show it, with a button that opens it, and **Check
  Again** checks once you have. An app whose row there never shows whether
  it plays (Qobuz) is paused and played through it all the same, judged by
  half a second of its sound just before each press (so not in AntiDot
  mode). The **×** on its tile in Settings → General or the welcome window
  (also with the keyboard's focus there), a right-click on the tile, or its
  row with **⌥ Option** held in the menu removes it, after asking; removing
  your current player opens the window to choose another.
- **An app no way pauses can be muted instead.** When Add an App finds
  no way to pause an app, **Mute It Instead** makes it your player all the
  same: AutoHush mutes it while other apps play and lifts the mute when they
  stop. The menu says it's muted, with **Unmute**; pausing it and playing it
  again yourself unmutes it too. It needs Audio Recording, so AntiDot
  mode doesn't offer it (the step offers **Turn Off AntiDot Mode**): such
  an app is dimmed there, and while it's your player the AntiDot mode
  switch is off.
- **An app that must be opened with an option says so.** An app built with
  Electron is pressed while its window is covered or on another desktop
  only when opened with an option: Add an App asks before reopening it so,
  and while it's your player and runs without it, the menu says it needs
  reopening, with a **Reopen** button. Choosing it asks first, and **Always
  reopen … this way** reopens it so from then on, without asking.
- **Shortcuts actions for Auto-Pause.** The Shortcuts app offers three:
  **Set Auto-Pause** turns it **On** or **Off**, or switches it with
  **Toggle** (Off lasts until it's turned on again); **Turn Off Auto-Pause
  For** turns it off for one of the menu's durations, 5 Minutes to 24
  Hours, after which it comes back on by itself; **Get Auto-Pause** tells
  whether it's on now. They act on the running AutoHush, so the menu shows
  the change at once; if AutoHush isn't running, macOS opens it in the
  background first.
- **Two ready-made shortcuts,** "Turn off Auto-Pause in AutoHush" and "Turn
  on Auto-Pause in AutoHush", work in Shortcuts, Spotlight and Siri with
  nothing to set up.
- **A Focus filter.** A Focus can turn Auto-Pause on or off while it's on:
  in System Settings → Focus, choose the Focus, then **Add Filter…** under
  Focus Filters and **AutoHush**. When the Focus ends, Auto-Pause goes back
  to how it was, unless you changed it meanwhile.
- **More of the Mac's keyboard shortcuts.** ⌘M minimizes the welcome, Add a
  Web App and learning windows, as it does Settings. Return presses the
  main button of the step to do now (It's Playing, It's Paused, Add to
  Dock, Try Again). Edit → Find… (⌘F) opens Settings → Sound Sources'
  search while it lists apps, and puts the cursor in the welcome window's
  player search when it has one and in Add an App's list of apps; elsewhere
  it's dimmed. In Settings → Sound Sources, Tab reaches the apps' rows
  (with keyboard navigation on) and Space selects one, so Remove works from
  the keyboard too.
- **The menu bar icon shows when an update waits.** A small disc with a
  down arrow sits in the icon's corner, in the room around it, from when
  AutoHush finds an update until it's installed. VoiceOver adds "update
  available" to the icon's label.
- **A window with AutoHush's logs.** **Show Logs…**, at the foot of
  Settings → Diagnostics, opens what AutoHush logged (each pause and resume
  of your player, and why, with the apps that played; every change to its
  settings; each update check, download and install) since it last opened
  (**This Launch**) or in the **Last 24 Hours**, every entry or **Problems
  Only**, with a search (Edit → Find… puts the cursor in it). New entries
  show as they're logged, and the list follows them while **Follow new
  entries** is on. **Copy Logs** and **Save…** take what's shown, to send
  with a bug report. AutoHush now keeps its log itself, on your Mac only
  (`~/Library/Logs/AutoHush/AutoHush.log`), for the last 24 hours, private
  details left out; macOS's own log gets its lines only while someone
  streams them live (`log stream --level debug`), and keeps none.

### Fixed

- **The welcome window's Back, then Continue on the same player, goes on
  again.** It did nothing until you picked another player.
- **Launch at login's error goes once the login item is fixed** in System
  Settings; it stayed under the switch.
- **Add an App says when it's stopping.** Stop in the window, or Escape,
  now shows "Stopping: putting everything back…" as the check's panel
  does, and an app that quit and was moved or deleted offers Change…
  instead of opening it again over and over. Opening a quit app again
  keeps the steps before it ticked.
- **Cancelling Add a Web App leaves nothing behind.** The Safari tab it
  opened closes, and a web app Safari made all the same (Add clicked just
  before) is quit and moved to the Trash. A web app you had already is
  never touched.
- **Add an App no longer fails its check over and over** when
  Accessibility changed in a way macOS didn't tell AutoHush about: step 2
  says so and offers Reopen AutoHush.
- **Alerts no longer open over one another.** One that comes while
  another alert or a panel is open waits until it closes.
- **What failed now says so.** Reopen AutoHush, the card's Reopen and
  Unmute show an alert when they don't work, and a suggested web app
  clicked while another is being added asks before stopping that add.
- **Ignoring your own media player says what it does:** it's ignored once
  you choose another player.
- **Delete removes,** as in macOS's lists: the apps selected in Settings →
  Sound Sources, and an added app's tile reached with the arrow keys
  (whose × now shows). In the menu's players, Space chooses the
  highlighted one until you type in the search.
- **Settings says why something is greyed out:** a note names the switch
  that's off. Diagnostics offers Choose…, Learn Controls… or Allow…
  beside a problem it can fix.
- **Settings opens on the desktop you're on.** Closed on one desktop and
  opened again from another, it took you back to the first.
- **A player's error message no longer reaches the log or Copy Report.**
  Some apps' messages name the document that was playing; only the
  error's number is kept now.
- **An ignored app installed later shows its icon** without reopening
  AutoHush.
- **Settings keeps its size and place on macOS 15.** It opened at its
  first size and place at every launch.
- **After an update, a paused player no longer comes back too early in
  AntiDot mode.** The new copy resumed it after 2 seconds, before AntiDot
  mode counts sound without video as playing (3 seconds), so the music
  faded in, then out again. The same went for switching back to a player
  whose pause AutoHush held.
- **A web app that can't be pressed is muted instead.** When pressing its
  Play/Pause failed outright, it went on playing; now it's muted until it
  can be paused, as when a press doesn't take.
- **TIDAL and Apple Podcasts updated while AutoHush runs are still read
  right.** AutoHush kept their old version's words for Play and Pause
  until it was restarted.
- **Check for Updates always answers.** Clicked just as an automatic
  check came back, it showed nothing. And of two update notices waiting
  for notifications to be allowed, only the newer one shows.
- **Add a Web App takes an address with another address in it.** Typed
  without https://, `deezer.com/?redirect=https://…` was refused.
- **The volume sound of display apps no longer pauses your player.**
  BetterDisplay, MonitorControl and Lunar play it themselves, so AutoHush
  counted them as playing. It now ignores each the first time it runs
  (and again after **Reset List…**), listed under Ignored Apps, where a
  click stops ignoring it.
- **Open audio streams only ignores notification sounds.** An app's own
  short sound (a chat tone) kept its audio open long enough to pause your
  player. Now any app's audio must stay open 2 seconds first.
- **The purple dot stays off while an app keeps its sound on in
  silence.** Some players (Qobuz) keep their sound on while paused, so
  AutoHush measured them, and macOS showed its purple dot, for as long as
  your player played. Now an app silent for 10 seconds isn't measured
  until it opens its sound again or tells macOS it plays. One that keeps
  telling macOS it plays, as in a call, stays measured, so what follows
  a quiet moment is heard.
- **A web app whose site swaps its Play button for a new Pause one is
  resumed.** YouTube Music does that as it plays (seen on macOS 14.4):
  AutoHush kept reading the button that was gone, called the resume
  failed, and took the music playing for yours. It now finds the button
  again.
- **Short release notes get a small box.** The update window's notes box
  stayed 100 points tall for a line or two; now it's as tall as they need,
  from 48 points up to 180.
- **No AutoHush window goes full screen.** The green button could make
  Settings fill the screen, in a space of its own; now it zooms the
  window instead, and no other AutoHush window goes full screen either.
- **VLC with nothing loaded counted as resumed.** Asked to play while
  stopped, VLC did nothing, yet the menu said "Playing" for a moment. Now
  AutoHush knows it has nothing to play, as with TIDAL and Apple Podcasts.
- **A web app's window on another desktop could go unfound.** AutoHush
  reaches windows on other desktops by trying the app's element numbers,
  only the first thousand. An app that makes its window again later can
  give it a higher number, and then AutoHush couldn't read its page there.
  When no window is among the first thousand but the app has one out of
  sight, it now looks further.
- **"Allowed" was hard to read in the welcome window in light mode.** The
  word was in green; now only its check is, as in Settings.
- **A web app looked just like the app of the same name.** Spotify's app
  and a Spotify web app showed the same name and icon, told apart only by
  their section. A web app's icon now carries Safari's, wherever it shows.
- **VoiceOver said "degraded" or "failed".** While something needs you, the
  menu bar icon now says what the menu's status line does ("AutoHush:
  Spotify isn't running"), and a web app named like an app now reads as a
  Safari web app where you choose your player.
- **VoiceOver said nothing while a window waited for a permission.** When
  Accessibility is missing, the Add a Web App and learning windows now
  announce why they wait (the line they show), when they open and when
  they lock.
- **Report an Issue opened an empty issue.** Settings → About's button now
  opens the bug report form, which asks for what helps fix it: the
  version, macOS, your player and Diagnostics' report.
- **Apostrophes were mixed.** AutoHush's text used both straight and curly
  apostrophes; it now uses curly ones throughout, in every language, and
  the welcome window says “Not needed” beside “Allowed”.
- **A line under the menu's card in light mode.** On macOS 26 and later,
  the card's shadow was cut off in a straight line where its row of the
  menu ends. The card is now of clear glass, which casts no shadow.
- **A pause kept for a player you left came back too fast.** When you
  chose another player while AutoHush held yours paused, that player
  played again once the other apps stopped, but it was back at full volume
  in a fraction of a second. It now fades back in as any resume does.
- **AntiDot mode could leave the purple recording indicator on.** A pause
  AutoHush held on the player you chose before kept its audio taps after
  AntiDot mode was turned on, and with them the purple indicator. It now
  follows the detection method, as your chosen player does.
- **A disabled blue button was hard to read in light mode.** Disabled, it
  loses most of its blue, and its white text could barely be seen; its
  text is now grey, as on the other disabled buttons.
- **Add a Web App could stop without a word.** When macOS listed a web app
  just made a little late, the window stopped there. It now looks for the
  new web app again for a few seconds, with "Learn its controls" still the
  step to do; if it's still not found, it says it was added but can't be
  found yet, and takes it by itself once macOS lists it. A player you pick
  in the menu meanwhile is kept.
- **An open update alert held AutoHush up.** While an alert about updates
  was open (up to date, couldn't check, available, couldn't install), the
  menu and Settings stopped updating, and AutoHush heard that you played
  or paused your player only once it closed. The alerts no longer hold
  anything up.
- **Quitting with an alert open skipped the clean-up.** When another
  AutoHush opened, or an update installed, while the running one showed an
  alert, it was stopped without setting your player's volume back or
  handing over a pause it held. It now closes the alert and quits as
  usual.
- **VoiceOver:**
  - the timing sliders in Detection and Fades say what they set, and their
    value, and each row is read once;
  - while Auto-Pause is off, the menu bar icon says so, as the menu's
    status line does ("AutoHush: Auto-Pause is off until 15:30");
  - section headings, and the menu's "Turn off for" and "Playing Now", are
    headings;
  - Add a Web App says why it couldn't take an address, and moves
    VoiceOver to the step to do as its checklist moves on, so it's read,
    also on coming back to it from Safari or the web app (it read a step
    done before);
  - a step's warning is said when it shows (AutoHush can't hear the web
    app, nothing changed, the minute ran out…), and the card's line after
    Try Again; a step that asks for a permission reads its words, not only
    where it stands;
  - an untested web app says "Untested" in the menu;
  - Diagnostics' headings say whether their part is expanded or
    collapsed, and "Copied" is said after Copy Report;
  - symbols beside their text, such as the menu toolbar's, are no longer
    read on their own;
  - a switch is one stop, its name and state, with what it does as its
    hint (the menu, Playing Now, Settings), and the menu is "AutoHush";
  - a checklist's next step is announced at high priority, so the focus
    moving to a window that opens with it cuts it off less often (Add a Web
    App, the learning window).
- **The learning window could show the previous player's permission.** Right
  after a web app was added, it could ask for a moment to allow the
  previous player's Automation; it now waits until the web app's own
  permission is read.
- **Add a Web App takes http:// sites.** An address starting with http://,
  or an https:// site that sends you on to http://, always said the site
  didn't answer; AutoHush now checks that such a site answers.
- **A busy app no longer holds AutoHush up for seconds.** Reading a
  player's menu (TIDAL, Apple Podcasts), a web app's page or Safari's Add
  to Dock gives up within a second, not macOS's six.
- **An update whose disk tool hangs gives up after 2 minutes,** instead of
  blocking every install until AutoHush is reopened.
- **Japanese uses full-width punctuation throughout.**

## [0.12.1] — 2026-10-11

### Fixed

- **Music another app paused as it started didn't come back.** VLC, for
  one, pauses Spotify and Apple Music itself when it starts playing, before
  AutoHush pauses them, so AutoHush found them paused and left them alone
  once VLC stopped. AutoHush now resumes a pause like that as its own, when
  your player stopped as the other app's sound began (within a second). One
  you made before, or a while after, stays yours.

## [0.12.0] — 2026-10-10

### Changed

- **SoundCloud is a tested web app:** it's listed with Spotify, YouTube
  Music, Amazon Music and Deezer, suggested until you add it, and no longer
  marked Untested.
- **Adding Amazon Music asks for your account's country.** Amazon Music has
  its own site in some countries, and you can sign in only on your
  account's: Add a Web App still opens the one for your Mac's region, and a
  new row under the address lets you choose another country. Ireland now
  gets the United Kingdom's site, as Irish accounts use.

### Fixed

- **Learning a web app's controls could pause another app for a moment.**
  AutoHush pauses the web app with the keyboard's Play/Pause key, which
  macOS sends to its "Now Playing" app: the one that started playing last.
  When that's another app (one that started after the web app, say),
  AutoHush no longer presses the key: it asks you to pause the web app
  yourself right away.

## [0.11.3] — 2026-10-10

### Fixed

- **The learning window marked the step to do now with a grey circle,**
  while Add a Web App, showing the same steps, used a blue arrow: both use
  the arrow now.
- **In Arabic, that arrow pointed right,** away from its step, in a window
  that reads right to left: it points forward now, as the text runs.

## [0.11.2] — 2026-10-10

### Fixed

- **Settings → Apps' buttons didn't fit the narrowest window** in Czech,
  German, Greek, Hungarian, Slovenian and Ukrainian on macOS 26 and later,
  whose buttons are wider: in Ukrainian the page spread past the window.
  Those translations are shorter now.
- **On macOS 15, a lighter band ran under Settings' page name.** The page
  now runs up to the top, as on later versions.

## [0.11.1] — 2026-10-10

### Fixed

- **Return in the welcome window's search did nothing when two players
  shared a name,** as the Spotify app and the suggested Spotify web app
  do. It now picks the app, or, without it, the web app.
- **A player paused for another app stayed paused when you chose a
  different player meanwhile.** Choosing one ended the pause AutoHush was
  holding without resuming it. The player you left now plays again once
  the other apps stop, as it would have, unless you played or quit it
  yourself, and even if AutoHush is reopened meanwhile; choose it again and
  AutoHush takes the pause back.
- **Learn Controls didn't open the web app.** With it closed, It's Playing
  could only say AutoHush couldn't see its page. Now the web app opens with
  the learning window, as after adding it.
- **Ignore Another App… did nothing for an app that doesn't identify
  itself** as Mac apps do. An alert now says why it can't be ignored.
- **Learn Controls opened its window over Add a Web App,** in the same
  corner, while you typed an address. Add a Web App now closes first.

## [0.11.0] — 2026-10-10

### Changed

- **Settings has a sidebar, like System Settings.** Its pages are General,
  Apps, Detection, Fades, Diagnostics, Updates and About; the sidebar also
  shows AutoHush's version and a link to support it. The window no longer
  changes height from tab to tab: you resize it, and it opens where and as
  big as you left it.
- **Settings → General shows your media player** with what it's doing,
  whether AutoHush may control it and whether it fades, and Auto-Pause
  under it. Every player is a tile under it, three a row: click one to
  choose it. The welcome window shows the same tiles, and scrolls past five
  rows of them.
- **AutoHush is in the Dock while one of its windows is open.**
- **The menu's players come under "Supported Apps"**, as in Settings, then
  the Safari web apps under their own heading.
- **Learning a web app's controls happens in its window only.** The menu
  and Settings no longer show the steps. Instead, a **Controls** row in the
  menu's card and in Settings says whether they're learned, with **Learn
  Controls** (or **Learn Again** once learned): a new learning window that
  starts over, closing one still open. **Learn Controls Again…** is gone
  from the menu's players.
- **Learn Again keeps what AutoHush learned until you click It's Playing.**
  Until then the web app is still paused and resumed as before, so a click
  by mistake costs nothing: closing the window, or Later, keeps it.
- **The Mac's standard menus and keyboard shortcuts.** While one of its
  windows is open, AutoHush has the usual menu bar: ⌘V pastes a web
  address, ⌘W closes the window, ⌘Q quits and ⌘, opens Settings. Return
  presses a window's main button, or, in the welcome window's search, picks
  the player it narrowed down to; Escape presses Cancel. AutoHush still
  adds no shortcuts of its own.
- **The welcome, Add a Web App and learning windows look like Settings.**
  Their title sits in the title bar, as a Settings page's name; under it,
  the icon and what the window is for, then headed cards, and the buttons
  in a bar along the foot. The welcome window keeps one width for both its
  pages, and its permissions show on squares in your accent color.
- **AntiDot mode is on the Detection page**, with the timings. While it's on,
  the silence threshold, which only measuring uses, is hidden. **Updates**
  has a page of its own.
- **Restore Defaults sets back only what its page shows:** Detection's
  timings (not the silence threshold while AntiDot mode hides it), or the
  fades.
- **Media, not just music.** AutoHush pauses music, podcasts and videos, and
  now says so: you choose your *media player*, the switch is just
  **Auto-Pause**, and the timings and fades talk about *playback*.
- **Liquid Glass on macOS 26 and later.** The menu's card, Settings' cards
  and AutoHush's buttons are glass, and macOS draws its own controls in
  AutoHush with it too. On macOS 15 AutoHush looks as it always has.

### Fixed

- **AutoHush didn't open on Intel Macs.** It was built for Apple silicon
  only; it now runs on both.
- **AntiDot mode could show the purple dot.** With "Open audio streams
  only", a web app that wouldn't pause (during an ad) was still muted, and
  listened to first, through an audio tap. AntiDot mode now never taps, as
  it promises.
- **A fade-out called off at the wrong moment came back up fully,** then
  faded out again, when another app started just then. It now fades out
  again from where it was.
- **AutoHush's windows fell behind other apps' after a desktop switch.**
  Going to another desktop and back brought the app you'd used before in
  front of Settings or the welcome window. Now AutoHush's window stays in
  front.
- **The first It's Playing after opening a web app didn't take.** It said
  AutoHush couldn't see the web app's page, and a second click worked:
  Safari prepares a page for AutoHush only when it's first asked, and
  answers that first question with nothing. Now AutoHush asks again.

## [0.10.0] — 2026-10-09

### Fixed

- **The menu showed some errors in English.** When the music player answered
  a start with an error, the status line showed the technical message. Now
  it says "Can't control TIDAL right now" in your language, and an ⓘ after
  it tells why, in words.
- **A pause the music player refused went unnoticed.** The card kept saying
  "Playing" while the other app played. Now it says "Couldn't pause —
  Safari is playing", with the same ⓘ, until the other app stops.
- **Music paused just as the Mac went to sleep could come back after
  waking.** When another app started playing as the Mac fell asleep, the
  pause finished after it, and the music was resumed once awake. Now it
  stays paused, as after any sleep.
- **SoundCloud could learn a song's Play button instead of the player's.**
  Its player bar says "Play current", and the songs' own buttons, some
  scrolled out of sight, just "Play". Learning now prefers the button in
  sight that sits with the player's other controls.
- **A web app just added could be reported as not installed** while macOS
  hadn't caught up with it yet.
- Smaller fixes: adding a web app no longer holds AutoHush up while Safari is
  slow to answer, and the learning steps can no longer go back to an
  earlier step.

### Changed

- **You name the web app yourself.** Add to Dock opens Safari's Add to Dock
  window and leaves it to you: change the name if you like, then click Add.
  If you cancel it, Add to Dock opens it again.
- **The Add a Web App and learning windows stay in sight.** They float above
  other apps, in the top-right corner of the screen, while Safari and the
  web app come in front.
- **Learning a web app's controls takes one click.** Once the song plays and
  you click It's Playing, AutoHush pauses the web app itself with the
  keyboard's Play/Pause key, learns which button changed, and plays it
  again. If that doesn't take, the step says so, with Try Again and Pause It
  Manually, which lets you pause it yourself, as before. The minute you have
  for that now stands out.
- **Settings → Diagnostics** shows the music player's last error, and for
  TIDAL and Apple Podcasts whether AutoHush could read their own words for
  Play and Pause.

## [0.9.0] — 2026-10-09

### Fixed

- **Adding a suggested web app from the welcome window left two windows
  asking for the same permission.** Now the Add a Web App window closes once
  the web app is added, the welcome window asks for what it needs, and Done
  opens the window that learns its controls.

### Changed

- **Settings → Apps: click an app, then Remove.** Removing one app was only
  in its right-click menu. Now a click selects it, and **Remove**, under the
  list, takes it off. Removing an app you turned off asks first, since it
  then pauses your music again.

## [0.8.6] — 2026-10-09

### Fixed

- **It's Playing did nothing when AutoHush couldn't read the web app's
  page.** With the web app closed, without a window, or with a window macOS
  restored at login (it can show its buttons without their names), the
  click did nothing, or It's Paused then always said no button changed. Now
  the step says AutoHush can't see the page, and to open its window, or
  close it and open it again.
- **The Add a Web App window offered It's Playing before Accessibility was
  allowed.** Its learning steps now wait for the permission, with the same
  button to allow it as the learning window.
- **Adding a web app left its Safari tab open** when it was the window's
  only tab (Safari wasn't open before), or after answering the site's
  question. The tab is now closed, or its window when it's the only tab
  there.
- **Add a Web App could take another website for the one you typed** when
  their addresses began the same way and ended in short parts
  (music.amazon.bad.co for music.amazon.com). Now only another country's
  ending (es, co.uk, com.br) or a region's or city's (cat, berlin) counts as
  the same service's site.

## [0.8.5] — 2026-10-08

### Fixed

- **Learning a web app could take the wrong button.** AutoHush guessed
  when a web app played and paused from its sound, so with an ad first or a
  player bar that came late it could learn the playing song's own button,
  which stops working at the next song. Now you tell it: play a song, click
  **It's Playing**, pause it, click **It's Paused**, and the button that
  changed is learned. You have a minute between the two clicks (the step
  counts down), and a click AutoHush can't take says why. The buttons show
  wherever the steps do: the learning window, the Add a Web App window, the
  menu and Settings.
- **A web app added from a cookie page couldn't play.** On a Mac with no
  YouTube cookies in Safari (in Europe), YouTube shows its cookie page
  first, and AutoHush added that page: a web app called "Before you
  continue", with Google's icon, that sends the music to Safari. Now an
  **Answer the site in Safari** step waits until the site itself shows, and
  AutoHush adds it only once you click **Add to Dock**, after answering
  anything the site asks.
- **A fresh YouTube Music window made AutoHush learn its button again.**
  Such a window shows its player bar only once something plays, so after a
  minute AutoHush took the button for gone and asked you to play and pause
  it once more. The button now counts as missing only while the web app
  plays.

## [0.8.4] — 2026-10-08

### Fixed

- **A web app's button learned wrong stayed wrong.** AutoHush learned a web
  app's Play/Pause button again only when it went missing, so one learned
  the wrong way round (0.8.2 could, with an ad before the song) kept
  AutoHush pausing or resuming it at the wrong times. **Learn Controls
  Again…**, under the players in the menu and in Settings' player pop-up,
  or **Learn Again** in Settings → General, now forgets the button and asks
  you to play and pause the web app once more.

## [0.8.3] — 2026-10-08

### Fixed

- **Learning a web app's button could swap its words.** With an ad before
  the song, pausing right as the song itself began could make AutoHush
  learn YouTube Music's Play/Pause button with "Play" and "Pause" the wrong
  way round, so it read the music's state backwards. The words now come
  from the pause itself: the button's last change before the sound went
  off. A moment of silence the music comes back from by itself (a stall
  after the ad) no longer counts as the pause either.
- **A pause handed over at a restart could resume the wrong player.** When
  AutoHush quits while holding the music paused (an update, a reopen), the
  next AutoHush resumes it once the other apps stop. If the music player
  was changed in between, it resumed the newly chosen one, which wasn't
  paused. The handover now names the player, and only that one is resumed.

## [0.8.2] — 2026-10-07

### Fixed

- **The welcome window can't get lost anymore.** Opened while another app
  was in front (as after System Settings' **Open Anyway**), it could end up
  behind that app's windows, or on another desktop when that app took you
  there, and AutoHush has no Dock icon to bring it back. It now opens in
  front, on the desktop you're on, and opening AutoHush's menu brings it
  there again while it's open. It's also centered: it grew from the middle
  of the screen, so its bottom, Continue included, could be off the screen.
  And it's never taller than the screen: with web apps added, the list of
  players could make it taller than a 13-inch MacBook's; the list now
  scrolls instead. The learning, Add a Web App and Settings windows come
  forward the same way.
- **Learning works on a fresh YouTube Music window.** Such a window shows
  its player bar only once something plays, already saying "Pause"; with
  an ad first, the bar turns to "Pause" only when the song itself begins.
  AutoHush missed the bar's button then, and learned the song's own button
  instead, which stops working once another song plays. Both now count, so
  the bar's button is learned.

## [0.8.1] — 2026-10-07

### Fixed

- **A missing permission is asked for where it's needed, and waited for.**
  After you choose your player, the welcome window lists the permissions
  it needs, each with a button: **Open Spotify** (macOS asks for Automation
  only while the player is open), **Allow…**, which shows macOS's own
  prompt or the right place in System Settings, or **Use AntiDot Mode
  Instead**, which needs no audio permission. **Done** unlocks once
  everything's allowed; each line ticks by itself.
  - The window that learns a web app asks for Accessibility first, and its
    steps unlock once it's allowed. Before, it asked you to play the web
    app while AutoHush couldn't watch it yet, so the steps didn't tick
    until you chose the player again.
  - Add a Web App checks Accessibility as it opens; Continue waits for it.
  - Settings → General shows what's missing under the player and under
    AntiDot mode, with the same buttons, and says when macOS waits for you
    to allow AutoHush in Login Items.
  - The menu's permission row asks macOS first when it hasn't asked yet
    (it opened System Settings, which lists AutoHush only once asked), and
    with audio recording missing, a second row offers AntiDot mode.

## [0.8.0] — 2026-10-07

### Added

- **Safari web apps can be your music player.** Any website you add to the
  Dock from Safari (File → Add to Dock), such as YouTube Music, Amazon Music
  or Spotify's web player, is offered under **Safari Web Apps** in the menu,
  Settings and the welcome window. They're marked **Experimental**: every
  website works differently, so a web app may not pause or resume as
  expected, as the heading and the windows that add and learn one say.
  - AutoHush presses the site's own Play/Pause button, so the site stays in
    step. It learns which button that is: when you choose a web app, a
    window asks you to play something in it, then pause it, and closes once
    it has seen both. A tip under each step says how: log in first if the
    site asks, let the music itself play for 5 to 10 seconds (ads don't
    count), then wait for the tick. The same steps show in the menu and in
    Settings until then. It presses nothing before it has learned.
  - Spotify, YouTube Music, Amazon Music and Deezer have been tested: their
    web apps are offered first, under the site's name. Any other web app
    comes after them, marked **Untested**, its page title without the
    slogan after " | " or a dash.
  - It works with the window visible, minimized or on another Space, and
    with more than one window: it follows the one that plays. It needs the
    Accessibility permission, and pauses without fading.
  - When a site won't pause, AutoHush mutes the web app instead: during an
    ad whose button is disabled, or still reads "Play" as on YouTube Music,
    or when a press doesn't take. As soon as the site can be paused (the ad
    is over and the music plays), AutoHush pauses it and unmutes it, so the
    music goes on from there afterwards. A web app that pauses is never
    muted, and none is muted in AntiDot mode.
  - If a site changes so that its button can't be found for a minute,
    AutoHush asks to learn it again, and keeps both layouts.
  - Settings → Diagnostics shows whether the button has been learned and
    whether windows on other Spaces can be reached.
- **Add a Web App…** makes a website your music player from its address:
  in the menu's players, Settings (the player pop-up's last item) and the
  welcome window. Paste the address; AutoHush checks that the site
  answers, adds it to the Dock with Safari's own Add to Dock, chooses it,
  opens it and learns its controls, all in one window. **Cancel** stops it
  before anything is added; once added, the Safari tab it opened is closed.
  - The tested sites are offered with a download symbol until you add them:
    choosing one opens the window with its address filled in.
- **Fades can be turned off** with a switch in Settings → Advanced, without
  moving their sliders to 0: the music then pauses and resumes at once. The
  sliders show only while it's on, and Diagnostics says "Off".

### Fixed

- **A paused app no longer counts as playing just because its sound is
  still open,** while your music isn't playing. AutoHush only measures how
  loud apps are while it matters, and otherwise counted any open sound as
  playing: VLC, for one, keeps its sound open about a minute after you pause
  it. Now an app that tells macOS when it plays (VLC does) counts as paused
  once it stops telling, as in AntiDot mode.
- **Each Safari web app is told apart.** Their sound was all put down to
  one "Web App", so Settings → Apps showed a single entry for them; each
  now shows under its own name.
- **Music AutoHush paused stays paused after the Mac sleeps,** as music
  players keep it after a sleep. Other apps' sound stops as the Mac falls
  asleep, and AutoHush took that for them ending: it tried to resume the
  music while the Mac slept, which a web app's page couldn't follow, and
  the music didn't come back. Now nothing is paused or resumed while the
  Mac sleeps.
- **A resume that doesn't take is tried again,** twice, a second apart,
  as when the player doesn't answer.
- **A permission taken away while AutoHush runs is noticed.** If you
  turned off its Automation or Accessibility access in System Settings,
  AutoHush stopped pausing your music without a word, its menu still
  saying "Not playing". Now it checks again when another app starts
  playing or you open the menu, asks for the permission as it does at
  launch, and carries on by itself once you allow it again.
- **After you allow audio recording, the menu offers Reopen AutoHush.**
  macOS applies that permission only once AutoHush is opened again; until
  then the menu kept asking for it, as if you hadn't allowed it.
- **Command-line players pause the music too.** Sound from a program run
  in Terminal, such as afplay, mpv or ffplay, was never counted, since it
  has no app of its own. It now counts as the app that started it, e.g.
  Terminal, and can be ignored like any app.

---

## [0.7.0] — 2026-10-06

### Added

- **Twenty-one more languages, 35 in all.** Every European language macOS
  is translated into: Dutch, Swedish, Danish, Norwegian, Finnish, Polish,
  Czech, Slovak, Hungarian, Romanian, Croatian, Slovenian, Greek and
  Ukrainian. And the most spoken others: Russian, Turkish, Arabic (right to
  left), Hindi, Indonesian, Vietnamese, and Traditional Chinese for Hong
  Kong (also used in Macau and for Cantonese). Each uses macOS's own words
  for its settings and has the plural forms its grammar needs. Like most of
  the others, they were translated automatically.
- **Apple Podcasts and VLC** can be your music player, besides Spotify,
  Apple Music and TIDAL.
  - **Apple Podcasts** is controlled like TIDAL: AutoHush presses Play/Pause
    in its Controls menu, which needs the Accessibility permission, and it
    pauses and resumes without fading.
  - **VLC** is scripted like Spotify and Apple Music (macOS asks once for
    permission to control it), and fades.
  - Both are watched about once a second, since neither announces when you
    play or pause it.
- **Settings → Apps can be sorted** by Last Played (the default, the most
  recent first), Name or On/Off, and the arrow beside **Sort by** reverses
  the order. AutoHush remembers the choice.
- **A search over the music players**, in the menu's player list, beside
  Settings' pop-up and in the welcome window. It only appears once there
  are eight players or more, so not yet.
- **Settings → Apps has a search**: the magnifier beside **Sort by** opens
  a field that finds apps by name, ignoring case and accents. The ✕ closes
  it, and it's closed again each time Settings opens.

### Changed

- **A more consistent look and wording.** The "Sort by" pop-up looks like
  the music player's. Settings → Apps and Diagnostics share one bar at the
  bottom, with a line above it only while the list scrolls under it. A
  failure to change the login item shows as a warning, like the other
  warnings, not in red. Auto-Pause is spelled the same everywhere, the card
  asks to "Allow" access as the menu item under it does, "Playing Now" is a
  heading like the others, and tooltips read in sentence case.
- **The music players are offered the most used first**: Spotify, Apple
  Music, VLC, Apple Podcasts, then TIDAL. Those that aren't on your Mac come
  last, in the menu, Settings and the welcome window.
- **Settings → Apps grows with its list**, up to the height of Advanced,
  so more apps show before it scrolls. The heading and the buttons stay in
  place while the list scrolls.
- The code shared by TIDAL and Apple Podcasts lives in `MenuPlayers`, and
  players that announce nothing share one observer. TIDAL works as before;
  it notices being quit at its next check, within a second.

## [0.6.3] — 2026-10-06

### Fixed

- **AntiDot mode now pauses the music for Safari.** Safari only says it's
  playing a video, and does it differently while the video is hidden. Once
  AntiDot mode had seen that, it took every visible Safari video, and any
  sound without video, for paused, so the music kept playing. It now knows
  how Safari and other apps built on WebKit tell macOS they play: the music
  pauses for their videos and comes back about 2 s after you pause one,
  instead of about 9.5 s. Sound without video still pauses the music, even
  when it starts right after you pause a video. Apps are learned again
  after updating.

### Changed

- **AntiDot mode ignores notification sounds from Chrome and similar
  apps**: sound without video must now last at least 3 s before the music
  pauses (videos still pause it after 0.5 s). These apps say they're
  playing for about 2.5 s after even a short sound, which paused the music
  for each message. Settings and Diagnostics show the new timing.
- The README compares the two modes with measured times.

## [0.6.2] — 2026-10-05

### Changed

- **Diagnostics shows more**: how AutoHush is doing at the top, then the
  apps with sound, the music player (its version, its state and whether it
  can fade), the detection and its timings, each permission with whether
  it's allowed, AutoHush's own settings, and the Mac. Headings stand out
  from the content, each part folds away to a one-line summary, the tab
  scrolls, and Copy Report includes all of it.
- **Settings opens on General** every time, instead of on the tab it was
  left on.
- **About is a tab in Settings**, instead of a separate panel: AutoHush's
  version, what it does and the players it works with, links to GitHub,
  the release notes and a new issue, and a link to support AutoHush. The
  menu's **About** button opens it.
- **Spanish and Catalan** reviewed by a native speaker, including the text
  added in 0.4.0 to 0.6.1. The permissions now read "acceso a Accesibilidad"
  and "acceso a Automatización" ("accés a Accessibilitat", "accés a
  Automatització"), plus two smaller Catalan fixes.

## [0.6.1] — 2026-10-05

### Changed

- **Easier to read in light mode**: descriptions, labels and warnings are
  darker, cards have an outline, and switches that are off show their
  track. Dark mode is unchanged.

## [0.6.0] — 2026-10-05

### Added

- **Settings → Diagnostics**: what AutoHush sees right now, kept up to date
  while the tab shows: every app with its sound on, with its icon, how
  AutoHush judges it and why, then its own settings. **Copy Report** puts
  it on the clipboard. It replaces the Diagnostics alert; ⌥-clicking
  Settings in the menu opens it.

### Changed

- **A redesigned menu**, laid out like Control Center:
  - **A card at the top** with your music player's icon and name, what's
    happening ("Paused — Safari is playing"), and the **Auto-Pause** switch.
  - **Music player** is on the card: click it to unfold the players.
  - **Turn off for** offers each duration as a button, so pausing AutoHush
    takes one click.
  - **Playing now** gives each app a switch for whether it pauses your
    music, instead of a submenu.
  - **Settings, Updates, About and Quit** are buttons at the bottom.
  - **Retry** is on the card, only when the player didn't answer or
    reported an error, and the menu stays open to show how it went.
    AutoHush also tries again by itself then, less and less often (up to
    once a minute).
- **Settings looks like the menu**: each group of settings sits in a card,
  with the same switches and buttons, and each app in the Apps tab has its
  icon and a switch. The choice of what happens when an update is found,
  and AntiDot mode's choice of detection, are rows of buttons. The welcome
  window lists the music players as rows in a card, the chosen one checked.
- **Players that aren't installed** show a likeness of their icon, drawn
  in your Mac's icon style (default or dark), instead of a blank app icon.
- **Bigger text** in the menu, Settings and the welcome window: one step
  above the system's sizes, so descriptions and labels read easily. The
  menu is a little wider to match.
- **No keyboard shortcuts**: ⌘, ⌘Q, ⌘R and ⌥⌘, are gone from the menu, and
  Return no longer presses a button in AutoHush's windows and alerts.

### Fixed

- In light mode, the "Notifications are off" note in Settings no longer
  disappears when it blinks.
- TIDAL's words for Play and Pause are read from the TIDAL that's running,
  not from another copy on the Mac, such as the disk image it came from.

## [0.5.1] — 2026-10-05

### Fixed

- **AutoHush notices when your music player is uninstalled while it runs**,
  and says so at once instead of after a restart. It starts again by itself
  when the player is put back.
- **Only players in an Applications folder count as installed**:
  /Applications, your own ~/Applications or /System/Applications. A copy on
  the disk image it came from, or anywhere else, no longer does.

## [0.5.0] — 2026-10-05

### Added

- **TIDAL support**: choose TIDAL under Music Player. TIDAL can't be
  scripted, so AutoHush pauses and resumes it by pressing Play/Pause in its
  Playback menu, which needs the Accessibility permission. TIDAL's volume
  can't be read, so it pauses and resumes without fading, and the fade
  settings are dimmed while it's the player.

### Changed

- **AutoHush starts by itself once you grant a permission** it needs to
  control your music player, instead of waiting for you to choose Retry.
- **Settings → Advanced is grouped** like General: Detection (when another
  app counts as playing or stopped, and the silence threshold) and Fades.
  **Treat an app as stopped after** is now **Resume music after**, worded
  like **Pause music after**.

## [0.4.0] — 2026-10-05

### Added

- **Apple Music support**: AutoHush can now pause and resume Apple Music
  (the Music app) instead of Spotify, with the same fades.
- **Choose your music player**: in the menu's new **Music Player** submenu,
  or in Settings → General. A player that isn't on your Mac is shown
  dimmed. The first time AutoHush opens, a small window asks which one to
  use; if you're updating, AutoHush keeps controlling Spotify. The player
  you don't choose counts like any other app: its sound pauses your music,
  unless you ignore it.

### Changed

- **Settings → General is tidier**: it's grouped into Music, Privacy and
  Updates, with each setting's description under it. **Check Now** shows
  what the last check found and when it ran, and the choice of what
  happens when an update is found is hidden while automatic checks are
  off.
- macOS's permission prompt now says AutoHush controls "your music
  player".

### Fixed

- The Settings window now resizes as soon as a switch shows or hides
  options. Before, it kept its old size until the next click.

## [0.3.11] — 2026-10-04

### Changed

- **Lighter while your music plays**: with no other app playing, AutoHush
  now checks for one once a second instead of four times (a new app is
  still noticed at once), and it redraws its menu only when something
  changed.
- **Update checks leave nothing on disk**: no network cache or cookies are
  kept for them.

### Fixed

- In Settings → General, clicking between or beside the update choices no
  longer makes the "Notifications are off" note blink.
- Two copies of AutoHush opened at the same moment no longer both quit:
  only copies opened earlier are asked to quit.

## [0.3.10] — 2026-10-04

### Fixed

- **After you reset AutoHush's notifications in System Settings** (Reset
  Notifications…), AutoHush asks for permission again: at once while its
  Settings window is open, otherwise within the hour. Before, it didn't
  notice until it was opened again.

## [0.3.9] — 2026-10-04

### Changed

- **AutoHush asks for permission to send notifications when it first
  starts**, along with its other permissions, instead of with its first
  news about an update.
- **While notifications are off, the update choices that rely on them are
  unavailable**: Notify me and Download it and notify me show dimmed, and
  clicking one makes the "Notifications are off" note blink. If one of them
  was chosen, AutoHush switches to Install it automatically and turns
  automatic checks off, so nothing is installed without you. Settings
  follows changes to the notification setting while it's open.

### Fixed

- **Only one AutoHush runs at a time**: opening another copy (another
  version, a second install) quits the one already running, instead of both
  pausing and resuming your music. A pause the old one was holding is taken
  over, as after an update.
- Quitting AutoHush with `kill` or from the system now restores the volume
  and hands over a pause, like quitting from its menu.

## [0.3.8] — 2026-10-04

### Added

- **Notifications about updates**: AutoHush now tells you when a new
  version is available, downloaded, or installed ("AutoHush was updated to
  0.3.8"), and when an automatic install fails. It asks for permission the
  first time it has news.
- **Choose what happens when an update is found** (Settings → General):
  **Notify me**, **Download it and notify me**, or **Install it
  automatically** (the default, as before). A downloaded update is kept for
  at most 7 days, is replaced when a newer version comes out, and is deleted
  once installed or no longer wanted. Automatic downloads wait while Low Data
  Mode is on.
- **The update window shows what's new**, and says which version you're
  running and which one is available or downloaded. Its button tells you
  whether it will **Download and Install** or just **Install and Relaunch**.

### Changed

- Once an update is found, **Check for Updates…** in the menu becomes
  **Install AutoHush 0.3.8…**, which opens the update window. It replaces
  the separate "Update Available" item.
- If you had turned off "Install updates automatically", your choice is now
  **Notify me**.

## [0.3.7] — 2026-10-04

### Changed

- **Buy Me a Coffee** has left the menu: it's now a line in **About
  AutoHush** and at the bottom of **Settings → General**, "Would you like to
  support me?", with the link.

## [0.3.6] — 2026-10-04

### Added

- **Buy Me a Coffee** in the menu opens AutoHush's Buy Me a Coffee page, if
  you'd like to support it.

## [0.3.5] — 2026-10-04

### Changed

- **Updates keep working on future macOS versions**: macOS 27 deprecates
  the `hdiutil` commands AutoHush used to open a downloaded update. It now
  opens it with `diskutil image`, which macOS recommends instead, and falls
  back to `hdiutil` on macOS 15, which doesn't have it.

## [0.3.4] — 2026-10-04

### Changed

- **Installing with Homebrew takes one command**:
  `brew install --cask hfustercabre/tap/autohush`. The cask moved from this
  repository to its own tap,
  [hfustercabre/homebrew-tap](https://github.com/hfustercabre/homebrew-tap),
  which Homebrew adds by itself. Copies installed with the earlier two-line
  command keep updating themselves as before.

## [0.3.3] — 2026-10-04

### Fixed

- **Updating no longer leaves your music paused**: if you chose **Install
  and Relaunch** while AutoHush had your music paused for another app, the
  new version didn't know that pause was its own, so your music stayed
  paused. Now AutoHush notes the pause as it quits to update, and the new
  version takes it over. Your music comes back when the other app stops,
  or within a couple of seconds if nothing is playing any more. Automatic
  updates still wait until AutoHush isn't holding your music paused.

## [0.3.2] — 2026-10-04

### Fixed

- **Restarting after an update**: AutoHush installed the new version but
  then failed to restart. The old version stayed running, unresponsive,
  until it was force-quit, and only then did the new one open. The cause
  was its quit: it had to wait for work that couldn't run until the quit
  itself finished. AutoHush now quits from the main run loop, and the
  one-second safety limit on quitting is a timer that always fires.
  0.3.0 and 0.3.1 still have the problem when they install the next
  version: force-quit AutoHush once afterwards (or log out), and the new
  version opens.

## [0.3.1] — 2026-10-04

### Changed

- **One setting for when the music comes back**: Settings → Advanced no
  longer has **Resume music after**. It only added a fixed wait after
  **Treat an app as stopped after**, which already decides when the music
  resumes, and it was too short for any sound to call the resume off. The
  music now resumes as soon as the last app counts as stopped: 2 s of
  silence by default, 0.2 s sooner than before. A value you had set for
  it is no longer used.
- **Treat an app as stopped after** is now at least 1 second. Below that,
  the music came back in every short pause between tracks or videos;
  shorter values you had set become 1 second.

## [0.3.0] — 2026-10-04

### Added

- **Updates itself**: when the daily check finds a new version, AutoHush
  downloads it from GitHub, installs it and restarts. It waits for a moment
  when it isn't holding your music paused and none of its windows or menus
  are open.
  - **Checks first:** the download must match GitHub's SHA-256 checksum, and
    the app inside must be the announced version, signed with the same
    certificate as the copy you have. That is the check macOS uses to keep
    AutoHush's permissions, so nothing else can be installed this way.
  - **To turn it off:** Settings → General → **Install updates
    automatically**. The menu's **Update Available** then offers **Install
    and Relaunch**.
  - **When it can't:** AutoHush can't update itself from a folder it can't
    write to, and Settings says so.
  - **Earlier copies:** versions up to 0.2.0 still need one update by hand.
- The Homebrew cask now declares that AutoHush updates itself
  (`auto_updates`), so `brew upgrade` leaves it to AutoHush.

## [0.2.0] — 2026-10-04

### Changed

- **Lighter on the battery**: AutoHush now wakes the Mac about once a
  second when idle instead of about 30 times, and uses half the CPU or less
  (measured: 0.18 % idle, 0.26 % with the music playing, 0.35 % while
  measuring another app; Energy Impact 0.2–0.4). Its once-a-second check
  only asks the processes with audio running, instead of every audio
  process on the Mac.
- **Turn Off For** now offers 5, 15 and 30 minutes, 1 hour and 24 hours.
  24 hours replaces Until Tomorrow, which ended at 8:00 the next day: up to
  31 hours when chosen after midnight.
- **Eleven languages**: AutoHush now speaks English, Spanish (Spain and
  Latin America), Catalan, German, French (France and Canada), Italian,
  Portuguese (Brazil and Portugal), Japanese, Korean and Chinese (Simplified
  and Traditional), following your Mac's language: it uses the first of your
  preferred languages that it has, and English otherwise. Every text it
  shows (the menu, Settings, alerts, Diagnostics, VoiceOver labels and the
  permission prompts) comes from String Catalogs in
  `Resources/Localization/`. Each build adds new text from the code to the
  catalog by itself, as Xcode does, and the engine now hands Diagnostics
  plain facts that the app words.
- **A redesigned installer**: the disk image window now uses AutoHush's
  colours and mark, the mounted disk shows the app's icon, and the window
  leaves room for Finder's tab and path bars, so the first-launch note is
  never cut off. The volume's hidden files stay out of sight even when Finder
  shows hidden files.
- **An app icon**: the menu bar's sound bars in purple, on a background that
  follows your Mac's appearance (light, dark, clear or tinted on macOS 26 and
  later). Made in Icon Composer and compiled into the app; macOS 15 gets a
  flat version.
- **A menu bar icon of its own**: sound bars cut out of a rounded square,
  replacing eight unrelated system symbols. Every state uses the same tile:
  the bars play, become a dot and a pause sign when AutoHush pauses your
  music, drop to three dots when nothing plays, point away when the music
  plays on another device, show hollow while starting, and make room for "!"
  when something needs your attention. Drawn in code, so it stays sharp at any
  size.

- **Modular project structure**, following Apple's sample apps (Food Truck,
  Backyard Birds) and popular open-source Mac apps (AeroSpace, Ice, Stats):
  - `AutoHushKit`: the engine (audio detection, playback decisions, fades,
    the `MusicPlayer` interface, permissions, configuration, storage). It has
    no user interface and knows no player by name; the compiler keeps it
    from depending on the app or a player.
  - `AutoHushApp`: the app, grouped by feature (MenuBar, Settings, Updates,
    Diagnostics, About), with `Main/` wiring them to the engine. Update
    checks, the Diagnostics text and the About panel moved out of
    `AppDelegate` (`UpdateController`, `DiagnosticsReport`, `AboutPanel`).
  - `AutoHush`: a one-file executable that only starts the app.
  - `SpotifySupport`: everything Spotify-specific; each new player gets its
    own `<App>Support` module, listed in `AutoHushPlayers`. Player modules
    and their tests live in `PlayersSupport/` folders.
  - `AutoHushKit/PrivateAPI`: the only place calling undocumented macOS
    functions (TCC, `responsibility_get_pid_responsible_for_pid`).
  - `AutoHushKit/Permissions`: what each permission is for and where it is
    granted; the menu's warning is now the missing `Permission`.
  - Types shared between modules use `package` access. Tests are split per
    module, with shared fakes in `AutoHushTestSupport`. `AutoHushError` is
    now `MusicPlayerError`.
- **`measure-volume-curve` is a package tool** (`swift run
  measure-volume-curve`, in `Tools/`) that uses the engine's tap meter
  (which now also reports the average level) and the supported players,
  replacing `Scripts/measure-volume-curve.swift`.
- The engine no longer uses AppKit: opening System Settings moved to the app.
- **Simpler code**, with no change in behaviour:
  - `AudioMonitor` hands AntiDot mode's judging to `PlaybackSignals` and
    what Diagnostics shows to `ActiveAudioReport`.
  - Menu and Settings text for the engine's states and choices lives in the
    app, with one row per state for its icon, label and status line.
  - Long functions are split into named steps (the menu, the measuring
    tool), repeated code is shared (process caches, Spotify commands,
    the auto-pause display), and every type has a doc comment.
  - Repetitive tests are parameterized.
  - Unused code is gone: the menu's "monitoring" look and "until Thursday"
    snooze text (never shown, yet translated into every language),
    options nothing used (opening Settings on a given tab, a custom status
    bar, a second check that audio output is running), and test helpers
    copied between files (fixed dates, the fake GitHub answer).
- Less duplicated code: the timing defaults are defined once (in
  `TimingSettings`), and each supported player is listed once.

### Fixed

- An app that stops while the music fades out now brings the music back up
  at once, without pausing it. Before, the pause always finished first (the
  fade held up every later event), then the music resumed. This showed with
  a fade-out at least as long as "Treat an app as stopped after".
- Turning auto-pause off no longer holds up player updates while the music
  fades back in.
- Music paused just as the other app stopped (after the fade-out, while the
  volume was being set back) stayed paused, and faded down. It now resumes.
- `measure-volume-curve` no longer crashes when the music goes silent during
  a measurement, and gives the player its volume and play state back when it
  stops early.
- Turning auto-pause back on (or a snooze ending) no longer pauses the music
  for a moment because of an app that only has its sound output open, such as
  a muted call or a paused video. While auto-pause is off nothing is
  measured, so such apps count as playing; AutoHush now measures them again
  before pausing, which takes about 2.5 s.
- A snooze that ends the next day no longer reads "until tomorrow 22:00"
  after midnight: the menu and Settings now say "until 22:00".
- Clicking Check Now twice, or checking while the automatic check runs, no
  longer asks GitHub twice and shows the answer twice.

### Security

- The update check only ever opens one of AutoHush's release pages on
  github.com: an answer pointing anywhere else (another site, a file, a
  network share, another app) is refused.

## [0.1.0] — 2026-10-03

The first release of AutoHush: a macOS menu bar app that pauses your music
while other apps play audio, and brings it back afterwards. It works with
Spotify and needs macOS 15 or later.

### Pausing and resuming

- **Automatic:** the music pauses when another app has been making sound for
  0.5 s, and resumes 0.2 s after every other app has been quiet for 2 s, so
  gaps between tracks or videos don't bounce it.
- **Fading:** the music fades out over 1 s before pausing and back in over 2 s
  after resuming, at a steady rate in decibels (a logarithmic fade) down to
  50 dB below your volume. Your volume is always left as it was, even when a
  fade is interrupted, the other app stops halfway, or AutoHush quits.
- **Respects you:** if you pause, play or quit the music player yourself while
  another app is playing, AutoHush takes that as your decision and won't
  resume it later. It only ever resumes music it paused.
- **Ignores the noise:** notification banner sounds, alert beeps and system
  sound effects (played by `systemsoundserverd` for every app) never pause the
  music, and neither do short sounds apps play themselves.
- **Knows where you're listening:** music playing on another device through
  Spotify Connect is left alone.
- **Reliable:** the player is asked for its live state right before every
  pause and resume; a resume is retried when the player doesn't answer in
  time, and the startup check is retried while a just-launched player isn't
  ready yet. AutoHush restarts monitoring by itself when the player opens.

### Detecting other apps' sound

- **Audio levels:** each app with its sound on is measured through a private
  CoreAudio process tap (peak level only, in memory, nothing recorded), so a
  paused video that keeps its sound switched on doesn't keep the music paused.
  Apps are grouped by the app that owns them (Chrome's helpers count as
  Google Chrome).
- **Purple recording dot kept to a minimum:** other apps are measured only
  while it can change a decision (auto-pause on, the music playing on this Mac
  or paused by AutoHush), and the music player itself is never measured.
- **System Audio Recording permission:** read and requested through TCC; when
  it's denied, AutoHush falls back to "any app with its sound on is playing"
  and the menu links to the right place in System Settings.
- **AntiDot mode** (Settings → General): never measures sound, so macOS never
  shows the purple dot. Apps are judged by what they tell macOS: an app that
  keeps the Mac awake for playback counts as playing, one seen doing that
  before but not now counts as paused, and the rest count while their sound
  is on. Alternatively, any app with its sound on can count as playing.

### Menu bar

- A status line ("Music paused — Google Chrome is playing"), the playing apps
  with their icons and a **Never Pause Music for …** option each, **Auto-Pause
  Music**, **Turn Off For** (15 minutes, 1 hour, until 8:00 tomorrow) and
  **Ignored Apps**.
- One actionable warning when a permission is missing, **Retry** after a
  failed start, and **Diagnostics…** (hold ⌥) listing every app with its sound
  on and how AutoHush judges it.
- **About AutoHush**, **Check for Updates…** and **Update Available** when a
  newer release exists.

### Settings

- **General:** launch at login, Auto-Pause Music, AntiDot mode and its
  detection choice, and update checks.
- **Apps:** every app that has played sound, each with a **Pauses Music**
  switch; **Ignore Another App…**, **Remove from List** and **Reset List…**.
- **Advanced:** how long an app must play before the music pauses, how long it
  must be quiet before it counts as stopped, the extra wait before resuming,
  the fade-out and fade-in times, and the silence threshold, with **Restore
  Defaults**. Changes apply immediately.

### Updates

- A daily check (optional) and a manual one against the latest GitHub release;
  only the release's tag and page are read. Homebrew installs are told to run
  `brew upgrade --cask autohush`.

### Distribution

- Signed with the self-signed "AutoHush Self-Signed" certificate and the
  hardened runtime, so permissions survive updates; not notarized by Apple.
- A DMG that opens as a drag-to-Applications window with a note on the
  one-time "Open Anyway" step, and a Homebrew cask (`autohush`) installed from
  this repository's tap, which removes the download quarantine.
- Scripts to create the signing certificate, build the app and DMG, prepare a
  release, and measure a music player's volume curve.

### For developers

- Music players sit behind one interface (`MusicPlayer`), so more can be
  added one at a time under `MusicPlayers/<App>/`; Spotify is the first.
- Swift 6 with strict concurrency; the test suite (Swift Testing) uses mock
  CoreAudio, level meter, power assertion and player implementations, so it
  never taps real audio or scripts a real player.
