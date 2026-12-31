# Security

Please report vulnerabilities privately through GitHub's private vulnerability reporting:
open the repository's **Security** tab and choose **Report a vulnerability**.
Do not open a public issue for security problems.

## What Murmeli does with your data

- Audio is recorded only while a dictation runs, kept in memory, and transcribed on your Mac.
  It is never written to disk or sent anywhere. Locking the screen or switching to another user
  cancels a dictation. After you let go, the microphone listens for another quarter of a second, so
  the last word is not cut off. When a transcription fails, its recording stays in memory for up to five minutes, so you can
  try it again; it is dropped once that worked, when the next dictation starts, when you press Esc while it is tried again, when the screen locks or
  another user takes over, and when Murmeli quits.
- Recording a meeting (Record meeting… in the menu, #112): nothing records until you click the play button on the
  reminder shown before every meeting. Murmeli then records your microphone (as "Me", with macOS's echo
  cancellation) and, on macOS 14.2 or later, the sound of the one app the reminder names, which Murmeli recognizes (#311), and its own helper processes (as "Others",
  through a Core Audio process tap; macOS asks once for the system audio recording permission). Both stay in memory
  in pieces of at most about half a minute until they are transcribed (longer only while the speech model is still
  loading), nothing is captured while paused, and they are transcribed on your Mac and are never written to disk or sent anywhere. Only the transcript text
  is written, while the meeting runs, to a Markdown file in your notes folder, named with the date and the app's
  name; it is not added to the history or the statistics. While a meeting records, Murmeli asks macOS to keep the
  display on, and lets it sleep again when you pause or stop. Locking the screen, switching users or two hours stop
  and save the meeting. Dictation is paused while a meeting records. Logs hold only the length and, when it ends, counts (seconds and pieces per source, pieces without speech or words, the microphone's channels and whether echo cancellation was on, #262), never what was
  said. Recording other people may require their consent where you are; Murmeli reminds you, the decision is yours.
- Noticing a call (#226, macOS 14.2 or later, on until you turn off "Offer to record when a call starts" in Settings →
  General): every two seconds Murmeli asks macOS which apps are running and Core Audio which processes have their
  microphone input and their sound output running, two yes-or-no flags per process and its bundle ID, never any sound.
  When one app has had both for four seconds, the meeting reminder appears with that app chosen, if it is a known meeting
  app or a camera is in use (#310); nothing records until
  you click the play button. For the camera, Murmeli asks macOS for one yes-or-no flag per camera, whether anything uses
  it: never a picture, nor which app, and only while an app outside its list of meeting apps has both audio flags and Murmeli
  isn't dictating, reading aloud or recording. Which app is in a call stays in memory only while that app uses the microphone; none of it
  is written, logged or sent, and it asks for no permission. While a reminder you opened with Record meeting… is shown, Murmeli
  reads the same two flags, and which app is in front, whatever the offer switch says, to name the app it would record (#311);
  it stops when the reminder closes or the recording starts.
- Stopping when the call ends (#264, macOS 14.2 or later for a call app, on until you turn off "Stop recording when the
  call ends" in Settings → General): while a meeting records an app's sound, Murmeli reads the same two flags every two
  seconds for that app, whatever the offer switch says, and stops reading when the meeting stops. They, the sound's
  level and whether a piece had speech decide whether the meeting stops or asks; they stay in memory for that meeting
  only and are never written or sent. The log gets one line when a meeting asks or stops by itself, without the app.
- Telling the others in a meeting apart (Tell the other speakers apart in Settings → General, macOS 15 or later, off until you
  turn it on):
  turning it on downloads a speaker model (about 35 MB) from Hugging Face once, into Murmeli's Models folder. While
  such a meeting records, the app's sound is kept in memory for the whole meeting (about 115 MB an hour), never
  written to disk or sent; at Stop it is told apart by speaker and transcribed again on your Mac (using up to about
  three times that memory for a moment), then dropped, also when the meeting ends in an error. The
  transcript names them Speaker 1, Speaker 2 and so on, or the names you type after the meeting. Logs hold only how
  many speakers and turns were found.
- Transcribing a file (Transcribe file…, Finder's Transcribe with Murmeli, Open With or a drop on the menu bar
  icon): Murmeli reads the audio or video file you chose on your Mac, about a minute at a time, and never changes
  it, writes a copy of its audio or sends it anywhere. The transcript stays in its window until you copy it or save
  it as Markdown where you choose; it is not added to the history or the statistics, and the step logs hold only
  the length and the number of pieces, never the file's name or its words.
- Mute sound while dictating (on by default): Murmeli switches the mute of your Mac's sound output
  on while you dictate and off afterwards. It remembers only which output device it muted (its system
  ID, in Murmeli's settings), so it can unmute it after a quit or crash, and never reads or changes
  the volume.
- Settings → Rewriting reads the names and bundle IDs of the apps in your applications folders while the page is open, to
  offer them under Add app. Only the apps you add are stored, with the style you chose.
- The only network requests download models from Hugging Face, in releases check GitHub for
  updates, and load a website rule's icon (see below). For translating (macOS 26 or later), "Download…" in Settings → Languages asks macOS to
  download its translation languages; macOS does that, not Murmeli. The speech model is downloaded on first use; the small keyword model (about 100 MB) once
  your dictionary has a word or you turn on words on screen; the rewriting model (2.7 GB, checked
  against its checksum) only after you turn on rewriting by app and confirm the download; the speaker model (about
  35 MB) only after you turn on Tell the other speakers apart for meetings. The update
  check runs once a day (on by default; turn it off in Settings → About), or when you choose Check now. GitHub sees your IP
  address and the version you use. Updates are installed only when their signature checks out. A
  build from source never checks.
- Website icons (#237): while rewriting is on and Settings → Rewriting is open, for a rule you add and, once per start,
  for a rule that has no icon yet (also rules from before and from another Mac through settings sync), Murmeli asks that
  website for its page and then its icon, over https only. It asks only the rule's own site, its host or a subdomain
  of it, also after a redirect (and its `www.` name when the rule's name doesn't answer); an icon kept on another website
  is not loaded. Rules for an IP address or a local name (such as `printer.local`) never load an icon, and a name that
  resolves to a local network address is not asked (checked before each request; macOS looks the name up again to
  connect, so a name whose answer changes in between is not caught). No cookies are
  sent or kept, nothing is cached, no password or certificate is offered, and the request names the client only as
  "Murmeli" with a fixed language ("en"). The website sees your IP address, the time and that Murmeli asks; your DNS
  resolver sees the website's name. No dictated text, no page you visit and no other rule is sent. Only PNG, ICO, JPEG,
  GIF, BMP and WebP pictures of up to 2,048 px are read, at most 1 MB, and a site gets 20 seconds in all. The icon is kept
  as a small picture in Murmeli's caches folder on this Mac (`~/Library/Caches`), not in the synced Murmeli folder, and
  deleted when you remove the rule. The log says only whether an icon was loaded, never for which website.
- Transcripts are pasted through the clipboard. Murmeli marks its clipboard entry as transient
  (so clipboard managers that honour the convention skip it) and as this Mac only (so Universal
  Clipboard doesn't send it to your other devices), and restores your previous clipboard once the
  app has read the dictation, except a password copied from a password manager: that one is not put
  back, so the password manager's own clearing still works. If no text field has the focus, or no app
  takes the text within 3 seconds, the dictation stays on the clipboard instead, for this Mac only as well.
- To fit spaces, capitals and the final punctuation, Murmeli reads up to three characters before and
  after the cursor through Accessibility, for that paste only; they are never stored or logged.
- The dictionary is a plain text file in `~/Library/Application Support/Murmeli/`, or in a folder you
  choose in Settings, for example in iCloud Drive; Murmeli itself never sends it anywhere. Its snippets can
  hold texts such as your email address, a postal address or a signature, stored there as you write them,
  pasted only when you say their phrase, and never logged (step logs count them only). In a folder you choose, Murmeli
  uses only regular files: a link in place of the dictionary, a copy of it or a settings file is not followed.
- Settings sync between Macs (#121, off until you turn it on in Settings → General, only with a dictionary
  folder you chose): each Mac writes its own file, `Murmeli Settings <random ID>.json`, into that folder and
  reads the other Macs' files there. It holds only setting values (spoken languages, the settings under Writing
  and While you dictate, the typing speed, muting sound, words on screen and from your corrections, rewriting with
  its app and website rules, the voice note style, the translation language, the read-aloud voices and speed, the app
  language, offering to record a call), the time each was changed and a random ID made on that Mac, never the Mac's or your name. The
  history, statistics, words from corrections, how long dictations are kept, shortcuts, the microphone, the
  folders and the models never go there. Murmeli itself sends nothing; your sync tool copies the folder. Logs count changes only. A second copy
  of the dictionary that a sync tool kept is merged only when you click Merge, then moved to the Trash.
- Murmeli's settings on this Mac hold the microphone you chose, its ID and name, so Settings can name it while it isn't
  connected. Neither is synced, logged or sent.
- Import and export in the main window's Dictionary: Murmeli reads another dictionary file only when you pick it to
  import, adds the entries yours doesn't have to your dictionary file, and keeps nothing else of it; export
  writes a copy of your dictionary file where you choose, which Murmeli never touches again.
- How often and when last each dictionary entry was used: a count and a date per entry, filed under
  the entry's own text, kept in Murmeli's settings on this Mac only (also when the dictionary is in a
  shared folder), never any dictated text. Removing an entry removes its count, and Undo brings it back; "Reset statistics"
  removes them all.
- Words on screen (beta, off by default): while you speak, Murmeli reads the text of the windows on
  your screen through Accessibility: the window you dictate into, then the other windows you can see on
  every display, also of apps you are not using, such as mail or messages (not minimized windows,
  windows on other desktops or windows hidden behind others). It picks up to 100 words that look like
  names or terms, to recognize them in that one dictation. The text and the words stay in memory for
  that dictation and are never stored, logged or sent. Password fields are never read in any window,
  windows of Murmeli, Passwords, Keychain Access, 1Password, Bitwarden and KeePassXC never, and nothing
  at all while a password field has the focus or one of those apps is in front. A password another app
  shows as plain text could be read, but strings shaped like keys or tokens are never picked. Apps built
  on Electron (such as Slack) are asked to expose their text, which they keep doing until they
  quit. The dictation itself goes to the history as always.
- The Murmeli folder (#200): `Documents/Murmeli` or a folder you choose holds the dictionary, the voice notes and the
  synced settings files, each in its own folder; history, statistics, corrections and models stay in
  `~/Library/Application Support/Murmeli`. macOS asks for access to Documents in the setup assistant or when you move
  into the folder. Nothing moves on its own: "Move into the Murmeli folder…" copies the dictionary (the old file stays),
  moves the notes and this Mac's settings file, never over another file, and logs only counts. In `Notes`, too, only
  regular files count: a link with a note's name is not listed, read, opened or written through.
- Voice notes (shortcut ⌥⇧N in a new installation; an older one keeps it off until you set it): a note is saved as a plain Markdown file in
  `Notes` in the Murmeli folder (`Documents/Murmeli Notes` in an installation from before), holding only the note's title and text (what you said, or its
  rewrite when you set a style for notes), and stays there until
  you delete it. In iCloud Drive, or in Documents when iCloud's Desktop & Documents Folders is on, it
  syncs to iCloud like any file there, and Time Machine backs it up. A note is never pasted, never goes to
  the history and leaves the clipboard alone, except when it can't be saved: then the text is put on
  the clipboard so it isn't lost. With the Murmeli folder in Documents, the dictionary and the settings files are read
  from there at launch; an installation that hasn't moved doesn't touch Documents at launch.
- Notes in the main window: the list reads the first kilobyte of each note's file for its title and the start of its
  text, and a search reads the notes' text; both stay in memory on your Mac, are never logged and go nowhere. The note
  you select is read from its file, kept in memory while it is shown, and never logged. Typing saves it to that same
  file a moment after you stop and when you leave it, and renames the file after its first line; a new note becomes a
  new file in the notes folder, never over another. A file changed elsewhere while you typed is never overwritten:
  your text is saved as a new note next to it. Delete moves notes to the Trash, and Undo moves them back; until you leave Notes or close the
  window, the text of those on this Mac also stays in memory for it. Dictate into this note puts the
  transcript into the note's text only: not on the clipboard, not in the history; the statistics count it.
  With rewriting on, the title, and the note in the style you set, are written by the language model on
  your Mac; nothing is sent.
- Read aloud (shortcut ⌥⇧S in a new installation; an older one keeps it off until you set it): the text you select is read through Accessibility, or, in an app
  that exposes no selection, copied with ⌘C, after which the clipboard holds what it held before (a password a
  password manager copied is never put back or read); for that moment, under a second, a clipboard history app
  you use may keep the copy. The text is spoken with macOS's own voices on your Mac (the voice picked per language and the speed are stored in
  Murmeli's settings and, with settings sync on, in its sync file; the log names the voice and speed) and
  kept in memory only while it is read: never logged, stored, written to disk or sent. Password fields and
  password apps are never read. Logs hold the number of characters, the voice and the speed only.
- History: each kept dictation is stored with its date, its text, and the name and bundle identifier of the app it
  went to (the identifier only to show that app's icon in the history, #162), and for a translated one the two
  languages, in
  `~/Library/Application Support/Murmeli/History/History.json`, readable only by you, on this Mac only and out of
  Time Machine. Search
  and "Export history…" leave the bundle identifier out. Delete takes a dictation out of the file at once; its text stays in
  memory for Undo until you leave History, close the window or quit, and "Clear history" drops that too. A dictation whose
  time is up, or that a shorter "Keep dictations" deletes, is gone from "Copy last dictation" and "Paste last dictation" as well.
- Export history (only when you choose it): "Export history…" writes every kept dictation, with its date,
  time and app, into one Markdown file where you save it, readable only by your user account. That file is
  a copy: the history's retention and "Clear history" never delete it, and iCloud and Time Machine treat it
  like any file in that folder. Nothing is exported by itself and nothing is sent.
- Words from corrections (on by default, off in Settings → Dictation): after a dictation is pasted, Murmeli reads up to
  1,500 characters on each side of the cursor of that field through Accessibility, before the paste
  and once more when you leave the field, the app or start the next dictation (at most a minute
  later), to find one word or short name you corrected by hand. That text stays in memory for the
  watch and is never stored, logged or sent. Kept in `Corrections.json` in Murmeli's folder: word
  pairs seen once (wrong and right spelling) and the words you removed, each deleted after 30 days,
  and which dictionary entries Murmeli added. The second time a pair is seen, the right spelling is
  written to your dictionary file. Password fields, Murmeli, Passwords, Keychain Access, 1Password,
  Bitwarden and KeePassXC are never read, and strings shaped like keys or tokens never count.
- Rewriting by app (beta, off by default): the dictation is rewritten on your Mac by a language model
  run with llama.cpp; no text is sent anywhere. It never runs in password fields, in Murmeli or in
  password apps. With a rule for a website, Murmeli reads the address of the page you dictate into, in a
  browser only, to pick the rule; only its host is compared, and it is never stored, logged or sent (a rule's
  icon is loaded from the website you typed into the rule, see Website icons above). No
  dictated or rewritten text is logged; the history keeps the text that was pasted (translated, when you asked for a
  translation), and the statistics keep only counts: words, dictations and speaking time per day. "Remove" in
  Settings deletes the model.
- Translation (macOS 26 or later, only when you ask for it: with the translate shortcut, ⌥⇧T in a new installation and off in an
  older one until you set it, or with a second key you chose, held while you push to talk): the text is translated on your
  Mac with the Apple Translation framework and its on-device languages; nothing is sent anywhere, and no
  translated text is logged.
