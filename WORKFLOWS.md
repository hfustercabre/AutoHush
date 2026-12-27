# AutoHush Workflows

What AutoHush does, and what you can do with it, from launching it to quitting it, drawn as flowcharts. They follow the code; [README.md](README.md) says the same in words, and [DEVELOPMENT.md](DEVELOPMENT.md) how it’s built.

**Reading them:** a rounded box is where a path starts; a diamond, a question that picks the branch; a dashed purple box, a step that goes on in another chart below; orange, something that went wrong or needs you; green, where a path settles; a dotted line, something that happens sometimes, or at any time.

- [Overview](#overview)
- [First launch and setup](#first-launch-and-setup)
- [Monitoring: pausing and resuming](#monitoring-pausing-and-resuming)
- [Monitoring: what else changes it](#monitoring-what-else-changes-it)
- [The player’s states](#the-players-states)
- [Pauses AutoHush holds](#pauses-autohush-holds)
- [Safari web apps: adding one](#safari-web-apps-adding-one)
- [Safari web apps: learning and pausing](#safari-web-apps-learning-and-pausing)
- [Add an App: before the check](#add-an-app-before-the-check)
- [Add an App: the check and its result](#add-an-app-the-check-and-its-result)
- [An added app in use](#an-added-app-in-use)
- [Updates](#updates)
- [Problems: when the player can’t start](#problems-when-the-player-cant-start)
- [Problems: while it runs, and quitting](#problems-while-it-runs-and-quitting)

## Overview

```mermaid
flowchart TD
  L(["AutoHush opens: at login,<br/>from the Dock, for a Shortcuts<br/>action, or after an update"])
  O["Copies opened before it quit,<br/>handing over their pauses"]
  C{"A media player<br/>chosen?"}
  W["First launch and setup:<br/>the welcome window"]
  S["Start: may AutoHush<br/>control the player?"]
  P{"Installed, allowed,<br/>answering?"}
  R["Problems and recovery:<br/>the card says why,<br/>tried again by itself"]
  M["Monitoring and deciding:<br/>another app plays, the player<br/>fades out and pauses; it stops,<br/>the player fades back in"]
  ST["The player’s states"]
  MENU["The menu bar menu: the card<br/>and Auto-Pause, Change Player<br/>(the players beside it), Turn<br/>off for, the apps playing and<br/>played, Ignored Apps, the<br/>buttons (laid out in<br/>STYLE_GUIDE.md)"]
  CH["Choose another player:<br/>it’s started afresh"]
  WA["Add a Web App…:<br/>Safari web apps"]
  AA["Add an App…:<br/>the check"]
  AU["An added app in use"]
  AGAIN(["AutoHush opened again<br/>while it runs (Finder<br/>or Spotlight)"])
  SET["Settings, Everyday:<br/>Media Player (the players,<br/>a row to the player’s<br/>controls), Sound Sources<br/>(ignore, remove, reset; ⌘Z<br/>undoes a removal or a<br/>Restore Defaults), Behavior<br/>(the switches); Advanced:<br/>Fine-Tuning (the player’s<br/>main control, backup controls<br/>and Details…; timings, lengths,<br/>limits, detection), Diagnostics"]
  UP["Updates"]
  Q["Quit: volume back, mutes<br/>lifted, pauses handed over"]
  RL(["The new version opens:<br/>back to the top"])
  QX(["AutoHush closed"])

  L --> O --> C
  C -->|"no"| W --> S
  C -->|"yes"| S
  S --> P
  P -->|"no"| R
  R -.->|"fixed"| S
  P -->|"yes"| M
  M -.- ST
  M -->|"shown in, set from"| MENU
  MENU --> CH
  MENU --> WA
  MENU --> AA --> AU
  MENU --> SET
  AGAIN -->|"no window of its own<br/>showing: General, saying<br/>when the icon is hidden;<br/>one minimized comes back"| SET
  MENU --> UP
  MENU -->|"Quit"| Q
  UP -->|"install"| Q
  Q -->|"after an update"| RL
  Q -->|"otherwise"| QX

  class W,M,ST,WA,AA,AU,UP ref
  class R warn
  class QX done
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

From opening to quitting. The copy of AutoHush opened last is the one that runs: any copy opened before it quits first and hands over the pauses it held. Once a player is chosen and AutoHush may control it, monitoring runs until it quits, and the menu bar menu leads to everything else. The dashed boxes are charts of their own below.

## First launch and setup

```mermaid
flowchart TD
  A(["First launch:<br/>no media player chosen"])
  NT["Notifications asked once,<br/>for updates (optional)"]
  W["The welcome window:<br/>Choose Your Media Player<br/>(the likely player picked:<br/>playing, else open, else<br/>the only one installed)"]
  K{"Which tile?"}
  SUP["Supported Apps: Spotify,<br/>Apple Music, VLC, Apple<br/>Podcasts, TIDAL, QuickTime<br/>Player"]
  OTH["Other Apps: an app<br/>you added, Checked by you"]
  WEB["Safari Web Apps:<br/>the tested ones first,<br/>any other Untested"]
  ADDAPP["Add an App…"]
  ADDWEB["Add a Web App…<br/>(a tested site’s<br/>address filled in)"]
  CONT["Continue, Return or a<br/>double-click on the tile:<br/>it’s the media player"]
  PERM["Allow AutoHush to Work:<br/>only what this player needs"]
  CTRL{"How is it<br/>controlled?"}
  AUT["Automation: Spotify, Apple<br/>Music, VLC, QuickTime Player,<br/>an added app’s AppleScript.<br/>Open Spotify first, then<br/>macOS asks"]
  ACC["Accessibility: TIDAL,<br/>Apple Podcasts, web apps,<br/>added apps that are pressed.<br/>Allow… opens System Settings"]
  AUD{"Audio<br/>Recording"}
  ALW["Allow…: macOS asks (only<br/>then, never at launch),<br/>or System Settings,<br/>then Reopen AutoHush"]
  ANT["Use AntiDot Mode Instead:<br/>no audio permission,<br/>never the purple dot"]
  DONE["Done unlocks once<br/>every line ticks"]
  LRN{"A web app whose<br/>button isn’t learned?"}
  LW["The learning window"]
  RUN(["Monitoring starts"])
  LOG["Settings → General:<br/>Launch at login, Keep icon<br/>next to system icons"]
  BACK{"Chosen there:<br/>anything still missing?"}

  A --> W
  A -.-> NT
  W --> K
  K -->|"a supported app"| SUP --> CONT
  K -->|"an added app"| OTH --> CONT
  K -->|"a web app"| WEB --> CONT
  K -->|"Add… under Other Apps"| ADDAPP
  K -->|"a site to add, or Add…"| ADDWEB
  ADDAPP -->|"Use: it’s the<br/>media player"| BACK
  ADDWEB -->|"added: it’s the<br/>media player"| BACK
  BACK -->|"yes: the welcome window<br/>comes forward"| PERM
  BACK -->|"no: it closes,<br/>as with Done"| LRN
  CONT --> PERM
  PERM --> CTRL
  PERM --> AUD
  CTRL -->|"by AppleScript"| AUT
  CTRL -->|"by pressing"| ACC
  AUD -->|"allow it"| ALW
  AUD -->|"not for an app only muted"| ANT
  AUT --> DONE
  ACC --> DONE
  ALW --> DONE
  ANT --> DONE
  DONE --> LRN
  LRN -->|"yes"| LW --> RUN
  LRN -->|"no"| RUN
  RUN -.->|"optional"| LOG

  class ADDAPP,ADDWEB,LW ref
  class RUN done
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

The welcome window opens whenever no media player is chosen. Its first page lists the players as tiles (dimmed when not installed; a search from eight players on). After **Continue**, its second page asks only for what that player needs, each line ticking by itself, with **Back** to change the player. A web app still to learn opens the learning window once the welcome window is done. A player added from it with Add an App or Add a Web App is chosen there: the welcome window then closes by itself when nothing is missing, as Done does, or comes forward on Allow AutoHush to Work, above the app just opened, so only one window guides at a time. The welcome window and those windows take the arrow keys as Settings does: Space presses the lit control, Return always the main button (nothing while it’s dimmed), and a letter typed goes to the search, a tile lit or not (in Add a Web App, to the address).

## Monitoring: pausing and resuming

```mermaid
flowchart TD
  S(["Monitoring runs: which<br/>apps have their sound on"])
  F{"Another app?"}
  OWN["The player itself,<br/>system sounds, VoiceOver with<br/>Pause for VoiceOver off:<br/>never count"]
  IGN["An ignored app (display<br/>apps’ volume sound: ignored<br/>from their first run, and<br/>after Reset List…): listed<br/>under Playing Now, never pauses"]
  DM{"Detection"}
  NORM["Normal mode: its sound<br/>level, measured only while<br/>it matters (the purple dot);<br/>silent 10 s, not measured until<br/>its sound opens again or it<br/>tells macOS it plays (one that<br/>keeps saying so stays measured;<br/>listened to 0.5 s every 30 s<br/>while your player plays, and<br/>once before it resumes; never<br/>an app you ignore)"]
  ANTI["AntiDot mode: what it tells<br/>macOS (I’m playing), or any<br/>open sound (Any app with<br/>sound on); sound without<br/>video must play 3 s (any<br/>sound 2 s, with sound on)"]
  MIC["Pause for the microphone<br/>on: its microphone on<br/>for 1 s counts, sound or<br/>not (the card: “is using<br/>the microphone”)"]
  T{"Playing<br/>for 0.5 s?"}
  TONE["Too short: a notification<br/>or chat tone, ignored"]
  AP{"Auto-Pause on,<br/>the player playing<br/>on this Mac?"}
  LEFT["Left alone"]
  HEARD{"Heard? Its sound, measured<br/>with the other app’s (AntiDot<br/>mode: not asked)"}
  SILENT["Playing silently (a muted<br/>trailer): not paused; shown as<br/>not playing when only its open<br/>output said it plays"]
  START(["It starts, or is heard,<br/>while an app plays"])
  MUTED["Muted instead until the<br/>apps stop (the menu: Muted,<br/>the app: Mutes your player;<br/>Audio Recording, not in<br/>AntiDot mode)"]
  THEIRS["Yours: left playing,<br/>not resumed"]
  MUTEQ["Heard while it says it’s<br/>paused or stopped: muted;<br/>once silent, or the apps<br/>stop, only unmuted (never<br/>played)"]
  TOOK["It stopped just as the app<br/>started (VLC pauses others):<br/>counted as AutoHush’s pause"]
  FO["Fade out over 1 s, then<br/>pause; the volume set back<br/>while paused (no fade without<br/>a readable volume)"]
  BACK["The app stops during<br/>the fade-out: the music<br/>comes back up, not paused"]
  YOURS["You pause it during the<br/>fade-out: your volume set<br/>back, and it stays yours<br/>(never resumed)"]
  PC{"Did the<br/>pause take?"}
  FAIL["Not within 3 s, nor after a<br/>second press, nor by its backup<br/>controls (tried at once, when<br/>on): Couldn’t pause — Safari<br/>is playing, with ⓘ; it plays on"]
  PA["Paused by AutoHush"]
  Q{"Every app quiet<br/>for 2 s?"}
  MORE["More apps start or<br/>play on: it stays paused"]
  RES{"Resume playback<br/>on?"}
  QL{"An app that went quiet<br/>plays again? (listened to<br/>0.5 s, not in AntiDot mode)"}
  CHK{"Still paused as<br/>AutoHush left it?"}
  USER["Not resumed: you played,<br/>paused or quit it yourself,<br/>or it’s stopped (a mute of<br/>its own lifted)"]
  RETRY["No answer: tried twice<br/>more, a second apart"]
  CALL{"Stay paused after<br/>calls on, and a call<br/>came during the pause?"}
  STAY["Stays paused: you<br/>play it when ready"]
  LVL["Level the volume on, the apps<br/>quieter: the Mac’s volume<br/>lowered to match (10 dB at<br/>most, 2 dB at least, by<br/>default), once per pause,<br/>and never raised again"]
  FI(["Played and faded in<br/>over 2 s, to your volume"])

  S --> F
  F -->|"no"| OWN
  F -->|"ignored"| IGN
  F -->|"yes"| DM
  DM -->|"normal"| NORM --> T
  DM -->|"AntiDot mode"| ANTI --> T
  F -.->|"its microphone on"| MIC --> AP
  T -->|"no"| TONE
  T -->|"yes"| AP
  AP -->|"no"| LEFT
  AP -->|"it just stopped"| TOOK --> PA
  AP -.->|"no answer: asked again,<br/>three times at most,<br/>a second apart"| AP
  AP -->|"yes"| HEARD
  HEARD -->|"yes"| FO
  HEARD -->|"no"| SILENT
  AP -.->|"it says it’s paused or<br/>stopped, yet it’s heard,<br/>still a second later"| MUTEQ
  SILENT -.->|"heard, an app<br/>still playing"| HEARD
  HEARD -.->|"measured under half a<br/>second: asked again"| HEARD
  START -->|"a key or click in it<br/>within 3 s before"| THEIRS
  START -->|"by itself (an app counted<br/>only by its open sound, not<br/>measured yet: once it’s<br/>heard, 2.5 s later)"| HEARD
  FO -.->|"the app stops first"| BACK
  BACK -.->|"an app starts before<br/>it’s back up: from there,<br/>not measured again"| FO
  FO -.->|"you pause it"| YOURS
  FO --> PC
  PC -->|"no"| MUTED
  MUTED -->|"can’t be muted"| FAIL
  PC -->|"yes"| PA
  FAIL -.->|"the apps stop"| LEFT
  PA -.->|"heard, not just after you<br/>played it from silence: the<br/>pause didn’t take, or it<br/>started again (not one whose<br/>pause is a mute already)"| MUTED
  PA -.->|"heard again from silence<br/>within 3 s of a key or click<br/>in it (already in front, or<br/>its menu bar icon; no media<br/>keys; AntiDot mode: a play<br/>it reports, after one)"| THEIRS
  PA -.->|"AntiDot mode: said to<br/>play, no key or click in it<br/>just before: paused again"| PA
  MUTED -.->|"silent (it paused itself, or<br/>its pause took: tried every<br/>2 s, less often while it fails;<br/>the Now Playing panel once,<br/>for a backup panel only while<br/>its switch is on): paused,<br/>kept muted until it plays again"| PA
  MUTED -.->|"silent within 3 s of a<br/>key or click in it: your<br/>pause, unmuted"| USER
  MUTED -.->|"AntiDot mode turned on:<br/>paused, then unmuted"| PA
  MUTED -.->|"AntiDot mode or the Mac<br/>sleeping, and it refuses<br/>that pause: unmuted"| FAIL
  MUTED -.->|"Unmute (the card): heard,<br/>yours until the apps stop"| THEIRS
  MUTED -->|"the apps stop:<br/>unmuted"| LEFT
  MUTED -->|"the apps stop, Resume<br/>playback off, or a call with<br/>Stay paused after calls:<br/>paused, then unmuted"| STAY
  MUTED -.->|"kept so, and it refuses that<br/>pause: still Muted (Unmute in<br/>the card), never resumed, its<br/>pause tried every 2 s (less<br/>often while it fails; with no<br/>app playing, judged by what it<br/>says), until it pauses, you<br/>pause or quit it, or AntiDot<br/>mode pauses it: unmuted, yours"| USER
  MUTED -->|"the apps stop, found<br/>paused: unmuted first"| FI
  PA --> Q
  Q -->|"no"| MORE --> Q
  Q -->|"yes"| RES
  RES -->|"off"| STAY
  RES -->|"on"| QL
  QL -->|"yes: waits as long as<br/>an app takes to count"| Q
  QL -->|"no, or none"| CHK
  CHK -->|"no"| USER
  CHK -->|"no answer"| RETRY --> CHK
  RETRY -->|"still none"| NORES["Couldn’t resume: orange,<br/>with Try Again (asks again;<br/>also in Settings, and in<br/>its alert)"]
  CHK -->|"yes"| CALL
  CALL -->|"yes"| STAY
  CALL -->|"no"| FI
  CALL -.->|"no, and quieter apps"| LVL --> FI

  class FAIL,NORES warn
  class FI,USER,YOURS,STAY done
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

What happens each time another app plays. With several apps, the first one to play pauses the player and the last one to stop brings it back. The 0.5 s and 2 s, the fades, Pause for the microphone, Stay paused after calls and Level the volume (all off by default) and Resume playback (on by default) are Settings → Behavior’s, Pause for VoiceOver (on by default) Settings → Fine-Tuning’s; a call is an app using the microphone; TIDAL, Apple Podcasts, web apps and most added apps pause and play without fading. Each player is paused and played by its main control (its AppleScript, its menu, a web app’s button); with **Use backup controls** on (the default, Settings → Fine-Tuning, where another main control can be chosen too), a refused pause is muted while its backup controls are tried, and a refused play, or a pause that can’t be muted, goes down them at once ([An added app in use](#an-added-app-in-use) shows the order). A player on another device (Spotify Connect) is never paused.

## Monitoring: what else changes it

```mermaid
flowchart LR
  subgraph YOU["You"]
    direction TB
    E1["You pause, play or quit<br/>the player yourself"]
    E2["It plays on another device<br/>(Spotify Connect)"]
    E3["You choose another player<br/>while AutoHush holds one paused"]
  end
  subgraph AUTO["Auto-Pause"]
    direction TB
    E4["Auto-Pause off: the card<br/>(its switch, or a click on it),<br/>Set Auto-Pause in Shortcuts"]
    E5["Turn off for 5 minutes<br/>to 24 hours: the menu<br/>(time left shown),<br/>Shortcuts"]
    E6["A Focus with AutoHush’s<br/>filter starts or ends"]
  end
  subgraph MAC["The Mac and AutoHush"]
    direction TB
    E7["The Mac goes to sleep"]
    E8["The Mac wakes up"]
    E9["AutoHush quits holding a<br/>pause: an update, another<br/>copy, a reopen"]
    E10["Add an App’s check runs"]
    E11["The headphones or the output<br/>in use go away (Pause on<br/>disconnect on)"]
  end
  R1["Your choice stands: never<br/>resumed or overridden"]
  R2["Left alone: Playing<br/>on another device"]
  R3["A held pause: resumed when<br/>the apps stop, unless you play<br/>or quit it first; chosen again,<br/>it’s taken back as it was"]
  R4["What AutoHush paused comes<br/>back at once (stays paused<br/>with Resume playback off);<br/>nothing new is paused"]
  R5["Back on by itself: apps still<br/>playing pause the player once<br/>measured again"]
  R6["Auto-Pause follows the Focus,<br/>then goes back as it was,<br/>unless you changed it (during<br/>an earlier Focus too)"]
  R7["The pause is forgotten: the<br/>player stays paused after<br/>waking (muted instead: paused,<br/>then unmuted); nothing is<br/>paused or resumed while asleep"]
  R8["Apps playing pause<br/>the player as usual; the<br/>output gone meanwhile and<br/>not back (Pause on disconnect<br/>on): paused at once, and<br/>left paused"]
  R9["The hand-over: the next<br/>AutoHush, opened within<br/>a minute, takes it over<br/>as it was"]
  R10["Paused while a check runs:<br/>nothing is resumed until<br/>it ends"]
  R11["Paused at once, no fade, and<br/>left paused: a pause AutoHush<br/>held becomes yours (with<br/>Auto-Pause on); muted instead<br/>and refusing that pause,<br/>it stays muted, even once<br/>the apps stop, until it<br/>pauses or you pause or<br/>quit it (muted as it was heard<br/>while it said it’s paused:<br/>still heard after that pause,<br/>muted until it’s silent or<br/>the apps stop)"]

  E1 --> R1
  E2 --> R2
  E3 --> R3
  E4 --> R4
  E5 --> R4
  E5 -->|"when it ends"| R5
  E6 --> R6
  E7 --> R7
  E8 --> R8
  E9 --> R9
  E10 --> R10
  E11 --> R11
```

The events, besides other apps’ sound, that change what AutoHush does. Pause on disconnect (off by default) is Settings → Behavior’s. Shortcuts’ **Get Auto-Pause** only reads the switch, and **Set Auto-Pause** On also ends a Turn off for. A Shortcuts action works even when AutoHush isn’t running: macOS opens it. It doesn’t for a Focus: one that started or ended meanwhile is followed at the next launch.

## The player’s states

```mermaid
stateDiagram-v2
  state "Starting" as Unknown
  state "Playing on this Mac" as Playing
  state "On another device" as Elsewhere
  state "Playing silently" as Silent
  state "Not playing" as Idle
  state "Fading out" as FadingOut
  state "Paused by AutoHush" as PausedByUs
  state "Muted instead" as Muted
  state "Couldn’t pause" as Failed
  state "Fading in" as FadingIn

  [*] --> Unknown
  Unknown --> Playing : it plays
  Unknown --> Idle : it doesn’t
  Playing --> FadingOut : another app plays
  FadingOut --> PausedByUs : paused
  PausedByUs --> FadingIn : the apps stop
  FadingIn --> Playing : faded in
  FadingOut --> Muted : the pause fails (muted instead)
  FadingOut --> Failed : the pause fails, and it can’t be muted
  FadingOut --> Failed : the output goes away during it, and its pause doesn’t take while apps play
  FadingOut --> Playing : it stops first
  FadingOut --> Playing : another player chosen, or AutoHush quits (played again if its pause just took)
  FadingIn --> FadingOut : an app starts again
  Failed --> Playing : the apps stop
  Playing --> Muted : it won’t pause
  Muted --> PausedByUs : silent (it paused itself, or its pause took), kept muted
  Muted --> PausedByUs : AntiDot mode turned on (paused, then unmuted)
  Muted --> Failed : AntiDot mode turned on or the Mac sleeps, and it refuses that pause (unmuted)
  Muted --> Playing : Unmute (yours until the apps stop)
  Muted --> Playing : the apps stop (unmuted)
  Muted --> FadingIn : the apps stop, found paused
  Muted --> Idle : you pause or quit it, or it stays paused (Resume playback off, a call, the Mac sleeps, the output goes away)
  Muted --> Muted : it stays paused (Resume playback off, a call, the output goes away), and it refuses that pause (kept muted, even once the apps stop or the Mac sleeps, its pause still tried, until it pauses, you pause or quit it, or AntiDot mode pauses it, then yours; muted as it was heard while it said it’s paused: refused as the output goes away if still heard, unmuted once the apps stop)
  Playing --> Silent : not heard while an app plays
  Silent --> FadingOut : heard while an app plays, or AntiDot mode turned on
  Silent --> Playing : the apps stop (nothing measures it)
  Silent --> Idle : you pause or quit it
  Playing --> Elsewhere : another device
  Elsewhere --> Playing : back here
  Playing --> Idle : you pause or quit it
  Idle --> Playing : you play it
  Idle --> PausedByUs : the app paused it
  Idle --> FadingOut : it starts by itself while an app plays (one counted only by its open sound, once heard)
  PausedByUs --> Idle : you quit it, the Mac sleeps, found stopped
  PausedByUs --> Playing : you play it again
  PausedByUs --> PausedByUs : says it plays, not heard (the pause stands); AntiDot mode: no key or click in it just before (paused again)
  PausedByUs --> Muted : heard, not by you (the pause didn’t take, or it started again)

  class Failed warn
  class PausedByUs,Muted ref
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
```

The chosen player as the menu’s card and the menu bar icon show it. **Not playing** is a player paused by you, stopped or quit: AutoHush never plays it, but takes over a pause the starting app made itself (VLC). **Playing silently** is a player that says it plays but isn’t heard (a muted trailer, a silent preview): AutoHush measures its sound with the other app’s and pauses it the moment it’s heard; once the apps stop, nothing measures it, and it shows as playing; one that only has its output open (it reports no state, as Apple TV’s trailers) shows as **Not playing** instead. A player heard during AutoHush’s pause (the pause didn’t take, or it started again by itself) is **muted instead** until the apps stop (the playing app’s row says **Mutes your player**), unless it was silent and is heard again within 3 s of a key press or click in it: then it’s yours. Only input while it’s already in front counts, or a click in its menu bar icon or its menu, not the click or keys that bring it forward, nor media keys (while another app plays, macOS sends them to that app). In AntiDot mode, which hears nothing, any play it reports during the pause is yours. A pause the player refuses is a mute too. Muted, it’s listened to every second: silent (it paused itself), it’s AutoHush’s pause, kept muted until it plays again (the resume, or you); silent within 3 s of a key press or click in it, it’s your pause, unmuted and never resumed; still heard, its pause is pressed again every 2 s (less often while that fails, up to once a minute; another app starting changes neither) by a way that shows nothing (its AppleScript, the page’s button, its menu; with **Use backup controls** on, the default for every player but an app added before them or a web app not learned yet, its other controls in turn and the keyboard’s Play/Pause key once in each pause; never the Now Playing panel, but with backup controls, once in each pause, while **Use the Now Playing panel while muted** is on, and always once when it’s the main control). The Mac going to sleep, or AntiDot mode turned on, pauses it for real, then unmutes it (after AntiDot mode it’s still AutoHush’s pause). When the apps stop, it’s unmuted; with Resume playback off, or after a call with Stay paused after calls, it’s paused first and left paused (refusing that pause, it stays muted, as when the output goes away with Pause on disconnect, shown as **Muted** with Unmute and never resumed, even when other apps play and stop again or the Mac sleeps; its pause is still pressed every 2 s, less often while that fails, judged once no other app plays by what the player says, as nothing measures it then; once it pauses, or you pause or quit it, or AntiDot mode turned on pauses it, it’s yours, unmuted); found paused, it’s unmuted, then played and faded in; found stopped, it stays stopped. Your play changes nothing while it’s muted (it plays already), nor does any input once no other app plays, but for that kept mute. The player starting while an app plays is paused as at the app’s start, unless a key press or click in it came within 3 s before; when the app counts only by its open sound, not measured yet (nothing is while the player is idle), it’s paused only if that app is heard once measured, 2.5 s later. A “playing” report that isn’t heard changes nothing. **Muted instead** is also a web app during an ad whose button says Play, or one with its backups off during an ad it won’t pause, or an app added as Muted only (Unmute ends it too): those keep their own mute, which AutoHush doesn’t add to or retry. **The apps stop** means every other app quiet for 2 s, or Auto-Pause turned off.

## Pauses AutoHush holds

```mermaid
stateDiagram-v2
  direction LR
  state "Paused by AutoHush" as Ours
  state "Paused while a check runs" as Check
  state "Held pause" as Held
  state "Handed over" as Handed
  state "Resumed" as Resumed
  state "Yours, left as it is" as Yours

  [*] --> Ours : another app plays
  Ours --> Resumed : the apps stop
  Ours --> Check : a check starts
  Check --> Ours : it ends
  Ours --> Held : another player chosen
  Held --> Ours : chosen again
  Held --> Resumed : the apps stop
  Ours --> Handed : AutoHush quits
  Handed --> Ours : reopened within a minute
  Held --> Handed : AutoHush quits
  Handed --> Held : reopened within a minute (another player chosen)
  Handed --> Yours : later
  Ours --> Yours : you play or quit it, the Mac sleeps
  Held --> Yours : you play or quit it, the Mac sleeps
  Held --> Yours : muted, it refuses its pause (unmuted once no app plays)
  Resumed --> [*]
  Yours --> [*]

  class Ours,Check,Held,Handed ref
  class Resumed,Yours done
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

AutoHush only ever resumes a pause it holds, and it keeps holding one across a check, a change of player and a quit. A pause still under way as you choose another player or quit isn’t made: the player plays on, played again if its pause just took. A **held pause** is a player you left while AutoHush had it paused: its own monitoring runs on to end the pause. Muted, and refusing its pause, it’s unmuted and yours once no app plays (until then it stays muted, not heard over them): only the chosen player’s card shows a kept mute. Chosen again, or checked again and used, it’s taken back, a mute standing for it kept on until the new monitoring has it (a kept mute stays kept; its player found paused then, it’s yours; its pause still being pressed as the output went away, the new monitoring presses it again). Another player chosen before it has started, the pause is held again, as before. A permission taken away while AutoHush holds a pause keeps it the same way, taken back once it’s given back (a mute standing for it is lifted meanwhile, unless the permission is back at once), unless another player is chosen and starts first (then it stays paused, yours). A **hand-over** is written as AutoHush quits (an update, another copy, a quick reopen) and read once by the next one, without a pause still being pressed, or a resume stopped, as the output went away (yours then). Taken back or handed over, a pause a call came into stays paused after the call with Stay paused after calls, as it would have.

## Safari web apps: adding one

```mermaid
flowchart TD
  ST(["Add a Web App…: the menu,<br/>Settings → Media Player,<br/>the welcome window"])
  SUG(["A tested site’s tile, not<br/>added yet: Spotify, YouTube<br/>Music, Amazon Music,<br/>Deezer, SoundCloud (while<br/>another is added, it asks<br/>first: Stop Adding)"])
  ADDR["Paste the website’s address<br/>(a tested site’s is filled in;<br/>Amazon Music: your<br/>account’s country)"]
  CHK{"A web address,<br/>and the site answers?"}
  ERR["The window says why:<br/>not a web address, no<br/>answer, page not found"]
  DUP{"A web app for<br/>this site already?"}
  USE["That one is used,<br/>not added again"]
  ACC{"Accessibility<br/>allowed?"}
  ACCN["The window asks<br/>for it, with Allow…"]
  OPEN["Opens the site in Safari<br/>and waits for it to load"]
  ASKS{"Does the site<br/>ask first?"}
  ANS["Answer the site in Safari<br/>(cookies, sign-in): waits<br/>until the site itself shows"]
  BTN["Click Add to Dock<br/>in AutoHush’s window"]
  DLG["Safari’s own Add to Dock<br/>window: name the web app,<br/>click Add"]
  OUT{"Added?"}
  AGAIN["Cancelled there: the step<br/>says so, Add to Dock<br/>opens it again"]
  MADE["The new web app appears<br/>(within 20 s); the Safari tab<br/>AutoHush opened is closed<br/>(a window of its own may stay<br/>if its page changed or its<br/>tab bar can’t be read)"]
  CHO["Chosen as the media<br/>player, and opened"]
  LRN["Learning its controls,<br/>in the same window"]
  WEL{"The welcome<br/>window open?"}
  BYW["This window closes; the welcome<br/>window closes too when nothing is<br/>missing (the learning window follows),<br/>else it comes forward to ask"]
  STOP["Cancel, or closing the<br/>window: nothing is added;<br/>the tab it opened closes,<br/>and a web app made all the<br/>same goes to the Trash<br/>(a window of its own may stay<br/>if its page changed or its<br/>tab bar can’t be read)"]
  FAIL["Safari fails (the page<br/>doesn’t load, no Add to Dock):<br/>the window says why; the tab<br/>it opened closes when in front,<br/>a tab of the site you had<br/>open stays"]

  ST --> ADDR
  SUG --> ADDR
  ADDR --> CHK
  CHK -->|"no"| ERR --> ADDR
  CHK -->|"yes"| DUP
  DUP -->|"yes"| USE --> CHO
  DUP -->|"no"| ACC
  ACC -->|"no"| ACCN --> ACC
  ACC -->|"yes"| OPEN --> ASKS
  ASKS -->|"yes"| ANS --> BTN
  ASKS -->|"no"| BTN
  BTN --> DLG --> OUT
  OUT -->|"Cancel"| AGAIN --> BTN
  OUT -->|"Add"| MADE --> CHO --> WEL
  WEL -->|"no"| LRN
  WEL -->|"yes"| BYW
  BTN -.->|"before Add"| STOP
  OPEN -.->|"fails"| FAIL
  DLG -.->|"fails"| FAIL
  FAIL --> ADDR

  class LRN,BYW ref
  class ERR,AGAIN,STOP,FAIL warn
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
```

Safari’s own **Add to Dock** makes the web app; AutoHush walks you there, its window staying above other apps in the top-right corner, beside Safari’s Add to Dock window while that shows. It asks the site once whether it answers, without cookies or a cache. Any website added to the Dock from Safari by hand is offered as a player too, marked Untested unless it’s one of the five tested sites.

## Safari web apps: learning and pausing

```mermaid
flowchart TD
  WH{"Which browser<br/>made it?"}
  CHROM["Chrome, Brave or another<br/>Chromium browser: added with<br/>Add an App…, pressed on its<br/>page through the browser’s<br/>switch for assistive tools"]
  CH["A Safari web app is<br/>chosen as the player"]
  KN{"Its Play/Pause<br/>button learned?"}
  LW["The learning window,<br/>above other apps (its first<br/>step asks for Accessibility<br/>if needed)"]
  PLAY["Play something in it (log<br/>in first), then click<br/>It’s Playing"]
  CAN{"Heard, and its<br/>page readable?"}
  WHY["The step says why:<br/>not heard, no window,<br/>buttons without names"]
  NP{"Is the web app<br/>Now Playing?"}
  KEY["Let AutoHush pause it:<br/>the keyboard’s<br/>Play/Pause key"]
  CHG{"A button<br/>changed?"}
  FAILK["Pressed again to undo it:<br/>Try Again, or<br/>Pause It Yourself"]
  MAN["Pause it yourself, then<br/>It’s Paused (within a minute,<br/>else it starts over)"]
  DONE["Learned: the button’s two<br/>words and place; played<br/>again, the window closes"]
  LATER["Later: nothing is pressed; the<br/>card says Controls not learned in<br/>orange (the icon’s !), with Learn<br/>Controls… under it"]
  PRESS["Another app plays: AutoHush<br/>presses the site’s Pause,<br/>without a fade, and checks it"]
  REF{"Did the<br/>site pause?"}
  MUTE["It won’t (an ad, a disabled<br/>button, a press ignored or<br/>failed): muted instead (Audio<br/>Recording, not in AntiDot mode);<br/>with backup controls (the default),<br/>by AutoHush, which tries the page<br/>again, the Play/Pause key once<br/>and the panel once (while its<br/>switch is on) meanwhile"]
  REAL["The site can pause<br/>again: paused for real,<br/>and unmuted (with backups:<br/>paused, kept muted until<br/>the apps stop)"]
  RES(["The apps stop: Play<br/>pressed, or the mute lifted"])
  NOMUTE["In AntiDot mode nothing is<br/>muted: an ad (its button says<br/>Play) plays on, nothing shown;<br/>a refused press tries the key<br/>and the panel (with backups),<br/>else says Couldn’t pause"]
  LOST["Its button not found for<br/>a minute while it plays:<br/>asks you again"]
  AGN["Learn Again…: a new<br/>learning window (it asks<br/>first while Add a Web App<br/>adds one); the old button<br/>works until It’s Playing"]

  WH -->|"Safari"| CH
  WH -->|"Chromium"| CHROM
  CH --> KN
  KN -->|"no"| LW --> PLAY --> CAN
  CAN -->|"no"| WHY --> PLAY
  CAN -->|"yes"| NP
  NP -->|"yes"| KEY --> CHG
  NP -->|"no, another app is"| MAN
  CHG -->|"yes"| DONE
  CHG -->|"no"| FAILK
  FAILK -->|"Try Again"| KEY
  FAILK -->|"Pause It Yourself"| MAN --> DONE
  LW -.->|"Later"| LATER
  LATER -.->|"Learn Controls…"| LW
  KN -->|"yes"| PRESS
  DONE --> PRESS
  PRESS --> REF
  REF -->|"yes"| RES
  REF -->|"no"| MUTE
  REF -->|"no, AntiDot mode"| NOMUTE
  MUTE --> REAL --> RES
  MUTE -->|"the apps stop first"| RES
  PRESS -.-> LOST -.-> LW
  AGN -.-> LW

  class CHROM ref
  class WHY,FAILK,LATER,NOMUTE warn
  class DONE,RES done
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

A web app can’t be scripted and has no playback menu, so AutoHush learns its Play/Pause button with you once (it keeps only the button’s two words and place), then presses it. It works with the window visible, minimized or on another desktop, and follows the window that plays. Muting during an ad uses macOS’s per-app audio taps: without Audio Recording, or in AntiDot mode, that pause fails instead. Once its button is learned, its backup controls (the keyboard’s Play/Pause key, the Now Playing panel) are on by default (**Use backup controls** in Settings → Fine-Tuning; the panel while muted under it, off by default): a refused pause is then muted by AutoHush, which tries them meanwhile, and only an ad whose button says Play keeps the web app’s own mute; without a mute, they’re tried at once. Until it’s learned, Settings shows them dimmed, with Controls not learned.

## Add an App: before the check

```mermaid
flowchart TD
  ST(["Add an App…: after Other Apps<br/>in the menu, or the Add… tile<br/>in Settings → Media Player<br/>or the welcome window; Check<br/>Again… (Settings → Media<br/>Player, an alert) for the<br/>app in use"])
  KEPT{"A finished check<br/>kept from the last day?"}
  RES["Back at its last step,<br/>to choose a way and Use"]
  CHO["1 · Choose an App…: the apps<br/>that can play, Now Playing’s<br/>first, with a search (not Apple’s<br/>other apps, not supported players)"]
  OTH["Other App…:<br/>any app on the disk"]
  OK{"Can it be<br/>checked?"}
  NO["Refused, saying why: not<br/>an app, AutoHush supports it<br/>already, or AutoHush itself"]
  OPEN["Opened in the background,<br/>if it isn’t open"]
  ALW["2 · Allow: Accessibility (needed),<br/>Audio Recording and Automation<br/>(optional; Automation only for<br/>a scriptable app)"]
  ALL{"All allowed?"}
  WARN["A note says what the check<br/>does without the rest,<br/>with Continue"]
  NEED{"An Electron app<br/>opened without<br/>its option?"}
  REO["3 · Reopen it (what it plays<br/>stops), or Skip: then paused<br/>only while its window<br/>can be seen"]
  PLAY["4 · Play something in it<br/>(heard by its sound; without<br/>Audio Recording or in AntiDot<br/>mode, by an open output)"]
  PL{"Playing within<br/>2 minutes?"}
  NOPL["It didn’t play (or, after<br/>Check Again, no window<br/>opened), or quit: Try Again,<br/>or open it again; moved or<br/>deleted: Change…"]
  CHK["5 · The check: Continue…<br/>shows the warning first"]

  ST --> KEPT
  KEPT -->|"yes"| RES
  KEPT -->|"no"| CHO
  CHO -->|"from the list"| OPEN
  CHO --> OTH --> OK
  OK -->|"no"| NO --> CHO
  OK -->|"yes"| OPEN
  OPEN --> ALW --> ALL
  ALL -->|"yes, goes on by itself"| NEED
  ALL -->|"Accessibility only"| WARN --> NEED
  NEED -->|"yes"| REO --> PLAY
  NEED -->|"no"| PLAY
  PLAY --> PL
  PL -->|"yes"| CHK
  PL -->|"no"| NOPL --> PLAY
  CHK -->|"it quits before<br/>the check"| NOPL
  CHK -->|"its window closes again<br/>(after a Check Again that needs<br/>one), before the check"| PLAY

  class CHK,RES ref
  class NO,NOPL warn
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
```

Add an App checks an app AutoHush has no support of its own for. Its window numbers the steps; **Reopen** shows only for an app built with Electron (Deezer, Qobuz…) opened without the option its page needs while covered or on another desktop. **Change…** picks another app (once the check has run, after asking, since it forgets what was found); a web app made by a Chromium browser shows that browser’s icon.

## Add an App: the check and its result

```mermaid
flowchart TD
  WARN(["The warning: what the<br/>check does, for about<br/>3 minutes; with the desktop<br/>shortcuts off, how to turn<br/>them on (Open Keyboard<br/>Settings…); with its windows<br/>closed, nothing moved or<br/>blocked, under a minute"])
  GO{"Start?"}
  BACK["Cancel: back<br/>to step 5"]
  RUN["The check runs in AutoHush’s<br/>helper; AutoHush’s own player<br/>stays as it is (Paused while<br/>a check runs)"]
  BLOCK["While windows move (none with<br/>its windows closed): the screen dimmed; clicks,<br/>scrolling and keys blocked<br/>(said on an orange tint); a panel at<br/>the bottom right: progress<br/>and Stop"]
  MUTE["The app muted meanwhile:<br/>on its own (Audio Recording,<br/>not in AntiDot mode), else<br/>the Mac’s output (and any the<br/>sound moves to), put back after"]
  STATES["Its window in 7 states: in<br/>view, covered, on another<br/>desktop, covered there, full<br/>screen, minimized, hidden;<br/>with its windows closed,<br/>none moved, each way once"]
  WAYS["In each state, each way<br/>pauses and plays it: its<br/>AppleScript, playback menu,<br/>page’s Play/Pause, Now<br/>Playing row"]
  ASK["It asks you, in blue on<br/>the panel, to pause it<br/>yourself (to learn its page):<br/>mouse and keyboard yours"]
  SHOW["Before macOS 27.3, Now<br/>Playing hidden in the menu<br/>bar: shown for the moment<br/>of a press"]
  STOP["Escape, or Stop:<br/>Stopping… until<br/>all is put back"]
  PUT["Windows, desktops<br/>and sound put back<br/>as they were"]
  HOW{"How did<br/>it end?"}
  PERM["A permission<br/>missing: back<br/>to step 2 (Reopen<br/>AutoHush if it still<br/>reads it allowed)"]
  FAIL["It couldn’t finish<br/>(the app quit or moved):<br/>Show Log…, Check Again<br/>(Change… if it’s gone); a<br/>kept result checked again<br/>comes back instead"]
  STOPPED["Stopped: Check Again;<br/>a kept result checked<br/>again comes back instead"]
  KEEP["The result kept<br/>for a day, until Use"]
  ANY{"Did a way AutoHush<br/>can use work?"}
  CARDS["6 · Cards of the ways that<br/>worked, Recommended first;<br/>those that didn’t, with why;<br/>Use backup controls under them<br/>(the panel while muted beneath,<br/>when the panel is a backup)"]
  USE["Use: added under Other<br/>Apps, Checked by you, made<br/>the media player, its backup<br/>controls’ two switches kept"]
  NPH["Now Playing couldn’t be<br/>shown: Open Menu Bar<br/>Settings…, then Check Again"]
  CLW["Checked with its windows<br/>closed, a way didn’t work<br/>or wasn’t checked for want<br/>of a window: a note to open<br/>one, Check Again beside Use"]
  CUT["It stopped playing, so the<br/>check ended early: a note<br/>says so, above Check Again"]
  EMPTY["Checked again, the app<br/>stopped playing before a way<br/>worked: the ways that worked<br/>before come back"]
  AGN["After Check Again: 4 · Play<br/>something (a window open<br/>too, if its windows were closed,<br/>or if the check tried a way with<br/>one open but ended early or<br/>couldn’t show Now Playing);<br/>Back to Result until<br/>the new check starts"]
  MUT{"Audio Recording<br/>allowed, AntiDot<br/>mode off?"}
  MII["Mute It Instead: added<br/>as Muted only, made<br/>the media player"]
  ANTI["Turn Off AntiDot Mode,<br/>or allow Audio Recording;<br/>or Check Again"]

  WARN --> GO
  GO -->|"Cancel"| BACK
  GO -->|"Start"| RUN
  RUN --> BLOCK
  RUN --> MUTE
  BLOCK --> STATES
  MUTE --> STATES
  STATES --> WAYS
  WAYS -.->|"a page to learn"| ASK
  WAYS -.->|"the panel"| SHOW
  BLOCK -.->|"any time"| STOP
  STOP --> PUT
  STOP -.->|"still running 90 s later:<br/>AutoHush ends it, its own<br/>put-back skipped"| STOPPED
  WAYS --> PUT
  PUT --> HOW
  HOW -->|"finished"| KEEP --> ANY
  HOW -->|"checked again, ended early:<br/>nothing worked this time,<br/>some did before"| EMPTY --> ANY
  HOW -->|"permission missing"| PERM
  HOW -->|"failed"| FAIL
  HOW -->|"stopped"| STOPPED
  ANY -->|"yes"| CARDS --> USE
  CARDS -.->|"Now Playing not shown"| NPH
  CARDS -.->|"windows closed"| CLW
  CARDS -.->|"ended early"| CUT
  CLW -->|"Check Again"| AGN
  CUT -->|"Check Again"| AGN
  NPH -->|"Check Again"| AGN
  MUT -.->|"ended early"| CUT
  MUT -.->|"Check Again"| AGN
  AGN -->|"Back to Result"| ANY
  AGN -->|"it plays: 5 · Continue…"| WARN
  ANY -->|"no"| MUT
  MUT -->|"yes"| MII
  MUT -->|"no"| ANTI

  class USE,MII ref
  class FAIL,STOPPED,PERM,NPH,CLW,CUT,EMPTY,ANTI warn
  classDef ref fill:#f1e7fc,stroke:#8a3fd1,stroke-width:1.5px,stroke-dasharray: 5 3,color:#1d1b22
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
```

The check runs in AutoHush’s helper, playercheck, so a check that ends, stops or crashes takes its block on the mouse and keyboard with it; the pointer still moves, and the panel shows on every desktop. The ways come surest first (AppleScript, page, menu), the Now Playing panel last, since it opens on screen for a moment. **Use** keeps the way you chose as its main control and the others that worked as its backup controls, with how each did in each window state, and both switches as you set them (Check Again starts from them; Settings → Fine-Tuning changes them later, and its main control).

## An added app in use

```mermaid
flowchart TD
  P(["An added app is<br/>the media player"])
  RE{"Its page a control (main,<br/>or a backup in use), and<br/>opened without its option?"}
  ALERT["When it’s chosen, an alert:<br/>Reopen or Cancel; with Always<br/>reopen ticked, no more asking"]
  CARD["The icon shows !, the<br/>card says it needs<br/>reopening, with Reopen"]
  WAY{"The way pressed first: the<br/>one chosen at Use; with backups,<br/>the first that worked with<br/>the window as it is now"}
  SCR["Its AppleScript<br/>(fades when it<br/>has a volume)"]
  PAGE["Its page’s Play/Pause<br/>(its switch for assistive<br/>tools kept on)"]
  MENU["Its playback<br/>menu’s Play/Pause"]
  PANEL["Its row in the menu bar’s<br/>Now Playing panel (shown<br/>for about half a second; from<br/>macOS 27.3, in Control Center<br/>when nothing plays, for<br/>about a second)"]
  HID{"Now Playing hidden<br/>(before macOS 27.3)?"}
  SHOWN["Shown for the press, then<br/>hidden again; put back<br/>even after a crash"]
  CANT["It can’t be shown:<br/>the pause fails, saying<br/>where to show it"]
  STALE{"Its row<br/>follows it?"}
  HEAR["Heard for half a second<br/>before a pause or a resume,<br/>the row pressed as a toggle<br/>(Audio Recording)"]
  TOOK{"Did the<br/>press take?"}
  INSTEAD["Muted instead, as any<br/>player (Audio Recording,<br/>not in AntiDot mode)"]
  RETRY["While muted and heard, every 2 s<br/>(less often as it fails): its way<br/>again; with backups, the others<br/>that worked there in turn, the<br/>Play/Pause key once, the panel<br/>once, while its switch is on"]
  BACKUPS["With backups: the others<br/>that worked there, at once,<br/>the Play/Pause key, the panel last"]
  FAIL["Couldn’t pause,<br/>with ⓘ"]
  OKP(["Paused; played again<br/>when the other apps stop"])
  RESUME["A resume refused: with<br/>backups, the others at once,<br/>the panel once; else retried,<br/>then Couldn’t resume"]
  MUTE["Muted only (Mute It<br/>Instead): muted while other<br/>apps play, never paused"]
  MUTED["Muted — Safari<br/>is playing, with Unmute"]
  UNM["Unmute, or you pause and<br/>play it (stopped 3 s or more):<br/>heard again, left alone<br/>until the apps stop"]
  ANTI["In AntiDot mode: dimmed,<br/>Not in AntiDot; while it’s<br/>the player, the AntiDot<br/>switch is off and dimmed"]
  subgraph ANY["At any time"]
    direction TB
    REM["Remove: × on its tile (or<br/>Delete with the keys on it),<br/>right-click it, or ⌥ Option<br/>in the menu’s list; asked first"]
    GONE["Forgotten; if it was the<br/>player, the window to<br/>choose another opens"]
    QUIT["AutoHush quits: always<br/>unmuted, its switch<br/>turned back off"]
  end

  P --> RE
  RE -->|"yes"| ALERT
  ALERT -->|"Cancel"| CARD
  ALERT -->|"Reopen"| WAY
  CARD -->|"Reopen"| WAY
  RE -->|"no"| WAY
  WAY --> SCR --> TOOK
  WAY --> PAGE --> TOOK
  WAY --> MENU --> TOOK
  WAY --> PANEL --> HID
  HID -->|"yes"| SHOWN --> STALE
  HID -->|"can’t show it"| CANT
  HID -->|"no"| STALE
  STALE -->|"no (Qobuz)"| HEAR --> TOOK
  STALE -->|"yes"| TOOK
  TOOK -->|"no"| INSTEAD
  INSTEAD --> RETRY -->|"one took"| OKP
  INSTEAD -->|"can’t be muted"| BACKUPS
  BACKUPS -->|"one took"| OKP
  BACKUPS -->|"none took, or<br/>backups off"| FAIL
  TOOK -->|"yes"| OKP
  OKP -.-> RESUME
  WAY --> MUTE --> MUTED --> UNM
  MUTE -.-> ANTI
  HEAR -.-> ANTI
  OKP ~~~ REM
  REM --> GONE
  GONE ~~~ QUIT

  class FAIL,CANT,CARD warn
  class OKP done
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

An app added with Add an App is paused and played by its main control, the way chosen at Use (or another that worked, chosen later in Settings → Fine-Tuning), each press checked by the app’s own signs (every kept way’s). With **Use backup controls** on (the default; set at Use, or later in Settings → Fine-Tuning), its backup controls are the other ways that worked in its check, and its window’s state picks the first way: the chosen one if it worked there, else another that did, those not tried there next, then the keyboard’s Play/Pause key (only while macOS says the app is Now Playing), the Now Playing panel last (first when it’s the main control chosen in Fine-Tuning), a way that failed there left out; with backup controls off, a main control chosen there is pressed alone. An app added before backup controls keeps its one way: Settings → Fine-Tuning offers **Check Again…**. When a pause doesn’t take, it’s muted instead, as any player (with Audio Recording, outside AntiDot mode), and while it’s muted and heard, its pause is tried again by the others in turn, the key and the panel once in each pause; when it can’t be muted, or no mute will follow (the output went away, the Mac goes to sleep), the others are tried at once; otherwise the pause fails and the menu says so. A refused resume goes to the others at once, the panel once. Only an AppleScript with a volume fades. An app that can only be muted, or whose Now Playing row needs its sound, isn’t available in AntiDot mode.

## Updates

```mermaid
flowchart TD
  AUTO(["An automatic check: GitHub,<br/>once a day; at once as Get<br/>release candidates turns on,<br/>or off while one runs"])
  ASK(["Updates in the menu,<br/>or Check Now in Settings<br/>(dimmed during an install)"])
  NEW{"A newer version? (Get<br/>release candidates on: the<br/>newest release or release<br/>candidate; off while one<br/>runs: the latest release)"}
  UTD["Up to date, or it<br/>couldn’t check: said<br/>only when you asked"]
  CAN{"Can this copy<br/>install it?"}
  HAND["By hand: Homebrew, or Open<br/>Release Page (a folder it can’t<br/>write to, or a copy signed<br/>with another certificate; a<br/>release candidate from GitHub,<br/>back from one: brew reinstall);<br/>the menu says AutoHush X Is<br/>Available…"]
  RC{"A release candidate,<br/>or back to the latest<br/>release from one?"}
  MODE{"Settings → About,<br/>Updates: when an<br/>update is found"}
  NOT["A notification; the icon’s<br/>arrow, Updates in the accent<br/>color, Install AutoHush in<br/>the menu"]
  DL["Downloaded (not in<br/>Low Data Mode), kept<br/>up to 7 days"]
  AI["Waits for a quiet moment:<br/>no pause held, the player not<br/>yours over other apps, no<br/>window or menu open"]
  OFFER["The offer, with what’s new<br/>(a release candidate, or the<br/>latest release back from one,<br/>says so): Download and Install<br/>(or Install and Relaunch),<br/>Open Release Page, Later"]
  LATER["Later: still offered<br/>in the menu"]
  PREP["Downloaded, or the kept<br/>download (one under way is<br/>waited for), then checked:<br/>GitHub’s checksum, the version,<br/>the same developer team, and<br/>the macOS it needs"]
  OK{"Checked, and<br/>still quiet?"}
  BUSY["Got busy meanwhile<br/>(automatic): at the next<br/>quiet moment"]
  ERR["Couldn’t install (it needs a newer<br/>macOS, say): an alert with Open<br/>Release Page if you asked, else a<br/>notification; not tried again<br/>until AutoHush reopens; a copy<br/>not swapped in goes to the Trash"]
  SWAP["The new version<br/>swapped in"]
  QUIT["AutoHush quits: volume<br/>back, the pause it held<br/>handed over"]
  OPEN(["The new version opens in<br/>about a second, takes the<br/>pause over, says it was updated"])

  AUTO --> NEW
  ASK --> NEW
  NEW -->|"no"| UTD
  NEW -->|"yes"| CAN
  CAN -->|"no"| HAND
  CAN -->|"yes, you asked"| OFFER
  CAN -->|"yes, automatic"| RC
  RC -->|"yes: only offered"| NOT
  RC -->|"no"| MODE
  MODE -->|"Notify me"| NOT
  MODE -->|"Download it and notify me"| DL --> NOT
  MODE -->|"Install it automatically (default)"| AI --> PREP
  NOT -->|"clicked"| OFFER
  OFFER -->|"Install"| PREP
  OFFER -->|"Open Release Page"| HAND
  OFFER -->|"Later"| LATER
  PREP --> OK
  OK -->|"busy"| BUSY
  OK -->|"failed"| ERR
  OK -->|"yes"| SWAP --> QUIT --> OPEN

  class ERR,BUSY warn
  class OPEN done
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

Updates, in Settings → About, sets what happens when an update is found, and can turn the automatic checks off. With **Get release candidates** on, checks find release candidates too (versions to test before a release); one is only ever offered, never downloaded or installed by itself. Turned off while one runs, it checks at once and the latest release is offered instead, even an older one; turned off while one is offered, the offer goes at once, and the next check finds the latest release. Notifications are optional: without them every choice still works and the menu bar icon shows the update. Settings, permissions and any pause AutoHush held carry over to the new version.

## Problems: when the player can’t start

```mermaid
flowchart TD
  S(["AutoHush starts the<br/>player, or checks it again"])
  W{"What’s wrong?"}
  INS["Isn’t installed:<br/>the folders watched"]
  RUN["Isn’t running: nothing to do<br/>(the card in grey); waits<br/>for it to open, then<br/>3 tries, 2 s apart; meanwhile,<br/>with Auto-Pause on, the menu<br/>lists the apps playing"]
  RESP["Isn’t responding:<br/>tried again after 5 s,<br/>doubling up to a minute;<br/>Try Again on the card"]
  CTRL["Can’t control it<br/>right now: ⓘ says why;<br/>tried again likewise"]
  PERM["A permission missing,<br/>no backup control can<br/>stand in: the card in<br/>orange, with Allow…"]
  BACK["A permission missing,<br/>a backup control allowed:<br/>controlled by its backups,<br/>its own again once allowed"]
  MACOS["macOS’s own prompt,<br/>or System Settings<br/>(Automation: the<br/>player opened first)"]
  TRY["Looked at again<br/>every 3 s"]
  AGAIN["Started again by itself:<br/>once it’s back, opens,<br/>answers or is allowed"]
  READY(["Ready: monitoring runs"])
  LOST["A permission taken away<br/>later: noticed when another<br/>app plays or the menu opens,<br/>then asked for as above"]

  S --> W
  W -->|"nothing"| READY
  W --> BACK --> READY
  W --> INS --> AGAIN
  W --> RUN --> AGAIN
  W --> RESP --> AGAIN
  W --> CTRL --> AGAIN
  W --> PERM --> MACOS --> TRY --> AGAIN
  AGAIN --> READY
  READY -.-> LOST

  class INS,RUN,RESP,CTRL,PERM,LOST warn
  class READY done
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

What the menu’s card says when AutoHush can’t start controlling the player, and how it recovers. A missing permission stops it only when none of the player’s backup controls (while they’re on) can be pressed without it; while they stand in, the menu shows the permission to allow under the card, saying the backup controls are used until then, or until you choose another main control in Settings → Fine-Tuning. Most fixes need nothing more from you: AutoHush starts again by itself, at once when the player opens or is installed again. A permission taken away while it runs is caught the next time it matters.

## Problems: while it runs, and quitting

```mermaid
flowchart TD
  R(["Monitoring runs"])
  AUD["Audio Recording not allowed:<br/>it still works, as AntiDot mode<br/>does (its waits too): any open<br/>sound counts, so a paused video<br/>may keep the player paused"]
  AUDF["Allow… in the menu or<br/>Behavior; switched on in<br/>System Settings: Reopen<br/>AutoHush. Or AntiDot mode"]
  PF["A pause fails and can’t<br/>be muted (AntiDot mode, no<br/>Audio Recording), nor taken<br/>by a backup control: Couldn’t<br/>pause — Safari is playing,<br/>with ⓘ"]
  NPH["Now Playing hidden and<br/>couldn’t be shown: ⓘ offers<br/>Open Menu Bar Settings…"]
  DIAG["Settings → Diagnostics:<br/>what AutoHush sees (Controlled<br/>by: the main control, then its<br/>backup controls while on, each<br/>marked when it paused or played<br/>last; both switches), Last error,<br/>Copy Report (⌥ Option in the<br/>menu: Settings becomes<br/>Diagnostics); Choose…,<br/>Learn Controls… or Allow…<br/>beside a problem"]
  LOGS["Show Logs…: this launch<br/>or 24 hours, every entry or<br/>only problems; copy or save"]
  CHK["Add an App’s check couldn’t<br/>finish: Show Log… (the<br/>check’s own log), Check Again"]
  DEL["The chosen web app deleted:<br/>no player chosen; the window<br/>to choose another opens"]
  FAILS["Reopen AutoHush, the<br/>player’s Reopen or Unmute<br/>didn’t work: an alert says so"]
  QUIT["Quitting, within a second:<br/>fades stopped, the player’s<br/>volume back, mutes lifted,<br/>switches off,<br/>Now Playing put back, the<br/>Mac’s output unmuted,<br/>pauses handed over"]
  NEXT(["The next launch: a press<br/>cut short put right, the Mac’s<br/>output unmuted, a pause handed<br/>over taken over"])

  R -.-> AUD --> AUDF
  R -.-> PF
  PF -.->|"Now Playing way"| NPH
  PF --> DIAG --> LOGS
  R -.-> CHK
  R -.-> DEL
  R -.-> FAILS
  R -->|"Quit"| QUIT --> NEXT

  class AUD,PF,NPH,CHK,DEL,FAILS warn
  class NEXT done
  classDef warn fill:#fff3e2,stroke:#c47812,stroke-width:1.5px,color:#1d1b22
  classDef done fill:#e6f5eb,stroke:#2f8a50,stroke-width:1.5px,color:#1d1b22
```

Problems that don’t stop monitoring, where to look when something seems off, and what quitting puts right. AutoHush’s own log keeps the last 24 hours in **~/Library/Logs/AutoHush**, private details left out; each check’s log is in its **Checks** folder.
