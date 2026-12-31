# Murmeli design

How Murmeli looks and reads. Murmeli follows Apple's Human Interface Guidelines (HIG,
https://developer.apple.com/design/human-interface-guidelines/): it is built from standard macOS controls, and this
page only records what is Murmeli's own and where it departs from the guidelines on purpose. A change to the look
checks this page and the HIG pages it links, and updates this page in the same pull request.

Murmeli also has a design system, kept privately by the owner: the look, the voice and the open proposals in one
place (D-74). A change to the look starts there; this page is its version in the code and wins where the two differ
in what ships.

Contents
1. [Principles](#1-principles)
2. [Menu bar icon](#2-menu-bar-icon)
3. [Dictation pill](#3-dictation-pill)
4. [Windows and controls](#4-windows-and-controls)
5. [Text](#5-text)
6. [Accessibility](#6-accessibility)
7. [Known departures and open points](#7-known-departures-and-open-points)
8. [The marmot](#8-the-marmot)
9. [Proposals](#9-proposals)

## 1. Principles
1.1. Native behavior, Murmeli's look (#213, D-108): the windows' buttons, pop-up menus, switches, segments, sliders and
text fields are macOS's controls underneath or for VoiceOver, so the keyboard, VoiceOver, menus and undo work as
everywhere, drawn with one flat surface of Murmeli's own (4.1.1; the slider and the field in a table row #231, D-125).
Popovers, alerts, share sheets, steppers and scroll bars are the system's own in their default look. Menus are too, except
the rows' menus, their … buttons' and the shortcut fields' right-click (4.3.3, #228, D-128) and the header and settings menus
(the History's …, Add language, Add app and the models' …, #248; the Dictionary's … since #228) and the pop-up menus' menus (#249),
which are Murmeli's own. The menu bar icon's menu and text fields' menus stay macOS's.
1.2. Murmeli stays out of the way: the pill never takes focus (`.nonactivatingPanel`, never key, also while dragged, #263) and lets every click
through except on its own shape (3.7), the menu bar icon changes as little as possible, and nothing animates without a
reason.
1.3. One look per state: every state of the pill and the icon has one look, defined once in code
(`OverlayPalette`, `StatusIcon`), never repeated as a literal elsewhere.

## 2. Menu bar icon
HIG: [The menu bar, menu bar extras](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
read on 2026-12-09.
2.1. The marmot of 8.5, drawn in code (`Marmot.menuBarFigure`, D-94) at 16 pt in a canvas with a point of room above and below (18 pt);
the menu bar is 24 pt high (D-22, #15).
2.2. A template image (black and clear), so the system tints it for light and dark menu bars and when it is
selected. The one exception is recording, see 2.4 and 7.1.
2.3. A click opens a menu, not a popover, as the HIG asks. Its groups, between separator lines (#183, D-99): the
statistics; the status line, the shortcut hints and "Update to version …" once one was found; Start dictation, Transcribe again (only
for a few minutes after a transcription failed, D-151), Copy last dictation and History; Record meeting… (Stop meeting while one runs, with macOS's own "Beta" badge, #267), Transcribe file… and Open last note (with a
notes shortcut set); the words added from your corrections (only with new ones), Open Murmeli… and Settings…; Quit.
What the main window already has stays there (the notes folder, the dictionary, how Murmeli works, the update check).
2.4. States show as a 9 pt badge in the bottom trailing corner with a clear gap around it, and the marmot itself
stays (D-22, D-94): a download arrow while the model downloads, three dots while it is prepared, a red dot while you
dictate (owner's decision, 2026-12-09), the waveform in a circle while transcribing, and an exclamation mark when the
model can't be used. The badge's gap takes the shoulders' trailing side; the face and the eye stay clear of it.

## 3. Dictation pill
3.1. Liquid Glass on macOS 26 and later (`glassEffect`), a regular material with a thin border and a soft shadow
before. Both follow Reduce Transparency through the system.
3.2. Colors (`OverlayPalette` in `Sources/Murmeli/UI/OverlayView.swift`): the waveform runs from pink through indigo
to cyan; green marks done. Pink also sweeps over the text while rewriting. These are the only accent colors; the
text itself is `.primary`. Red stays in the menu bar's dot (and the meeting bar's Stop), not in the pill (#161, D-87).
3.2.1. Listening (#161, D-87): a soft circle in the waveform pink at 16 % with a pink microphone (a note symbol for a
voice note), and a pink halo at 40 % that grows with the voice. No red: it read as an alarm while you talk. The
symbol and the halo take a deeper pink on light glass (#D6337F, 3.8:1 against the circle; the waveform pink there is
only 2.4:1) and with Increase Contrast a deeper one still (#C2186B, 4.9:1; in dark mode a lighter #FF85B8), with the
halo at 70 %; the circle stays soft.
3.2.2. Rewriting and translating (#161, D-87): the light is indigo with one four-pointed sparkle (`sparkle`), no
app, style or language name, and the waveform keeps its full 124 pt. A soft ring in the waveform colors (pink, indigo, cyan, 6 pt, blurred 6 pt,
75 %) turns once around the pill every 3 s, at the pill's edge so the see-through glass stays calm; it fades in and
out with the state and stands still with Reduce Motion.
3.3. Text: 14 pt medium for the live text, at most two lines, cut at the start so the newest words show; 13 pt
for labels. A message takes one line up to 380 pt and a second one when it is longer, never "…"; the pill stays 44 pt high, or
grows a little, and a two-line message stays for 4 s (#284, D-150). The live text's bubble also says that a recording is
about to reach its 10 minutes, and that it did, with live text on or off (#289, D-151).
3.4. Motion: springs for changes of state; with Reduce Motion a fade of 0.2 s instead, and no shimmer, moving
waveform, turning glow or growing halo (`model.reduceMotion`).
3.5. Reading aloud (#132, D-72) uses the message state with a speaker symbol and "Reading aloud · Esc to stop", shown
until the reading ends; no new color. "Still writing the last dictation" (`hourglass`) covers the running state for 1.6 s, which
then shows again (#283, D-149).
3.6. Sounds: Murmeli's own sounds, made in code (`MarmotSounds`, #150, D-77): a short, soft click (1.2 kHz, 0.04 s) when a
dictation starts, a lower click (800 Hz, 0.04 s) when it stops, and two low clicks (500 Hz, 0.17 s in all) on an error,
so start and error are never confused (#13). Clicks, chosen by the owner by ear, because they go unnoticed in everyday
use where a whistle grows tiresome. Each fades in and out and peaks at
the level today's system sounds reach; "Play sounds" turns all of them off. A sound that can't be made falls back to
the macOS sound it replaced (Morse, Pop, Basso). No "done" sound: the stop sound and the pasted text mark the end.
3.7. A click on the pill (#230, D-124): while it listens, a click on the pill's capsule stops the recording as its shortcut
does, for a dictation, a voice note, a translation and dictating into a note. With the pointer on it, the microphone (or
the note symbol) turns into a stop square (`stop.fill`) in the same pink, at once with Reduce Motion. The capsule
takes clicks only while a pill shows, from listening until it is gone, and drops every click that isn't a stop, so none
reaches the app below, also the second click of a double click; around it and above it, where the live text is, every
click goes to the app below. It never stops reading aloud. VoiceOver reads the listening pill as a button, "Stop
dictation". The stop comes at the release, as a macOS button acts (#263, D-136). One message can be clicked too:
"Transcription failed. Click to try again" (`arrow.clockwise`, 6 s), a button for VoiceOver (#289, D-151).

3.7.1. Places (#263, D-136): the pill shows at the centre of one of the four edges of the display's visible area,
8 pt inside it (beside the Dock, below the menu bar and the notch): at the bottom (the default), the top, the left or the
right. Dragging it (a move of 4 pt or more) moves it with the pointer, and the release snaps it to the nearest place of the
display under the pointer, eased over a quarter second, at once with Reduce Motion; that place is kept for the next
recordings on this Mac and shows on the display the pointer is on. When that display goes away, or its size or the Dock changes,
the pill moves to its place on it or on the nearest one, and the meeting bar does the same, staying where you moved it as far as
it fits (#284, D-150). Settings → General → "Pill position" chooses it too.
The live text sits above the pill, below it at the top. At the left and right the pill stands upright (#273, D-140): 44 pt
wide, the light at the top and the wave turned along it; the live text sits beside it, towards the screen's middle, in a
bubble as wide as its text (at most 560 pt), and a message keeps only its symbol in the pill with its text in that bubble.
A voice note there shows its symbol and wave without the word "Note". At the top the pill goes below the meeting bar where
it would cover it. While held, the pill doesn't hide.

## 4. Windows and controls
HIG: [Settings](https://developer.apple.com/design/human-interface-guidelines/settings).
4.1. Settings are a view of the main window (#197, D-101, the design system's Settings window): the app's sidebar
lists History, Notes, Meetings, Dictionary and Statistics and, alone at its bottom, Settings, which switches the same window to
the settings: their own sidebar with "‹ Murmeli" at the top (back to the section shown before, also ⌘[ and Esc once
nothing nearer takes Esc), the settings search, then General, Dictation, Languages, Rewriting and About, each with its
SF Symbol. There is no settings window of its own. One page per pane
(#157, D-70; #215, D-111): the same header as the app's pages with the pane's name (4.2.1), the page scrolling beneath it; its
sections starting under the page's title (32 pt from the sidebar) and as wide as the page up to 900 pt, a wide window's extra
space on the right (#232, D-121), 32 pt apart. A section is
(#181, D-95) a bold heading (16 pt, semibold), then rows between thin lines, at least 48 pt high with 12 pt above and below:
the setting's name in medium weight and its help on the left, its control on the right (one switch, menu, field or
button, at most 260 pt wide, 24 pt from the text). No box around a section and no paragraph under it: help is at most two
lines of about 60 characters, and conditions, limits and what is read, kept or sent are behind the info button of the
setting or the section, in full; the explanation is 320 pt wide, the styles' explanations of Settings → Rewriting 460 pt,
each style under its name in the row label's style (#238). A warning you need before you act stays in view. The licenses' credits are the one text
that may be longer. A state is a word with its symbol: Ready and Allowed with a check, progress with a percentage, or the
one button that helps; what you rarely need (Show in Finder, Remove model…) is in the row's … menu. General has the
sections Murmeli folder, Permissions, Writing, While you dictate, App and Meetings; About the app's icon (88 pt), name (20 pt) and version
in the middle, then Updates, Help and Licenses as rows. Statistics (#203, D-102; #214, D-109) is the
design system's Statistics component: the period as segments in the page's header, four tiles (a 13 pt symbol in the
accent on a 26 pt circle of the light accent, a 30 pt semibold tabular figure, label, a context line; a hairline and 12 pt
corners, no fill; #227, D-126) in one row, two by two below 560 pt of content, then "Words per day" (accent bars at most
24 pt wide, a stub for a day without dictation, weeks past a year of days; the bar pointed at or chosen with the arrow keys
in the full accent and the others at 55 % while one is marked, no box around it, D-126; left of them a scale with 0, a middle and a
round top value and a hairline at the last two, under them the days, all 12 pt in the secondary color, every weekday of 7 days and
fewer the longer the period, #290, D-152) and "Activity" (the grid as wide as
its card, the gap a quarter of a square and at least 2 pt, squares up to 16 pt and centered past that, D-126) in cards with
the same line, and at the page's end a quiet line "Day N with Murmeli · Since <date> · Counts
only, never what you said" with Reset statistics…. Departure, kept: "Since <date>" (#67), which the design system leaves
out. Departure, kept: the day
pointed at in the bars and the grid shows in a line under them instead of a tooltip, as the heatmap has since #184,
because a tooltip waits for the pointer to rest. The label stays "Words per minute", as in the menu. Read aloud on Languages (#202, D-104): a row per language with a voice pop-up ("Automatic (name)" first, Premium and Enhanced marked) and a borderless play button at its right, which turns into stop while the sample plays; speed is the shared slider (`LookSlider`, 4.1.1) with its seven steps between "Slower" and "Faster", 260 pt wide in all. Translation on Languages (#65, #201, D-103) starts with "Translate into", a pop-up with its help
"On this Mac. Its shortcut is under Dictation.", then a row per language pair from your languages into that one ("German →
English", D-158) with its state on the right: "Downloaded" with a check, the button "Download…", "Downloading…" with a small
spinner, also after you left the page and came back (D-162), or "Not available" in secondary text. Departure, kept: the spinner instead of a percentage, because macOS names no
progress (D-158). Below macOS 26 the section is one line in secondary text, "Translating needs macOS 26 or later." Translate
while talking on Dictation (D-160) is a row right under the Translate shortcut: a pop-up, "Off" by default, with the single
keys of another kind than push to talk's. While push to talk is no single key it is off, and its help says why ("Needs a
single key for push to talk."). On macOS 14
the grouped form stays, which can't be taken apart into rows. Settings… opens the window on General (D-90), or keeps the settings page it shows, and the window keeps one
size while you switch; every page scrolls from its top (D-50),
with the mouse wheel and the trackpad anywhere on it (D-90).
4.1.1. The shared controls (#213, D-108; `Sources/Murmeli/UI/Style`, values in `DesignColor` and `DesignScale` in
MurmeliKit). One flat fill, no border, no gradient, 30 pt high, 8 pt corners; hover and pressed one step stronger, off at
45 %; with Increase Contrast a 1 pt edge. A view takes them, never a control look of macOS's (a unit test holds that):
- Button (`.buttonStyle(.look)`): normal on a light neutral fill; the main button (`.look(.main)`) on the accent fill, at
  most one per page; a symbol alone, 30 by 30 pt, its ground only under the pointer; the info button; a link. "Allow…" is
  the main button for the first permission missing in Settings, a normal one in the setup assistant.
- Beta tag (`BetaTag`, D-49, #267, D-134): "Beta" in caption text, secondary (primary on the chosen sidebar row, for 4.5:1), on the light neutral fill in a capsule with
  4 pt sides; on the meeting cards' glass in system colors (`onGlass`). It marks what is still being tried out: after the
  titles of Words on screen, Rewrite by app, Offer to record when a call starts, Stop recording when the call ends and Tell the other speakers apart, at the end of the Meetings row of the
  sidebar, and in the reminder card's headline row. Not on the Meetings page's header, the recording bar, its notices or
  the settings search.
- Pop-up menu (`LookPopUp`): the choice and a chevron, at least 120 pt, as wide as its widest choice. Its menu is Murmeli's
  (4.3.3, #249): under the pop-up, left edges together, at least as wide, the chosen one checked and marked, the surface
  pressed while it is open. A click, Space and the up and down arrows open it, a press, drag and release chooses; a letter on
  the closed pop-up chooses the first choice with it, as macOS's does; Esc or a second click closes it and leaves the choice.
  VoiceOver reads a pop-up button with its value. Segments (`LookSegments`), switch (`LookSwitch`, 38 by 22 pt, no checkboxes), text and search field
  (`lookField()`, `LookSearchField`), a shortcut as key caps (`KeyCaps`) in one field (`ShortcutRecorder`): click it and press the
  new one, Esc cancels, ⌫ turns it off; Change, Use the standard shortcut and Remove are in its right-click menu and VoiceOver's
  actions, so nothing stands beside it and all fields end at the same edge. What is wrong with it stands under the row's name
  (#215, D-113).
- Slider (`LookSlider`, #231, D-125): a 4 pt track in the control fill, the part up to the knob in the accent's text value,
  a dot for each step (lighter on the filled part) and the switch's 18 pt white knob (`LookKnob`) with a 1 pt edge in the
  switch's off fill, so it stays visible on a white page (3:1, a unit test holds it). A click or a drag takes the nearest
  step, also as the first click in a window that isn't in front; after Tab the arrow keys move it a step and stop at its
  ends. VoiceOver reads macOS's slider with its name and value.
- A field in a table row (`RowField` with `RowFieldGround`, #231, D-125), the AppKit side of `lookField(inRow: true)`: while
  a Dictionary field is typed in, the page's ground with 8 pt corners and the focus ring draw behind it, 8 pt before and after
  its text, so the text stays where it is at rest; macOS's ring and the text editor's own ground are off. The placeholder is
  in the secondary text color.
- Focus ring: 2 pt in the accent color, 2 pt outside the control, only after Tab, an arrow, Home, End or a Page key, never
  after a click; a text field shows it whenever the cursor is in it.
- Rows of the Dictionary and Notes (`LookRowView`, #214, D-110) have the sidebar's grounds: light accent when chosen, stronger
  while the arrow keys choose, a 3.5 % fill of the text color under the pointer; their text keeps its color.
- An empty page or list (`EmptyPage`): a 32 pt symbol, a title, one line with the next step and at most one button, which is
  then the page's only main one. A search without a match says "Nothing found" (`NothingFound`).
- `murmeliLook()` sets them, the type and the text colors at the root of every window, page and popover.
Spacing comes from 4, 8, 12, 16, 24 and 32 pt; corners are 6 pt inside a control, 8 pt for controls and rows and 12 pt for
windows and grouped content; the pill keeps its own values (3). Gaps of 1 to 2 pt between the lines of one label, and the
statistics heatmap's cells, are type and chart measures, not spacing. Departure, kept: in dark mode the main button gets
darker under the pointer, since lighter takes white text below 4.5:1.
4.1.2. The rows are drawn by a form style of our own (`SettingsRowsStyle`, macOS 15 and later) around the shared controls;
macOS 14 keeps the grouped form with the same controls (#181, D-95; #213, D-108).
4.1.3. The accent color is Murmeli indigo, in two values: under white text (the main button, a switch that is on, macOS's
menus and alerts) #5B4FE0, in dark mode #6A5DF0, and alone (symbols, links, rings, bars) #5B4FE0, in dark mode the
lighter #978DFF. The first pair is the app's accent color in `Resources/Assets.xcassets`, named in Info.plist
(`NSAccentColorName`). A color of your own from System Settings replaces both at once, while Murmeli runs: the fill gets
darker until white text reads at 4.5:1, a light one such as yellow gets dark text, and a link moves until it can be read.
The selected sidebar row is a light tint of it (13 %, in dark mode 24 %, 8 pt corners) with its icon in the accent color
and its title in medium weight, not the system's full accent fill with white text. No border: while the arrow keys choose
it the tint is stronger (20 and 34 %), and only Increase Contrast adds a 1 pt edge (#181, D-96; #214, D-109).
4.1.4. Settings → General starts with the "Murmeli folder" section (#200, D-107): Folder with the path as secondary text,
Change… on one row (the path opens it in Finder), the sync switch, and behind the heading's info button what is in the folder, that
settings sync only when the folder is kept in step, and what syncs and what stays. Before a Murmeli folder is chosen, Folder reads "None yet",
two help lines say where the dictionary and the voice notes are now, and the row has "Move into the Murmeli folder…"
and Choose folder…; both ask first in a standard alert (Move, Cancel) that names what moves and warns about other Macs.
With another folder than `Documents/Murmeli` in use, the row under Folder has "Use the default folder…" (#233), which asks
the same; when the folder it goes to already has a dictionary, the alert says that one is used and yours stays.
After a move one help line says how many notes moved, in red when something stayed behind. A folder that can't be
reached shows a warning line. The setup assistant has a step "Your Murmeli folder" between the speech model and how to
dictate. A dictionary copy from a sync tool shows in the main window's Dictionary as a row with a symbol, its text, and Merge
and Show in Finder buttons.
4.1.5. Lists inside a settings page (`ListTable`, #215, D-112; the languages, the apps and the websites): the section's heading with
its one Add button at the right end, below it a box with a hairline and 12 pt corners, a header row of 34 pt in 12 pt text and
rows of 46 pt: the icon (24 pt; a website's own icon once loaded, the `globe` until then and without one, #237, D-123; a
dark mark on clear room sits on a light rounded plate on a dark ground, a light mark on a dark plate on a light ground, so it
never vanishes: a departure from showing an icon as it is),
the name in medium weight, its menu and a … button. As long as its entries: the page
scrolls, never the box. Add language and Add app open Murmeli's menu under the button, left edges together (All languages and Other app… last
behind a divider; typing a name's first letters moves to it), Add website adds a last row
with its field focused: Return saves it, an invalid address or one that already has a rule says why in red under the field and
keeps the text, Esc, Return in the empty field or leaving the page drops the row. A new row comes into view. Remove is in the …
button, in the right-click menu and on the Delete key of the row clicked or reached with Tab; the last language can't be
removed. Empty, the box has one line that says what an entry does. While rewriting is off its two lists and the voice notes
style can't be changed: their styles and buttons are dimmed as every control that is off, the names and icons stay at full strength.
4.2. While a Murmeli window is open, Murmeli has a Dock icon and the standard app, Edit and Window menus (D-76); the
sidebar's Meetings row ends with the Beta tag (#267), its name always whole beside it;
otherwise only its menu bar icon. The setup assistant and the main window use the same controls; the assistant's step title is 30 pt bold. The setup
assistant (#239, D-127) is one page on `surfaceContent` up to the window's top, under a clear title bar without a toolbar, the
window's buttons on that ground; 540 × 568 pt in all. A step starts 56 pt from the top and 32 pt from the sides: a 30 pt
symbol in the accent (the filled marmot on the last step), the title, one or two lines in secondary text, then its content.
Permission, model and folder rows are Settings rows between hairlines, with no box; Allow… stays a normal button there, so
Continue is the screen's one main button. A 62 pt bar over a hairline holds Back, the step dots and Continue. "How to
dictate" shows the pill on the stand-in desktop (`StageBackdrop`, the design system's setup backdrop), a card with 12 pt
corners and the assistant's only gradient. The main window (#118; #214, D-109) is two flat columns up to the window's top, a hairline between them:
the sidebar (216 pt, `surfaceWindow`) and the page (`surfaceContent`). No window title, no toolbar, no bottom bar; the
window's buttons sit in the sidebar's first 52 pt, and the sidebar always shows. Its rows are 32 pt high with a 14 pt SF
Symbol, 10 pt, and the name: History, Notes, Meetings (`person.2`, #240, D-122), Dictionary and Statistics, and Settings at the bottom. The settings' own
sidebar (4.1) has a search field above its pages (#181, D-97: while something is typed the sidebar lists the matching
settings, title over page and section in gray, or "No settings found"; a click opens the page with the row in view, lit
for a moment in a light accent tint).
4.2.1. The page's header (`PageHeader`, the design system's Page header) is the same on all five pages: the page's name,
24 pt semibold, 28 pt from the window's top and 32 pt from the page's sides; on its right the search (200 pt, down to
140 pt in a small window) and at most one main button; where needed a second line 16 pt below, with segments or a filter
on the left and a … menu on the right for what concerns the whole list. It stays while the page scrolls, a hairline shows
once content is beneath, and its empty parts move the window, as the sidebar's top does. What can't act is off, not
missing. History has the search, "Keep dictations" (#182, D-90; a shorter time that would delete dictations asks first, #290, D-152) and a menu with Export history… and Clear history… (#113).
In Notes the header is the list's, with New note and the search under the name; what you do with the note (Dictate, Share,
Delete) is at the note's top right. Departure, kept: in the Dictionary the line under the header is the table's own, under
its column titles.
The Dictionary (4.3) shows no settings page of its own: its two switches and the word boost line are the "Words" section of
Settings → Dictation, and its folder is chosen in Settings → General.
Departure (#135, D-67): the history and the notes list are not SwiftUI `List`s, which warn from about 400 rows. The
notes are an AppKit table; the history is a lazy stack, its day headers (13 pt semibold, secondary text) pinned on the page's
ground, with a line between rows that starts at the text's edge and a light ground under the pointer that reaches 12 pt past
the text. Each history row (#162, D-85) starts with the icon of the app the dictation went
to, 24 pt, level with the first line of text and 12 pt before it; an entry whose app is unknown, older than #162 or
no longer installed shows the system's generic app icon in the same place, so every row's text starts at the same
position. The icon is hidden from VoiceOver, which reads the app's name in the details line. That second line reads time, app and, for a translated dictation, its languages: "14:05 · Mail ·
German → English" (D-159).
4.3. The Dictionary (#198, D-105) is the design system's Word list: one table that takes all the height of the
section, an AppKit table (D-67) with 40 pt rows, a hairline under each, no border, no alternating rows and nothing drawn below the
last one, a header row (32 pt, 12 pt gray text on the page's ground) whose titles sort, numbers right-aligned in tabular figures and "Never" in secondary text. Words show the word
(with a quiet pill "From your corrections" for words from corrections, also on replacements), Used and Last used; replacements
what the model writes and what is written instead; snippets the phrase and the text's first line. Words,
Replacements and Snippets are segments on the header's second line, with the info button; the search and the main button
Add word (Add replacement, Add snippet) are right of the name. Add opens an empty row at the top, next to the button, with its field
focused ("New word") in the field look of 4.1.1, as is every edit in place; Return there saves it and opens the next one, and
Return in an empty one ends it. The columns other than the first keep their least width, and the first takes the rest; "Write
instead" is wide enough for its placeholder ("Empty removes it") in every language at the main window's default size. A
double-click or Return edits a row in place, Return saves, Esc cancels, Tab goes to a replacement's second field; a
refused entry keeps what was typed and says why in a popover at the row. A snippet's text is edited in a popover at
its row with Cancel and Save. Delete removes the selected rows, with Undo (4.3.2). Empty, each list shows the Empty
state with its own text and Add button; a search without match says so. Under the table a line says the count ("142 words ·
23 added from your corrections"). The header's … menu, a row menu (4.3.3), has Import… and Export…, the vocabulary packs under their section title,
each one item with its word count and a checkmark when on (#110, D-68, #236), then Open dictionary file and Show in Finder. Another Mac's copy and a folder that can't be reached or a
read-only file show as a line above the table. Turning a pack on opens a sheet with every word of the pack, Cancel
(Escape) and Add (Return); turning it off removes it.
4.3.1. Notes (#199, D-106; the design system's Notes): the list on the left, 460 pt wide unless you drag its edge (200 to
480 pt, the note keeping at least 320 pt; a double-click puts 460 pt back, #229, D-120, #276, D-137), each row the note's first line in
medium weight on one line and its date and the start of its text in secondary text below, a note still in iCloud its file's name
and "Not downloaded yet", and beside the list `icloud.and.arrow.down` with what happens next, until macOS has loaded it (#285, D-148); the selected note on the right,
always editable, with no edit mode, Save or Cancel. Meetings (#240, D-122) is the same page for the recorded meetings of
the notes folder, which Notes leaves out: Record meeting… (`record.circle`, Stop meeting with `stop.circle` while one records or
saves) in place of New note, "No meetings yet" with Record meeting… when there are none, and the list never narrower than its
header needs (more than 200 pt for "Besprechungen"). A meeting reads like a note (#272, D-138): its title without a sign and
each speaker's name in bold, without signs, the time and words after it in body text. While a meeting records, its note
grows after each pause once 15 s were said (at most 30 s later), follows the new text while its end is in view, and can't be edited, with one line
above it in secondary help text: "Recording. You can edit the transcript after the meeting." (#275, D-139). Its first line is the title, semibold 20 pt, its text 14 pt on 22 pt lines as wide as the note, 40 pt
from its sides (#229, D-120); Markdown is styled while you type (headings 20, 17, 16 and 14 pt, all semibold, bold, italic, struck through, code monospaced, quotes in secondary text)
with its signs kept in secondary text. Under the text one line in secondary help text: "Saved" and the folder as a
link to Finder, or in red why the note couldn't be saved, or that it changed elsewhere and your text became a new note.
New note (`square.and.pencil`) and the search are in the list's header; Dictate into this note (`mic`; `mic.fill` on the
light accent and "Stop dictating" while it runs), Share (`square.and.arrow.up`, the system share menu) and Delete
(`trash`) at the note's top right. Empty, the section says how to dictate a note with your shortcut or write one, with a New note
button; none or several selected say so in an empty state.
4.3.2. Deleting (#216, D-114, the design system's Undo message): a word, a dictation, a note, or a language, app or website in
the settings goes at once, without a question. A message at the page's bottom center (`UndoMessages`, 40 pt high, raised, 20 pt from the
edge) says what went, with Undo, or, on up to two lines without a button, that a dictionary word is also an ordinary one (#290), for 8 s and as long as the pointer, the keyboard or VoiceOver is on it; a new one replaces it, and
VoiceOver reads it out. ⌘Z does
the same, also later, until you leave the page or close the window. A question comes only where there is no way back: Clear
history…, a shorter "Keep dictations" that would delete some (#290, D-152), Reset statistics… and Remove model…. Two more
come before leaving something unsaved, not when deleting: a meeting's transcript that isn't saved (D-143), and a note that
couldn't be saved, with Stay and Leave anyway (D-106).
4.3.3. The row menu (#216, D-115, the design system's Row menu; `RowMenu`): in every list a right-click anywhere on a row, also on a
dictation's text, opens one menu: Edit, Copy and Delete for a dictionary entry, Copy and Delete for a dictation, Show in Finder, Share…
and Delete for a note, Remove for a language, an app or a website. The last one is behind a divider, in the danger color, and the keys that do the same are shown at the right (#236, #228, D-128).
The menu is Murmeli's own (`LookMenu`, the design system's Menu): a card on the raised surface with 12 pt corners and the Undo
message's shadow, 6 pt inside, as wide as its longest item and at least 160 pt (a pop-up's under it, left edges together,
at least as wide as the pop-up, the marker across the whole width, #249); items 30 pt high in body text, section titles in
caption semibold secondary, a checkmark in the accent. The item under the pointer or chosen with the keys has the light accent behind
it and keeps its text color, made only as much lighter or darker as 4.5:1 needs (a bright personal accent in dark mode); an item that
is off is at 45 % and does nothing. It opens at the pointer for a right-click and under the … button with right edges together, above
or moved sideways at a screen's edge, and scrolls when taller than the screen. The arrows, Home, End, typing, Return, Space and Esc
work as in macOS's menus; a click outside (also in another app), the wheel outside, another app coming in front or a moved window
closes it; press, drag and release runs an item. It never takes the keyboard or activates Murmeli; VoiceOver reads a menu of menu
items, says when it opens and each item the keys reach, and VoiceOver's "show menu" on a row opens it. The … button (secondary color, at the row's right end; 26 pt in a table's rows, the symbol button's size elsewhere) opens the
same menu; it shows under the pointer and on the chosen row, always in the settings, and its place stays free, so no text moves. A
right-click chooses the row and leaves the keyboard where it was; on one of several chosen rows the menu acts on all and says how many.
In the History a click or the arrow keys choose a dictation, Delete deletes it and ⌘C copies it, unless you marked a part of a text by
dragging or a double or triple click. Copy is off for a replacement that removes words, and "Copied" never covers a message with Undo.
4.4. Symbols are SF Symbols at the weight of the text next to them
([SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols)).

4.5. File transcripts (#117, D-78): a standard window per file, titled with the file's name; while it runs a
headline, a linear progress bar with the percentage in secondary text and Cancel (Esc); when done the transcript in a
selectable text view with Copy and, as the main button, Save as Markdown… (⌘S) at the bottom right;
a failure as a warning symbol with the reason, and Try again where trying again can help. No color of its own.

4.6. Meetings (#112, D-82), the design system's MeetingBar: a borderless, non-activating panel that floats at the top
centre of the screen and can be dragged by its background, so the call keeps the focus. The panel takes its content's
size and keeps its top edge when that size changes, inside the screen's visible part (#225, D-117). The capsule's or card's
top sits 8 pt below the menu bar (#265, the owner's "a little distance that looks natural"); the panel's padding is 8 pt
above its content, for the glass's shadow before macOS 26, and 16 pt on the other sides. Before every meeting a
reminder card in glass, one row like the recording capsule and as high (#311, D-164): the marmot on its 30 pt circle, "Let everyone know you are recording"
as the headline with the Beta tag at its end (#267), below it in help text the app it will record or "Only your microphone" (a mini
spinner until Murmeli knows, with play off for at most 3 s), then two 30 pt circles: play on the accent fill (Return, "Start recording" for VoiceOver, "In
some places everyone has to agree first." as its help) and close on gray (Esc). An error stands below the row in the danger color, wrapped at 340 pt. While recording, a 44 pt capsule in glass, as high as the dictation pill (#265), growing only for a longer message: 30 pt
circles with 7 pt around them, the clock at 14 pt: the marmot on a neutral gray circle (never
red), the clock in tabular figures, the dictation pill's listening wave, as smooth (#274: the louder of the microphone and the app at the microphone's pace, up to 60 frames a second; still and dimmed while paused, still with Reduce Motion), Pause or
Resume on a gray circle and Stop on the state-recording red, the only red. Notices sit below in small glass cards, as wide as their text up to 340 pt, where they wrap; a failure's or an empty meeting's message wraps at 280 pt in the capsule, which grows for it (`WrapWidth`, #265).
After Stop the capsule says it is saving, then "Transcript saved in Meetings." with Open, which shows the meeting in the main
window's Meetings page (#240), and Close, and hides
after 20 s; a failure says why, with Close and, while the transcript isn't saved, Save again (blue)
and Copy transcript, one above the other (#281). A meeting without a transcript says why in the capsule
(#262, D-133), wrapped at 280 pt: "Your microphone sent no sound." with Open System Settings (Sound), "Sound was heard, but
no words could be made out.", or "Nothing was said."; a microphone that sent only silence for 30 s gets a notice card.
A notice's button sits below its text, so neither is cut in a longer language. When a call starts in a meeting app, or in any other app while a camera is on, the same reminder card
appears by itself, with that app chosen (#226, D-119, D-163): it doesn't take the keys, so typing, Return and Esc stay with the call
and its buttons answer it with a click, and it goes away when the call ends unless you clicked it. When the call ends the
meeting stops by itself and a notice card says so (#264, D-135); when that isn't sure, a notice card asks "The call seems
to be over. Stop recording?" or "It has been quiet for a while. Stop recording?" with Stop and Keep recording side by
side below the text, in the same small glass card, without a keyboard shortcut, so the keys stay with the call.
4.6.1. Departures, kept: the reminder is a row like the bar instead of the design's larger card (#311); the unfolding live transcript, the summarizing shimmer and the decisions view come
with later parts of #112.
4.6.2. Speakers (#112, D-83): in Settings → General → Meetings (#311, D-164), on macOS 15 or later, a switch "Tell the other speakers apart" with a
caption in help text only while the model is not there: its size before it downloads, the download, or that it failed;
once the model is there the switch has none (#225). After Stop the capsule
says "Telling the speakers apart…" with a small spinner; when the transcript has speakers, the saved capsule adds
"Name speakers…" next to Open. That opens a card in glass (16 pt corners) under the bar: "Who spoke?" as the headline,
one text field per speaker with "Speaker 1" and so on as placeholder, then Cancel (Esc) and Save (Return, the
prominent accent button). Departure, kept: the design system has no speaker view yet; this follows its card and
button rules.

## 5. Text
HIG: [Writing](https://developer.apple.com/design/human-interface-guidelines/writing), read on 2026-12-09: pick a
capitalization style per element and keep it.
5.1. Sentence case everywhere: titles, buttons, menus, labels (CLAUDE.md, Conventions).
5.2. English, translated into German (no ß, informal "du"), French ("vous"), Italian ("tu") and Spanish ("tú");
every string in `Resources/Localizable.xcstrings`, checked by `scripts/check-translations.swift`.
5.3. Short and plain: say what happens, not how it works; a message says what to do next ("Allow microphone access,
then try again"). No possessive brand names ("Apple's"), no emoji in the interface.

## 6. Accessibility
HIG: [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), read on
2026-12-09.
6.1. Text sizes (`LookText`, #213): body 14 pt, a row's title 14 pt medium, help 13 pt, captions 12 pt medium, a section
16 pt semibold, a page's title 24 pt semibold, a figure 30 pt semibold (#227) and the setup assistant's step title 30 pt bold
(the step symbol is 30 pt too). macOS's minimum is 10 pt.
6.2. Contrast at least 4.5:1 for text, in light and dark mode, at rest and under the pointer, also with an accent color of
your own: a unit test computes it for the colors of `DesignColor`, also for Murmeli's own menu, whose text on the marked item
is made only as much lighter or darker as it needs (`DesignColor.onMarkedMenuItem`, #228). macOS's menus and the pill use
system colors, and so does text on the meeting cards' glass, since these adapt to what is behind them.
6.3. Never color alone: every state of the pill also has a symbol or words (a microphone, a stop square under the
pointer, a checkmark, a message).
6.4. Reduce Motion is followed in the pill (3.4). The UI checks (`Murmeli demo check`) read every pane's controls
and labels in five languages.
6.5. VoiceOver reads the pill's messages while another app is in front, never while the microphone listens (#290, D-152); the
menu bar icon's name is "Murmeli" and what it does now.

## 7. Known departures and open points
7.1. The recording dot in the menu bar is red, so that icon is not a template image while you dictate; the marmot
is drawn in the menu bar's text color instead (D-22). A deliberate departure from 2.2, chosen by the owner.
7.2. `OverlayPalette` uses fixed colors, not system colors, so they don't adapt to Increase Contrast, except the
listening light's symbol and halo (3.2.1). Kept on
purpose (owner's decision, 2026-12-09): the pill is Murmeli's own look and gives the app its character. A change to
these colors keeps text contrast at the levels of 6.2, since the text itself stays `.primary`.
7.3. On a second display the system draws a copy of the menu bar icon; while recording, the marmot there may keep
the main display's text color when the two menu bars differ (light and dark). Not tested.

## 8. The marmot
Decided by the owner on 2026-12-11 (#130, D-69): variant "A4", a calm side profile of an upright marmot that whistles,
the whistle drawn as three waveform bars. The SVGs in `docs/design/` are the reference: `scripts/make-icon.sh`
renders the icon from them, and the code that draws the marmot in the app (`Marmot` in MurmeliKit: the menu bar, the
setup assistant, the empty history, the meeting reminder and the meeting bar) uses the same profile (D-75).
8.1. Rules: no face, expression or cartoon, the eye is one dot; the figure is one flat color and only the whistle
carries the gradient; drawn in code in this repository, no outside or AI-generated artwork.
8.2. App icon (`icon-light.svg`, `icon-dark.svg`): head and shoulders inside the rounded tile, the body runs off its
bottom edge. From 64 px up three bars and the eye; at 32 and 16 px one bar, no eye and a slightly larger ear
(`icon-small-*.svg`). A light and a dark icon chosen by the system's appearance need an Icon Composer `.icon` file
compiled by `actool` (macOS 26 and later); with today's `.icns` there is one icon, see 9.1.
8.3. Colors, light and dark:

| Token | Light | Dark | Use |
|---|---|---|---|
| Tile, top | `#FFFFFF` | `#23264A` | Icon background gradient |
| Tile, bottom | `#E6E8F4` | `#0C0E1E` | Icon background gradient |
| Figure | `#2E2A5C` | `#D9D4FF` | The marmot |
| Whistle | `#2BA6DE` `#6253E6` `#E2478F` | `#4DC7FF` `#786BFF` `#FF5C9E` | The three bars; dark equals `OverlayPalette` |

8.4. Where it appears: the app icon, the setup assistant's last step (filled figure; it has no welcome step, D-75), and the history's
"No dictations yet" (`marmot-line.svg`, one color, the app's secondary text color, 60 × 64 pt in place of the empty
page's symbol), and the filled figure on the meeting reminder's card and in the meeting bar (4.6). Never in settings panes, menus
or alerts.
8.5. The menu bar icon is the marmot's head and shoulders (decided by the owner on 2026-12-13, #183, D-94, in place
of D-73's profile with two whistle bars, whose cut-off bottom and bars looked crooked): the filled figure inside a
circle around its head, so the bottom is round, no bars, one color, as a template image
(`docs/design/marmot-menubar.svg`, the eye a cut-out in the real icon, left out without Retina as 8.2 says for small
sizes), the badges of 2.4 in the same corner, no animation. Rejected in the same comparison: the marmot cut out of a
filled circle (the badge hid its face in five of six states), the whole figure sitting (too narrow, the badge took
its body) and the whole figure with two round sound waves.

## 9. Proposals
Drawn on the owner's design canvas on 2026-12-11; each needs the owner's decision before it is built, unless it says
it is decided.
9.1. Light and dark app icon through an Icon Composer `.icon` file and `actool` in `scripts/build-app.sh`; untested
whether that works without an Xcode project. macOS 14 and 15 keep one icon.
9.2. The marmot in the pill (3) in place of the round status light: the profile in the figure color stands at the
pill's left edge and faces the waveform, so the voice reads as its whistle; the pill stays sized to its content and
the live text stays in its own glass above. It stands up on start, stays still while listening and transcribing,
tilts its head 7 degrees every 2 s while rewriting, and ducks below the edge before the green check. The red dot
stays only in the menu bar (2.4). Reduce Motion turns each move into the 0.2 s fade of 3.4. Touches 1.2, 6.3 and 7.2.
9.3. Settings as a sidebar window: built in #157 (D-70), now 4.1 to 4.1.3.
9.4. Meeting transcription (#112): the floating bar and the reminder before Start are built, now 4.6. Still open: the
live transcript with speaker names unfolding below the bar, and the summary after Stop with the rewriting shimmer.
