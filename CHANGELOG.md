# Changelog

All notable changes to Murmeli are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Push to talk can translate: choose a second key under Settings → Dictation → "Translate while talking", and
  holding it along with push to talk translates that dictation.
- The history and "Export history…" mark a translated dictation with its languages, such as "German → English".

### Changed
- Settings → Languages shows each language pair for translation with its state: downloaded, to download, or
  downloading (with a spinner, as macOS names no progress). A download shows until it is done, also after you left the page,
  and a wrong "not installed" from macOS no longer brings its button back (#306).
- Paste last dictation and Read aloud, pressed while the last dictation is still being written, say so on the pill, as the
  other shortcuts do (#305).
- The meeting reminder appears by itself only in meeting apps, and in other apps while a camera is on: no longer for a voice
  chat with an assistant or right after a dictation (#310). A browser meeting with the camera off starts from the menu.
- The meeting reminder is much smaller: one row with a play button. Murmeli recognizes the app to record by itself, and "Tell the
  other speakers apart" is now in Settings → General (#311).

### Fixed
- Murmeli's shortcuts work with the push-to-talk key as well: right ⌥ with ⇧ and T, for example, starts a translation instead
  of a push-to-talk dictation. Pressed later than a second into a dictation, the dictation goes on (#305).

## [1.2.0] - 2026-12-23

### Added
- Statistics: the words per day chart has a scale and the days under its bars (#290).
- VoiceOver reads the pill's messages, and the menu bar icon's name says what Murmeli does now (#290).
- Adding a dictionary word that is also an ordinary word, such as "IT", says that Murmeli now always writes it this way (#290).
- Esc cancels a dictation also while it is transcribed, rewritten or translated; when a transcription fails, a click on the pill or
  "Transcribe again" in the menu bar menu tries the same recording again for five minutes; the pill says 30 seconds before a
  recording reaches 10 minutes that it will end; the display stays on while a meeting records (#289).
- The pill can be at the bottom, the top, the left or the right of the screen: drag it there and it snaps to that
  edge's centre, or choose "Pill position" in Settings → General. Each Mac keeps its own place; at the top the live text
  shows below the pill (#263).
- A meeting (beta) stops by itself when its call ends: the call's app lets go of the microphone and closes its sound, or
  quits. When Murmeli isn't sure (the app keeps its sound open, or nothing was said for five minutes) it asks "Stop
  recording?" with Stop and Keep recording, and stops after two minutes without an answer. Turn it off with "Stop
  recording when the call ends" in Settings → General (#264).
- A click on the pill stops the recording, as the shortcut does: a dictation, a voice note, a translation or dictating
  into a note. Under the pointer its microphone turns into a stop square; the app you type in keeps the focus (#230).
- Settings → Rewriting: a website's row shows its site's icon, loaded from that website while rewriting is on and kept
  on your Mac until you remove the rule; local names and IP addresses keep the globe (#237).
- The meeting reminder (beta) appears by itself when a call starts in another app (microphone and sound for a few seconds),
  with that app chosen, leaving the keyboard to the call; it goes away when the call ends and comes once per call.
  Nothing records until you click Start recording. On by default, "Offer to record when a call starts" in Settings →
  General turns it off (#226).
- Meetings (beta), a page of the main window: your recorded meetings, newest first, to read, edit, search, share and delete
  like notes, with Record meeting… and Stop meeting at the top; Notes no longer lists them. A meeting being recorded
  appears at once and grows, and Open in the bar shows it there (#240).
- Settings → General: "Use the default folder…" goes back to `Documents/Murmeli` from another Murmeli folder, asking
  first like a move (#233).
- Settings → Rewriting: the info buttons of Apps, Websites and Voice notes explain each style, what it changes and what
  it keeps, with an example for Short, Precise and Developer (#238).
- Notes: drag the edge between the list and the note to make the list wider or narrower (200 to 480 pt); a
  double-click puts it back (#229).
- One Murmeli folder, `Documents/Murmeli`, for the dictionary, the voice notes and the synced settings, chosen once
  at the top of Settings → General; "Move into the Murmeli folder…" takes an existing installation's files along
  (#200).
- Notes like a notebook: always editable, saved as you type and when you leave a note, the first line is the title
  in the list and the file name, Markdown styled as you type, search, Share and Delete, and each
  row shows the start of the note (#199).
- Dictate into this note: a microphone button in Notes puts what you say at the cursor of the note shown (#199).
- Dictionary as one table that fills the window: Words, Replacements and Snippets, search and Add word above it, rows
  edited in place, several rows deleted at once with ⌘Z to bring them back, and the packs, Import… and Export… in a
  … menu (#198).
- Settings → Rewriting: a website is added in place in the list instead of a sheet (#198).
- Read aloud: a voice of your choice per language in Settings → Languages, with a sample to listen to and a speed
  slider; without a choice the most natural installed voice reads, Premium before Enhanced before a plain one, and
  Get voices… opens where macOS downloads its free natural voices (#202).
- The history shows the icon of the app each dictation went to, so you find an entry at a glance; older entries
  and apps that are gone show a neutral app icon (#162).
- Record meeting… in the menu (beta, marked so in the menu, the sidebar, the reminder and Settings → General): after a reminder to tell the others, Murmeli records your microphone as "Me" and,
  on macOS 14.2 or later, the call app's sound as "Others", transcribes both while the meeting runs and saves the
  transcript as Markdown in your notes folder. A small floating bar shows the time with Pause and Stop; two hours,
  a screen lock or quitting stop and save it. The sound is never saved or sent (#112).
- Meetings (beta) can tell the others apart (macOS 15 or later): turn on Tell the other speakers apart on the reminder (downloads a 35 MB
  speaker model once). After Stop the transcript names Speaker 1, Speaker 2 and so on, and Name speakers… puts
  names in their place (#112).
- Transcribe files: Transcribe file… in the menu, a drop on the menu bar icon, Finder's Transcribe with Murmeli and Open With transcribe audio and video files on your Mac into a window, to copy or save as Markdown (#117).
- Notes in the main window: select a note to read it formatted, edit its Markdown and save it to the same file, or write a new note there, titled from its content by the rewriting model when it is on (#147).
- Sync between Macs: with the dictionary in a folder you chose (iCloud Drive or any synced folder), Settings →
  General can sync your settings through it too; a dictionary copy a sync tool kept is merged on request (#121).
- Read aloud: a shortcut (off until you set it, ⌥⇧S suggested) reads the text you selected in any app with macOS's
  own voices, in the text's language; press it again or Esc to stop. Password fields and apps are never read (#132).
- Vocabulary packs: the box button next to Words and names in the dictionary adds "Developer terms", 126 English names of tools, languages and
  formats that Murmeli then listens for and spells as written, without putting them in your word list (#110).
- Clean-up: an English "like" or "you know" between commas, "So," at the start of a sentence ("Also," outside English) and a small word said twice ("the the", "ist ist") are removed (#123).
- Numbered lists: say "numbered list" on its own, then "first", "second" … before each item, for one line per item; with rewriting on, a rewrite that loses the lines is not used (#120).
- Spoken punctuation: say "comma", "period", "question mark", "exclamation mark" or "colon" on its own, between pauses, in any of the five languages, for the sign (#120).
- Rewriting: a precise style that writes complete, unambiguous full sentences in your form of address; it is no legal review (#116).
- Rewriting, developer style: a file name said without "dot" ("open main ts") is written as the file name (#122).
- Rewriting, developer style in AI editors: file names and paths come out as file references ("check @main.ts";
  "#main.ts" in VS Code), except inside a spoken command (#140).
- Dictionary import and export: "Export…" in the dictionary saves your words, replacements and snippets as
  one text file in the dictionary's format, "Import…" adds the entries of such a file that your dictionary doesn't
  have yet, after showing how many are new and how many already there (#110).
- Snippets: store a text such as your email address or signature with a phrase in the dictionary, and say
  the phrase on its own to paste the text exactly as written, with its line breaks; `{date}` and `{time}` are filled
  in. Inside a sentence the phrase stays as you said it (#108).
- Export history: "Export history…" in the History section saves every kept dictation,
  grouped by day with time and app, as one Markdown file where you choose. The file is a copy that the history's
  retention never deletes (#113).
- A main window: "Open Murmeli…" in the menu bar menu opens your history, your voice notes and your statistics in
  one window with a sidebar. Double-click a note to open it. The history window and the Statistics pane in Settings
  are now sections of it; Settings stay their own window and Murmeli stays a menu bar app (#118).
- The dictionary shows how often each word came out in a dictation and each replacement was applied,
  and when last; click a column title to sort. Only counts and dates are kept, on this Mac; Reset statistics
  clears them too (#109).
- Words on screen (beta) reads the whole screen: besides the window you dictate into, the other windows you
  can see count too, the one you dictate into first. A known word right before a version number, such as
  Haiku in "Haiku 5.5", now counts as a name (#104).
- Translation (macOS 26 or later): a translate shortcut of its own in Settings → Dictation, off until you set it
  (⌥⇧T suggested, #201). Press it, speak, press again, and the dictation is pasted in the language chosen in Settings →
  Languages (English, German, French or Italian, #201), translated on your Mac with the Apple
  Translation framework. A translation that changes a number, a name, a time, a warning or a condition is pasted as
  you said it, and the pill says so (#65).
- A setup assistant on the first launch: it asks for the microphone and Accessibility, shows the speech model
  downloading and how to dictate, one step at a time. Every step can be skipped, and the window comes back by
  itself once you allow a permission in System Settings. Settings → About has "Show tutorial" to see how to
  dictate again (#125).
- Rewriting: a developer style (beta). Your wording stays; commands, flags, paths, file names, library names
  and code identifiers come out the way developers type them ("dash dash force" becomes --force, "Swift
  sechs" becomes Swift 6), in German, French, Italian and English. Check commands before you run them: it
  got the expected terms right in about nine of ten test dictations (#80).
- Voice notes: a fourth shortcut (Settings → Dictation, off until you set it, ⌥⇧N suggested) saves what you
  say as a Markdown file in Documents/Murmeli Notes or a folder you choose, named with the date, the time and
  a short title. With rewriting on, the language model on your Mac writes the title and can rewrite notes in a
  style set in Settings → Rewriting; otherwise the title is the first words. Nothing is pasted and notes
  don't go to the history; the menu has Open last note and Show notes folder (#85).
- Words from corrections (on by default, Settings → Dictation, #182): a word or short name you correct
  by hand twice right after dictating it goes into your dictionary by itself, marked ✨ with a button that
  removes it; the menu says how many were added. Only the word pairs are kept, for 30 days; the text of
  the field is read through Accessibility, kept in memory and never stored, and never from password fields
  or password apps (#77).
- A third shortcut, "Paste last dictation" (Settings → Dictation, off until you set it, ⌥⇧V suggested),
  pastes your last dictation again where the cursor is. "Copy last dictation" in the menu now also works
  after a restart, from the history (#76).
- "Mute sound while dictating" (Settings → Dictation, on by default): music and videos go quiet while
  you dictate and come back afterwards; an output you had muted stays muted (#74).
- Settings → Rewriting says that a rewrite adds about a second and that the first one after 10 minutes
  without rewriting can take a moment longer (#81).
- Rewriting rules for websites (Settings → Rewriting → Websites): in a browser, a rule like
  "mail.google.com: formal" wins over the browser's rule and covers subdomains. Only the page's host is
  read, to pick the rule, and never kept (#79).

### Changed
- History: a shorter "Keep dictations" asks before it deletes dictations and says how many (#290).
- Shortcuts that other apps need, such as ⌘V, ⌘Q or ⇧A, are refused; one you set before stays until you change it (#290).
- A new installation downloads the speech models at a fixed version; installed models stay as they are.
- In a folder you choose, the dictionary, the notes and the settings files are only used when they are regular files, not links
  to files elsewhere. If your dictionary there is a link, put the file itself in its place; the Dictionary page says so. A linked
  dictionary in Murmeli's own folder works as before.
- The app no longer has command-line tools (`Murmeli transcribe` and others); they are in a build of their own for development.
- At the left or right edge of the screen the pill stands upright, with what you say shown beside it (#273).
- The meeting bar's waveform moves as smoothly as the dictation pill's, with the same wave (#274).
- While a meeting records, its note on the Meetings page shows what was said at the first pause after 15 seconds instead
  of every 30 seconds, and scrolls along with it; the words come out a little more accurately too. It can be edited once
  the meeting is over (#275).
- A meeting's transcript looks like your notes: the title without "#" and each speaker's name in bold, without
  asterisks. Meetings recorded before are shown the same way; their files change only when you edit them (#272).
- The main window opens larger, and the list of notes and meetings is wider, so a meeting's title shows whole (#276).
- The meeting bar is smaller and closer to the menu bar: as high as the dictation pill, 8 pt below the menu bar; a
  longer message makes it taller instead of being cut, and a note's third line is no longer cut (#265).
- A right-click on a row, a row's … button and a shortcut field's right-click open Murmeli's own menu, in the app's look:
  the item under the pointer on the light accent, Delete in red, the keys at the right, and the arrows, typing, Return and Esc
  as before (#228).
- The … menus of the History and the settings, Add language and Add app open the same menu in Murmeli's look (#248).
- Pop-up menus open the same menu, under the pop-up with the chosen one checked (#249).
- The read aloud speed in Settings → Languages is a slider in Murmeli's look, with a dot for each of its seven steps, and
  a new or edited entry in the Dictionary is typed in Murmeli's text field instead of a bare field in a rectangular frame.
  A replacement's "Write instead" column shows its hint in full, and switching lists in a wide window no longer pushes the
  last columns out of view once the window gets smaller (#231).
- Settings pages start under their title, as the app's other pages do, and grow with the window up to 900 pt (#232).
- A note's text uses the note's whole width, 40 pt from its sides, instead of stopping at about 66 characters (#229).
- German's spelling choices in Settings → Languages are named by country: "Germany, Austria: ß, 30.000" and
  "Switzerland: ss, 30'000" (#235).
- A new installation starts with a shortcut for every action: ⌥⇧V pastes the last dictation, ⌥⇧T translates (macOS 26)
  and ⌥⇧S reads the selection aloud; an existing installation keeps the shortcuts it has (#234).
- The main window is calmer: History, Notes, Dictionary and Statistics share one header on a white page, with no gray bars
  above or below, and the sidebar is one flat tone without a border on the chosen section. The sidebar always shows (#214).
- Lists are easier to read: taller rows in the Dictionary, a light selection that keeps the text readable, bigger type in a
  note, and one look for every empty page. A new word opens at the top of the list, and Return opens the next one (#214).
- Settings are shorter: every setting says in a line or two what it does, with the rest behind an info button, in a column in the
  window's middle. General is sorted into Writing, While you dictate and App, About shows when Murmeli last looked for an
  update, and removing the rewriting model asks first (#215).
- Languages, apps and websites in the settings are lists as long as their entries, with Add at the heading and Remove in each
  row's … button, by right-click or with the Delete key. Add app offers every installed app, not only the running ones, and
  "All languages" is a choice of its own. While rewriting is off, its rules and the voice notes style can be read but not
  changed (#215).
- Shortcuts are one field each, all ending at the same edge. Change, the standard shortcut and Remove are in the field's right-click
  menu, the standard shortcut is no longer taken twice, and a single key says when it needs Accessibility access (#215).
- Deleting a word, a dictation or a note, or removing a language, app or website, shows a message with Undo, and ⌘Z brings it back
  until you leave the page. A word comes back with its counts, a note from the Trash with the last words you typed. A deleted word
  from your corrections isn't added again for 30 days (#216).
- Every list has the same menu, by right-click or with the row's … button: Edit, Copy and Delete in the Dictionary, Copy and
  Delete in the History, Show in Finder, Share and Delete in Notes. With several rows chosen it acts on all of them. In the
  History a click or the arrow keys choose a dictation, Delete deletes it and ⌘C copies it (#216).
- One look for every control: flat buttons, pop-up menus, switches, segments and text fields in the same size, color and
  type in all windows, light and dark; switches instead of checkboxes; a focus ring only when you use the keyboard, no
  longer after a click; your own accent color is followed while Murmeli runs and always stays readable (#213).
- Translation writes in German, French or Italian too, chosen under Translate into, which moved to Settings →
  Languages; the suggested translate shortcut is ⌥⇧T, and a shortcut you set before stays (#201).
- Statistics as the design system draws them: the period in the toolbar (7 days, 30 days, Year, All), four tiles with
  the change on the period before and how much faster than typing, the words per day as bars, and Reset in a
  bottom bar; the typing speed moved to Settings → General (#203).
- Settings open as their own view of the main window, from Settings at the bottom of the sidebar, on a white page;
  "‹ Murmeli", Esc or ⌘[ go back. Each section's name is now the window title (#197).
- The dictation pill is calmer: a soft pink light with a halo that grows with your voice instead of the red light, and
  while rewriting or translating an indigo light with a sparkle and a colored glow turning around the pill, without the
  style or language name (#161).
- The dictionary moved from Settings into the main window, next to the history: Open dictionary… in the menu opens it
  there. Words on screen and words from corrections are now in Settings → Dictation, and the dictionary's folder is
  chosen in Settings → General → Sync between Macs (#169).
- English texts use American spelling everywhere: "Behavior", "Canceled", "Optimizing model for this Mac…" (#153).
- While a Murmeli window is open, Murmeli has a Dock icon, ⌘Tab and menus, so copy, paste, undo, ⌘W and ⌘Q work in its windows; closing the last window makes it a menu bar app again (#149).
- Settings: one window with a sidebar of panes, a title on each page and calmer spacing; Murmeli indigo is the accent color while you keep macOS's default accent; the setup assistant's titles are larger (#157).
- Murmeli's own sounds: a soft click when a dictation starts, a lower one when it stops, and two low clicks on an error (#150).
- Murmeli's marmot: the app icon, the last step of the setup assistant and the empty history show it (#130).
- The menu bar icon is Murmeli's marmot; downloading, preparing, dictating (a red dot), transcribing and a model that
  can't be used show as a small badge in its corner, a little bigger than before (#156).
- Dictating into the middle of a sentence fits in: a space after the text when a word follows, no period
  before lowercase text and no doubled punctuation, from up to three characters after the cursor (#75).
- Murmeli looks for updates once a day by default instead of asking on the second launch; turn it off
  in Settings → About. A choice you made earlier stays (#82).
- One window: the settings are pages of the main window; there is no separate settings window any more (#181).
- A cleaner settings layout: bold section headings and rows between thin lines instead of boxed groups, also in
  Dictionary and Statistics (#181).
- The selected page in the sidebar is a light indigo tint instead of a solid block (#181).
- Search settings: the field at the top of the sidebar finds every setting by its name and opens its page with the
  setting in view (#181).
- A tidier menu bar menu in clear groups; Show notes folder, Open dictionary…, How Murmeli works and Check for updates…
  moved to the main window, where they already were (#183).
- A new menu bar icon: the marmot's head and shoulders, rounded at the bottom, without the whistle bars (#183).
- Voice notes are on in a new installation, with the shortcut ⌥⇧N; an existing one keeps its setting. Notes in the
  main window lists and writes notes also with the voice note shortcut off (#185).

### Fixed
- A quick click on the pill also stops the recording while the Mac is busy.
- History: a dictation whose time is up is also gone from "Copy last dictation" and "Paste last dictation".
- Dictation: push-to-talk pressed while the last dictation is still being written starts as soon as it is done; connecting
  headphones no longer ends a dictation; the pill no longer stays when something else was copied; push-to-talk on a key
  combination works at the first press after unlocking; the word boost comes back by itself after a failed download (#283).
- Pill: long messages take two lines instead of being cut; the pill and the meeting bar move when a display goes away; a large
  dictionary, a large picture on the clipboard or many open windows no longer make the pill stop (#284).
- A dictation that is put on the clipboard because it couldn't be pasted or saved stays on this Mac, as pasted ones do.
- Notes: saving a note or a meeting keeps its Finder tags and other attributes; a title changed only in upper and lower case no
  longer gets a " 2"; notes iCloud Drive hasn't downloaded yet no longer hold up the list; Delete works right after a title
  changed; moving the Murmeli folder leaves files that aren't Murmeli's notes where they are (#285).
- German texts use one spelling and one word for each thing; an Italian one no longer asks for a restart (#287).
- Settings: shortcuts work again when you leave Murmeli while a field waits for keys; a typing speed out of range stays
  corrected; "Open at login" keeps its error on screen; a chosen microphone that isn't connected is named; full screen
  stays full screen (#286).
- Meetings: a microphone or an app's sound that goes away is said and recorded again once it is back; Resume without a
  microphone stays paused; a transcript that couldn't be saved is asked about before it goes and can be saved again;
  quitting never hangs; the title keeps the time the meeting started (#281).
- Meetings: both sides keep the right times when one of them started late or restarted, a quiet voice after a loud one is no
  longer cut mid-word, and "Restart now" during a meeting opens Murmeli again (#282).
- The third-party notices credit VBx, compiled in for telling the speakers of a meeting apart (#288).
- Settings sync no longer takes over how long dictations are kept, which could delete this Mac's history; a new Mac set up from
  another one syncs with it; a dictionary file that can't be read keeps the words loaded last (#280).
- The clean-up no longer deletes words you meant: a clause before "sorry" or "wait", "um" of a German separable verb, units
  such as "18 mm", "Heu", "M. Dupont", doubled words that are right ("ab und zu zu spät"), and "colon" or "coma" as
  ordinary words (#278).
- Rewriting and translation keep the original when the result moved a decimal mark ("2.5" became "25") or lost a "not"; Swiss
  spelling leaves IP addresses alone (#279).
- The UI checks' presence check waits for the Dock's minimize and restore and names each step, after a failure no rerun
  could show again (#245).
- Delete and Remove in the lists' menus can be read under the pointer: they are no longer red. The Dictionary's … menu
  shows each vocabulary pack as one item with a checkmark, without an empty row (#236).
- The meeting reminder is shown whole and says less: one line about agreement above the app choice, and the speaker
  switch's note only before its model is downloaded (#225).
- Settings → Dictation: only one shortcut field records at a time, and your shortcuts stay paused until none does, so the
  shortcut you press for a field is recorded instead of starting a dictation (#224).
- Saving a note no longer changes the date it was created (#216).
- The activity heatmap in Statistics follows the pointer without lag, and the main window no longer jumps when you
  switch to Dictionary or Statistics (#184).
- Settings open on General instead of the page shown last, and scroll with the mouse wheel and the trackpad
  anywhere on a page, not only by dragging the scroll bar (#182).
- How long dictations are kept is chosen at the bottom of the History section in the main window; Settings no longer
  have a History page that only sent you there (#182).
- English terms in short German dictations come out in English when English is one of your languages ("History als
  File" no longer becomes "History als Pfeil"); one or two words such as "Ja" stay as before (#114).
- A long history or notes list (400 entries and more) opens without macOS's warning about a reentrant table operation, which a later macOS would turn into a crash (#135).
- The settings window is never taller than your screen: a pane that does not fit, such as Dictionary on a
  14-inch MacBook, scrolls, and you can drag the window shorter or taller.
- Your previous clipboard comes back only once the app has taken the dictation, so a slow app no longer
  pastes the old contents; when no app takes it within 3 seconds, the pill says "Not pasted. Press ⌘V to
  paste" (#75).
- The last word is no longer cut off when you let go while still saying it: the microphone listens a
  quarter of a second longer (#74).
- Deleted model files are no longer shown as ready: Settings → Languages says they were deleted and
  "Show model files" is turned off, and Settings → Rewriting offers the download again (#83).
- Rewriting informal or short no longer pastes a request turned into a question, and a condition
  written "nur, wenn" is no longer taken for a lost one (#70).

## [1.1.0] - 2026-12-06

### Added
- A Statistics pane in Settings: your words in the last 7 days, 30 days, 3 months, 6 months, a year
  or all time, and a heatmap of the days you dictated over the last 53 weeks. The typing speed and
  "Reset statistics" moved there from Dictation (#24).
- "How Murmeli works" in the menu bar menu and in Settings → About opens the guide on GitHub (#18).
- Settings → Dictionary can keep the dictionary in a folder you choose, for example in iCloud Drive, to
  use the same dictionary on several Macs. The speech models and the history stay on the Mac (#27).
- Words on screen (beta, off by default, Settings → Dictionary): names and terms in the window you
  dictate into come out the way they are written there. Murmeli reads them while you speak, never from
  password fields or password apps, and stores, logs and sends nothing of it (#37).
- Rewriting by app (beta, off by default, Settings → Rewriting): dictations in the apps you list are
  rewritten formal, informal or short before they are pasted, in German, French, Italian and English,
  with Qwen3.5 4B running on the Mac through llama.cpp. The model (2.7 GB) is downloaded only after you
  turn it on and confirm. A rewrite that changes a number or a name, switches language or takes too
  long is dropped and the dictation is pasted as it was (#38). A rewrite also keeps every warning and
  condition ("Achtung", "only if", "à condition que"), or the dictation is pasted as it was (#57).
- Settings → Statistics shows the time saved, your words per minute and the days you dictated next to
  your words, for the period you choose. Speaking time is now counted per day; for days before this
  version it is estimated from your average speed (#64).
- Settings → Statistics starts with which day with Murmeli it is and since when, your days in a row
  and your longest run. "Reset statistics…" first lists everything it sets back to zero (#67).
- Info buttons in Settings explain what Words and names, Use words on screen, Rewrite by app, Languages
  you speak and Remove filler words do, with a link to the guide (#66).

### Changed
- Words per day are now kept for good instead of about a year, still only as counts (#24).
- Dictations per day are counted too, still only as counts. Pointing at a day in the Statistics
  heatmap shows its date, words and dictations right away under the heatmap, instead of a tooltip
  after a pause; days from before this version show words only (#35).
- While the speech model downloads or is prepared, the menu bar keeps the Murmeli icon with a small
  badge in its corner (an arrow while downloading, three dots while preparing) (#40).
- The menu bar menu is narrower: its statistics are four figures in a grid with thin lines (words, time
  saved, words per minute, days in a row), each label on one line, and the shortcut hint shows one line
  per shortcut instead of one long line (#41, #43).
- The start sound is softer ("Morse" instead of "Tink"), so it no longer sounds like an error (#18).
- A new installation assumes a typing speed of 60 words per minute for the time saved. Existing
  installations keep their setting (#18).
- The statistics at the top of the menu bar menu all count the last 30 days (words, time saved, words
  per minute), with "Last 30 days" above them; days in a row still run up to today. The rows "Last 7
  days" and "Dictations" are gone; every period is in Settings → Statistics (#69).

### Fixed
- Rewriting (beta): the formal style turns "du" into "Sie" and keeps pronouns for other people, every
  style keeps deadlines, the person something is for and proposals by the writer ("Let's ask them"), and
  short rewrites keep small words such as "about". A rewrite that drops a deadline ("bis", "entro",
  "before") is not used (#58).
- A dictionary file that is a link to another file reloads when that file changes (#27).
- The first press of a single-key shortcut after Murmeli was idle starts a dictation again. The pill
  and the start sound now come at the key press, and if the microphone was not ready in time, Murmeli
  says so instead of showing nothing (#18).
- A dictation that starts a sentence begins with a capital letter (a new setting, on by default), and a
  dictation right after another one gets its space also in apps such as Slack and other Electron apps (#18).
- The word and replacement lists in Settings → Dictionary scroll again when they have more entries than
  fit, show a scroll bar then, and scroll to an entry you just added or changed (#18).
- The menu bar icon is no longer cut off at the top and bottom on an external display, also while that
  display is the active one (#18, #21).
- Without a microphone, every press of the shortcut says "No microphone found." right away, before the
  pill and the start sound, instead of only the first time; a microphone that sends no sound at all is
  named too (#33).
- The figures at the top of the menu bar menu line up with the rows below them, also when the menu is
  wider (#34).
- The pill moves smoothly after you let go of the shortcut: it changes as you let go, its wave blends
  into the next state, and it no longer stops while the text is pasted (#56).

## [1.0.0] - 2026-11-29

### Added
- Dictation from the menu bar: hold a shortcut (right ⌥ by default) while you speak, or press a second
  one (⌥⇧Space) to start and stop hands-free. The text is pasted where your cursor is, and your
  clipboard is put back afterwards, except a password copied from a password manager. Without a
  text field the text stays on the clipboard.
- Locking the screen or switching to another user cancels a dictation.
- Speech recognition on your Mac's Neural Engine with Parakeet, in 25 European languages detected
  automatically. Audio stays in memory and is never sent anywhere.
- Live text while you speak, in a pill at the bottom of the screen.
- Filler sounds and self-corrections are removed; "new paragraph" and "new line" in five languages.
- A dictionary of words to get right and fixed replacements, edited in Settings or in its plain text
  file.
- The languages you speak, with Swiss spelling for German.
- A history of recent dictations, kept for 7 days unless you choose otherwise.
- Statistics in the menu bar menu: words, speaking speed, time saved and days in a row (counts only).
- The app in English, German, French, Italian and Spanish.
- A signed and notarized disk image, updates through Sparkle and a Homebrew cask.

[Unreleased]: https://github.com/nolvane/murmeli/compare/v1.2.0...HEAD
[1.2.0]: https://github.com/nolvane/murmeli/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/nolvane/murmeli/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/nolvane/murmeli/releases/tag/v1.0.0
