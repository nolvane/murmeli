<p align="center"><img src="docs/icon.png" width="128" alt="Murmeli icon"></p>

# Murmeli

Private, fast dictation for macOS that lives in the menu bar. Hold a key, speak, let go: the text
appears wherever your cursor is. Speech recognition runs entirely on your Mac's Neural Engine, in
25 European languages including English, German, French and Italian, detected automatically.

<p align="center"><img src="docs/overlay.png" width="640" alt="The pill while you dictate: the live text above it, a pink microphone and the waveform of your voice"></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/main-notes-dark.png">
    <img src="docs/main-notes.png" width="800" alt="Murmeli's main window at Notes: the sidebar with History, Notes, Meetings, Dictionary and Statistics, the list of notes and an open note with bold text and a list">
  </picture>
</p>

## New in 1.2.0

- **One main window** for your history, notes, meetings, dictionary, statistics and settings, in a new look, light and dark.
- **Voice notes** you read, edit, search and share in Murmeli, saved as Markdown files on your Mac.
- **Meetings** (beta): transcribe your microphone and the call app's sound, with a transcript you can follow while it runs.
- **Audio and video files** transcribed, **translation** as you speak, and selected text **read aloud**.
- **A new pill** you can keep at the bottom, top, left or right of the screen, and click to stop.

Everything new is in the [release notes](https://github.com/nolvane/murmeli/releases/tag/v1.2.0) and the
[changelog](CHANGELOG.md).

## What it does

- **Push to talk**: hold a shortcut (default: right ⌥) while you speak.
- **Hands-free**: press a second shortcut (default: ⌥⇧Space) to start and again to stop.
- **Live text**: see what you say while you say it, then it is pasted when you finish.
- **Clean text**: filler sounds ("ähm", "uh", a hummed "M"), an English "like" or "you know" between commas,
  a "So," at the start of a sentence (and "Also," outside English) and a small word said twice ("the the") are
  dropped, and when you correct
  yourself ("at 3, no, at 4") only the correction is written.
- **Line and paragraph breaks**: say "new paragraph" or "new line" ("neuer Absatz", "neue Zeile",
  "nouveau paragraphe", "a capo", "nuevo párrafo") on its own, between pauses.
- **Spoken punctuation**: say "comma", "period", "question mark", "exclamation mark" or "colon" ("Komma",
  "Fragezeichen", "virgule", "punto interrogativo", "signo de interrogación") on its own, between pauses, for the
  sign. The same word inside a sentence ("the comma in this sentence", "um Punkt 8") stays a word.
- **Numbered lists**: say "numbered list" ("nummerierte Liste", "liste numérotée", "elenco numerato", "lista
  numerada") on its own, then "first", "second" … ("erstens", "zweitens") before each item: one line per item,
  "1.", "2.", until a "new paragraph" or the end. Ordinals without the start phrase stay a sentence.
- **Your dictionary**: a plain text file with names and words to get right, replacement rules, and
  snippets: say "my email" on its own and Murmeli pastes your stored address, signature or other text.
- **Voice notes**: a separate shortcut saves what you say as a Markdown file in a folder you choose,
  without pasting anything.
- **Meetings** (beta): transcribes your microphone and, on macOS 14.2 or later, the call app's sound on your Mac, as a
  Markdown file you can follow while it grows. A reminder comes before every start, and the sound is never saved or sent.
- **Translate** (macOS 26 or later): a shortcut of its own pastes what you say in English, German, French or Italian, translated on your Mac.
- **Transcribe files**: an audio or video file from the menu, Finder's Quick Actions, Open With or a drop on the
  menu bar icon is transcribed on your Mac into a window, to copy or save as Markdown.
- **Read aloud**: a shortcut reads the text you selected in any app with macOS's own voices, on your Mac.
- **Words on screen** (beta, off unless you turn it on): names and terms in the windows on your
  screen are recognized the way they are written there. They are read while you speak, never from
  password fields or known password apps, and never saved.
- **Words from corrections** (on by default): a name you correct by hand twice right
  after dictating it goes into your dictionary by itself, marked so you can remove it with one click.
- **Rewrite by app** (beta, off unless you turn it on): rules like "Mail: formal", "Messages:
  informal" or, for a website in your browser, "mail.google.com: formal" rewrite what you dictate there
  before it is pasted, with a language model that runs
  on your Mac. German, French, Italian and English; a rewrite that changes a number or a name, or takes
  too long, is dropped and your dictation is pasted as you said it.
- **Private**: audio stays in memory on your Mac and is never sent anywhere. Murmeli only goes online
  to download the speech model once (and a small word model for your dictionary, the rewriting model or the
  model that tells speakers apart, once you use them), to look
  for updates once a day (you can turn that off in Settings → About), and to load a website rule's icon from that
  website. Translation runs on your Mac too; macOS downloads its languages.
- **Fast**: on an M1 Pro a 5-second sentence is transcribed in about 0.1 s after you let go
  (about 0.35 s when dictionary words are boosted).
- **Lightweight**: a single native binary, no Electron, no account, no subscription.
- **Main window**: "Open Murmeli…" in the menu bar menu opens one window with your history, your voice notes, your
  recorded meetings, your dictionary and your statistics in its sidebar, and the settings as their own view from Settings at its bottom. Murmeli is a menu bar app; while one of its windows is open it also has a
  Dock icon, ⌘Tab and menus at the top of the screen (Edit with copy, paste and undo, Window), and they go away
  when you close the last window.
- **History**: your recent dictations in the menu bar menu and the main window, searchable, to copy text
  again that ended up in the wrong place. You choose how long it is kept at the bottom of the History section (7 days unless you change
  it, or not at all); it stays on your Mac and out of backups. Each entry shows the icon of the app it went to, so
  it keeps that app's name and bundle identifier with the text. "Export history…" saves a copy as one Markdown
  file where you choose; that copy is yours to keep and is not deleted with the history.
- **Statistics**: words dictated, speaking speed and time saved in the last 30 days, and days in a
  row, at the top of the menu bar menu. In the main window, which day with Murmeli it is, your current and
  longest run of days in a row, the same figures for the last 7 days up to a year, and a heatmap of the
  days you dictated, and in the main window's Dictionary how often and when last each word and replacement was
  used. Only counts and dates are stored, never text.
- **Your languages**: tell Murmeli which languages you speak. It then keeps to their alphabet, and
  German can be written with Swiss spelling: "ss" instead of "ß" and 30'000 instead of 30.000.
- **Native look**: Liquid Glass on macOS 26 and later, with a pill that morphs between listening,
  transcribing, rewriting and done, and settings with a sidebar like other Mac apps.
- **In your language**: the app is translated into English, German, French, Italian and Spanish.

## Requirements

- A Mac with Apple Silicon (M1 or later)
- macOS 14 Sonoma or later (Liquid Glass on macOS 26 and later)
- About 700 MB of disk space for the speech model
- Xcode 26 or later to build from source

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask nolvane/tap/murmeli
```

Or download `Murmeli-<version>.dmg` from the [latest release](https://github.com/nolvane/murmeli/releases/latest),
open it and drag Murmeli to Applications. The app is signed and notarized by Apple.

Murmeli updates itself. It looks for updates once a day; you can turn that off in Settings → About,
or choose Check now there. Updates are never installed without you. Homebrew
leaves updates to Murmeli (`brew upgrade --greedy` updates it too).

To build it yourself instead:

```bash
git clone https://github.com/nolvane/murmeli.git
cd murmeli
make install
```

`make install` builds `Murmeli.app`, copies it to `/Applications` and opens it. A build of your own
does not update itself.

On first launch Murmeli:

1. Opens a short setup assistant that asks for **Microphone** and **Accessibility** access.
   Accessibility is needed to paste the text into other apps and to use single modifier keys (such as
   right ⌥) as a shortcut. Every step can be skipped and finished later in Settings.
2. Downloads the speech model once (about 600 MB) and optimizes it for your Mac, starting right away
   while you go through the assistant. The menu bar icon shows a download arrow, then three dots while the model is prepared.
3. Makes your Murmeli folder in Documents for the dictionary, voice notes and synced settings; macOS asks once for
   access to Documents.
4. Shows how to dictate. You can see this again with **Show tutorial** in Settings → About.

<p align="center"><img src="docs/setup-how-to-dictate.png" width="540" alt="The setup assistant's step How to dictate: the pill with its live text on a soft blue backdrop, how to hold the shortcut and speak, how to dictate hands-free, Back, the step dots and Continue"></p>

## Use

| Action | Default |
| --- | --- |
| Push to talk | Hold **right ⌥**, speak, release |
| Hands-free | Press **⌥⇧Space** to start, press again or click the pill to stop |
| Cancel | **Esc** while dictating or while the text is still being written, or lock the screen |
| Copy the last dictation again | Menu bar icon → Copy last dictation |
| Paste the last dictation again | Press ⌥⇧V where the text should go (**Paste last dictation** in Settings → Dictation; an older installation sets it there first) |
| Voice note | ⌥⇧N (set in Settings → Dictation), press it to start and again to save; see [Voice notes](#voice-notes) |
| Translate | ⌥⇧T (**Translate** in Settings → Dictation, macOS 26 or later; an older installation sets it there first), press to start and again to paste in the language chosen in Settings → Languages; see [Translation](#translation) |
| Read selected text aloud | ⌥⇧S (**Read aloud** in Settings → Dictation; an older installation sets it there first): select text in any app and press it; press it again or Esc to stop. The most natural installed voice of the text's language reads it, or the one you pick per language in Settings → Languages → Read aloud, at the speed set there; Get voices… opens System Settings, where macOS's free Enhanced and Premium voices are downloaded. Password fields and password apps are never read, and the selection never leaves your Mac |

While you speak, a small pill at the bottom of the screen reacts to your voice, and the live text
appears above it. A click on the pill stops the recording too, also a voice note or a translation; the app you are
typing in keeps the focus, and clicks next to the pill go to it as before. Drag the pill to the top, the left or the
right edge to keep it there (it snaps to the edge's centre), or choose "Pill position" in Settings → General. When you stop, the text is pasted into the app you were typing in. Murmeli puts
your previous clipboard contents back once the app has taken the text, except a password copied from a
password manager, which it leaves cleared. If no text field has the focus, the text stays on the
clipboard so you can paste it with ⌘V (some apps, such as Chrome, don't always say which field has the
focus; there the text is pasted and stays on the clipboard too). If no app takes the text within
3 seconds, it stays on the clipboard and the pill says "Not pasted. Press ⌘V to paste". To fit the text
into what you write, Murmeli reads up to three characters before and after the cursor, for that paste
only, and never stores or logs them. With [Words from corrections](#words-from-corrections) on, it also
reads the text around the cursor before the paste and once more when you leave the field, to find a
word you corrected; that text stays in memory and only the word pair is kept.

<p align="center"><img src="docs/overlay-right.png" width="640" alt="The pill upright at the right edge of the screen, with the live text beside it"></p>

Pressing push-to-talk while the last dictation is still being written waits: keep it held and the recording starts as soon as
Murmeli is done. If you connect headphones while dictating, the recording goes on with the new input. When a transcription
fails, click the pill or choose Transcribe again in the menu bar menu within five minutes to try the same recording again. A
dictation ends at 10 minutes; the pill says so 30 seconds before.

A shortcut may use the push-to-talk key too, such as right ⌥ with ⇧ and V: press the next key within a second (with ⇧ as
the key under "Translate while talking", the last one), and the shortcut does its own action, with nothing dictated. Later than
that you are dictating and the shortcut is ignored, except Hands-free, which ends the dictation and pastes it.

The shortcuts can be changed or turned off in Settings. A shortcut can be a key combination
(⌃⌥D, ⌥⇧Space, F5) or a single modifier key on its own (right ⌥, right ⌘, fn). Click a shortcut to change it, right-click
it for the standard shortcut or to remove it. Combinations that other apps need (⌘ or ⇧ with a letter, such as ⌘V, and macOS's own
such as ⇧⌘5) are not taken.
If you use fn and it opens the emoji picker, set System Settings → Keyboard →
"Press 🌐 key to" → "Do Nothing".

## Dictionary

Your dictionary is one text file: `Documents/Murmeli/Dictionary/Dictionary.txt` in a new installation, once the setup assistant
has made the Murmeli folder. Until then, without access to Documents, or in an installation from before that hasn't moved, it is
`~/Library/Application Support/Murmeli/Dictionary.txt`. Add, change and remove
words, replacements and snippets in the main window's Dictionary (Open Murmeli… in the menu bar, then Dictionary), or
open the file with its Open dictionary button and edit it with any text editor; changes apply as soon as you save.
Both edit the same file, and an edit in the window leaves your comments and the order of your lines alone, so the file is
also what you back up or copy to another Mac. Your dictionary, voice notes and synced settings live in one Murmeli
folder, `Documents/Murmeli` (with `Dictionary`, `Notes` and `Settings` in it), made in the setup assistant. An
installation from before keeps its folders until you click "Move into the Murmeli folder…" in Settings → General, which
says what moves and copies the dictionary, moves the notes (other files in the notes folder stay) and names anything it could not move. To use the same
dictionary on several Macs, choose a Murmeli folder in iCloud Drive (Change…) on each of them: a folder that already has a
dictionary is used as it is. "Use the default folder…" goes back to `Documents/Murmeli` the same way. Settings → General → "Sync settings through this folder" syncs your settings through it
too: spoken languages, the settings under Writing and While you dictate, the typing speed, muting sound, words on screen and from your
corrections, rewriting with its app and website rules, the voice note style, the translation language, the read-aloud
voices and speed, offering to record a call and stopping when it ends, and the app language (after a restart).
Shortcuts, the microphone and how long dictations are kept stay on each Mac; the history, statistics and models never go there.
Each Mac writes its own small settings file, so nothing is overwritten: a setting changed on two Macs keeps the
newer change, and rules added on both are on both. If your sync tool keeps a second copy of the dictionary,
the main window's Dictionary says so and Merge adds what it has that yours is missing. Export… in the Dictionary's … menu saves a copy of the file where you choose; Import… adds the
words, replacements and snippets of such a file that your dictionary doesn't have yet (one already there,
in any case, keeps your version), after showing you how many are new. The speech models and the history always stay on the Mac.

Vocabulary packs: the … menu of the main window's Dictionary lists the word packs that come
with Murmeli, for now "Developer terms" (126 English names of tools, languages and formats). Turning one on shows every word
first; once added, Murmeli listens for them and spells them as written, without putting them in your word list.
The pack is one line in the dictionary file (`# Murmeli pack: developer`), so it is on for your other Macs too, and
turning it off takes out only that line. A pack adds about 65 ms to a 5 second dictation on an M-series Mac.

Each word shows how often it came out in a dictation or saved voice note and when last, each
replacement how often it was applied; click a column title to sort by it. Only these counts and dates
are kept, in Murmeli's settings on this Mac, also when the dictionary is shared. An entry removed or
changed starts again at 0 (a change of case only keeps its count), and Reset statistics clears them all.

```text
# Words and names you use often. Murmeli listens for them and spells them as written:
Kubernetes
Zürichsee

# Fixed replacements: what the model writes -> what you want.
mac book -> MacBook
next column -> \t

# Snippets: say the phrase on its own -> Murmeli pastes the text exactly as written.
my email => name@example.com
my signature => Best regards\nAlex Example

# Line and paragraph breaks and spoken signs need no entry: say "new line", "new paragraph" or
# "comma" on its own.
```

- **Words and names** (one per line) are boosted acoustically: a small extra model checks the audio
  for them and corrects near misses ("Brönemann" becomes "Brönnimann"). It is downloaded the first
  time the dictionary contains a word. A dictionary word only replaces a word the model wrote with a
  similar spelling (at least 70 % alike), so a word you said clearly is never swapped for it. The
  casing you write is always applied to exact matches.
- **Words on screen** (beta): names and terms in the windows on your screen, see
  [Words on screen](#words-on-screen).
- **Words from corrections**: names you correct by hand after dictating, see
  [Words from corrections](#words-from-corrections).
- **Replacements** (`from -> to`) are applied to the text afterwards, as whole words, ignoring case.
  `\n` inserts a line break and `\t` a tab. Commas or periods the model puts around a spoken
  line-break command are removed. Spoken line and paragraph breaks ("new line", "neuer Absatz")
  are built in and need no rule.
- **Snippets** (`phrase => text`), see [Snippets](#snippets).
- Lines starting with `#` are comments.

<p align="center"><img src="docs/main-dictionary.png" width="640" alt="The main window at Dictionary: one table of words with how often and when last each was used, the search and Add word beside the page's name, Words, Replacements and Snippets above the table, and the count below it"></p>

### Snippets

A snippet is a text you store once and paste by saying its phrase: your email address, a postal address, a
signature. Add them in the main window's Dictionary under Snippets, where the text may have several lines, or write
`phrase => text` in the file (`\n` for a line break, as for replacements).

- It fires only when the whole dictation is the phrase: "My email." pastes the address, "send it to my email
  address" stays as you said it. Case, punctuation and filler sounds around it don't matter, and your own
  replacements don't stop it.
- The text is pasted exactly as written: no capital, no period, no rewriting or translation, even in an app
  with a rewriting rule. Only a space goes in front where the text before the cursor needs one.
- `{date}` and `{time}` become today's date and the time in your Mac's region format when it is pasted.
- A voice note is saved as you said it. The history keeps the pasted text, Paste last dictation pastes it
  again as written (with the date it got the first time), the statistics count the words of the phrase, and
  a snippet is never watched for corrections or boosted as a word.
- Snippets live in the dictionary file, so they follow it to a folder in iCloud Drive. An older Murmeli
  sharing that folder reads a snippet line as a word.

### Words on screen

Turn on Use words on screen in Settings → Dictation (beta, off by default). While you speak, Murmeli
reads the text of the windows on your screen through Accessibility, the window you dictate into first,
then the other windows you can see on every display (not minimized ones, not windows on other desktops or
hidden behind others), and boosts up to 100 words that look like names or terms (a capital inside, all
capitals, a capitalized word the spell checker does not know or that macOS recognizes as a name, a word
right before a version number such as "Haiku 5.5", or letters and digits). Words of the window you
dictate into come first. They only correct a word the spell checker
does not know either, so "Quervex" becomes "Quorvex" from your screen, but "Friday" never becomes
"Fraiday". Whatever is not ready when you let go is skipped, so it never slows a dictation down.
Password fields, and Passwords, Keychain Access, 1Password, Bitwarden and KeePassXC, are never read, and
nothing at all while a password field has the focus.
Nothing read is stored, logged or sent; your dictation itself goes to the history as always. The small
keyword model (~100 MB) is downloaded once when you turn it on.

### Words from corrections

Add words from my corrections in Settings → Dictation is on by default; turn it off there. After a dictation
is pasted, Murmeli watches the field until you leave it, leave the app or start the next dictation, at
most a minute. It reads up to 1,500 characters on each side of the cursor before the paste and the same
stretch at the end, through Accessibility. When you replaced one word or a short name of up to three
words inside the dictation with a similar spelling ("Cloud" to "Kloud"), and the word you replaced is
one you said (not one only rewriting wrote), it notes the pair. Common words (known to the spell
checker in your languages), changed endings and plurals, several changes and bigger rewrites never
count. The second time the same correction is seen, the right spelling goes into your dictionary file:
as a word when the two spellings are at least 70 % alike or the wrong one is an ordinary word, else as a
replacement. Added entries carry "From your corrections" in the main window's Dictionary; a word you delete there is not
added again for 30 days. The menu says how many words were added since you last
opened the dictionary; the line opens it.

The field's text stays in memory for that watch only and is never stored, logged or sent. Only word
pairs seen once, the words you removed and which entries Murmeli added are kept, in `Corrections.json`
in Murmeli's folder, and pairs and removed words are deleted after 30 days. Password fields, and
Passwords, Keychain Access, 1Password, Bitwarden and KeePassXC, are never read. Turning it off forgets
the pairs seen once; the added words stay in your dictionary.

## Settings

Settings are five pages in their own view of the main window: Settings at the bottom of its sidebar (or Settings… in
the menu bar menu, or ⌘,) shows General, Dictation, Languages, Rewriting and About, or keeps the settings page it
already shows, and "‹ Murmeli", Esc or ⌘[ go back (see [Main window](#main-window)). The search field at the top of the settings' sidebar
finds every setting by its name ("sounds", "folder", "Wörter"), and a click on one opens its page with the setting in
view.
Each setting says in a line or two what it does; where there is more to know, such as what syncs, what is read and never kept,
or when a rewrite isn't used, an info button explains it and links to its section here.

| Setting | What it does |
| --- | --- |
| Push to talk, Hands-free, Paste last dictation, Voice note, Translate, Read aloud | The shortcuts, or off; in a new installation each has its standard shortcut (right ⌥, ⌥⇧Space, ⌥⇧V, ⌥⇧N, ⌥⇧T, ⌥⇧S); an installation from before keeps the ones it had (Translate needs macOS 26) |
| Microphone | System default or a specific input |
| Mute sound while dictating | Mutes your Mac's sound output while you dictate (after the start sound) and unmutes it when the dictation ends; an output you had muted stays muted. On by default |
| Remove filler words and self-corrections | Drops "ähm", "uh" and hums, and keeps only the corrected words |
| Show live text while speaking | The preview next to the pill |
| Pill position | Bottom, top, left or right; dragging the pill chooses it too. Each Mac keeps its own |
| Add a space when continuing a sentence | Adds a space before the text if the cursor follows a word, also right after your last dictation in apps that don't expose their text, and after it when a word follows. Before lowercase text the final period goes, before punctuation the dictation's own . , ; : |
| Capitalize the start of a sentence | Writes the first letter as a capital at the start of a field, after . ? ! or a line break, and when the app doesn't tell what is before the cursor |
| Restore the clipboard after pasting | Puts your previous clipboard contents back once the app in front took the text |
| Play sounds | Murmeli's own short sounds: a soft click when a dictation starts, a lower one when it stops, two low clicks on an error |
| Open at login | Starts Murmeli when you log in |
| Translate while talking | A second key, off by default: held along with a single-key push to talk, the dictation is translated (macOS 26) |
| Languages you speak | Keeps the speech model to their alphabet. Starts with your Mac's languages; "All languages" under Add language lets it write any |
| Read aloud: a voice per language, Speed | The voice that reads each of your languages (Automatic: the most natural installed one), with a sample to listen to, and how fast it reads; Get voices… opens where macOS downloads more natural voices |
| Translate into | The language the translate shortcut writes in (English, German, French or Italian; English to start), with a row per language pair: downloaded, or a button that asks macOS to download it. The history names the languages of a translated dictation |
| Spelling (German) | Germany, Austria ("ß", 30.000), or Switzerland: "ss" instead of "ß" and 30'000 instead of 30.000. German added on a Mac set to Switzerland starts as Swiss |
| Use words on screen | Beta, off by default: boosts names and terms of the windows on your screen (see [Words on screen](#words-on-screen)) |
| Add words from my corrections | On by default: adds a word you correct twice right after dictating to the dictionary (see [Words from corrections](#words-from-corrections)) |
| Murmeli folder | Where the dictionary, voice notes and synced settings are: Documents/Murmeli, or one you choose, for example in iCloud Drive; "Use the default folder…" goes back; "Move into the Murmeli folder…" for an installation from before |
| Sync settings through this folder | Off by default: keeps your settings the same on several Macs through the Murmeli folder, which it needs (see [Dictionary](#dictionary)) |
| Your typing speed | What the time saved in Statistics is compared with: 60 words per minute in a new installation, from 10 to 250 |
| Offer to record when a call starts | Beta, on by default, macOS 14.2 or later: a card offers to record a call as a meeting, in meeting apps, and in other apps while a camera is on |
| Stop recording when the call ends | Beta, on by default, macOS 14.2 or later: a meeting stops by itself when its call ends, and Murmeli asks first when it isn't sure |
| Tell the other speakers apart | Beta, off by default, macOS 15 or later: names who among the others spoke in a meeting; downloads a speaker model (about 35 MB) once when you turn it on |
| Rewrite by app | Beta, off by default: rewrites dictations in the apps and websites you list, formal, informal, short, precise or for developers (see [Rewriting](#rewriting)) |
| Voice notes: Style | How voice notes are written: as spoken by default, or in one of the rewriting styles. Can be changed while "Rewrite by app" is on |
| App language | Follows macOS, or English, German, French, Italian or Spanish (after a restart) |
| Check automatically | In About: asks GitHub once a day whether there is a new version (installed releases only). Check now looks right away |

## Main window

"Open Murmeli…" in the menu bar menu, or opening Murmeli again from Finder or Spotlight, shows one window with a
sidebar. It comes to the desktop you are on and is never taller than the screen; no dictation opens it or brings
it forward.

| Section | What it shows |
| --- | --- |
| History | Your kept dictations by day, with search, copy, delete (with Undo; arrow keys, Delete and ⌘C work too), how long they are kept, and Export history and Clear history in the … menu. "Show history…" in the menu opens it |
| Notes | Your notes in the notes folder (recorded meetings are under Meetings), newest first, each with its first line, date and the start of its text, like a notebook: select one and type, it saves a moment after you stop and when you leave it, and its first line is its title, also in Finder (the file is renamed when you leave it, keeping its date). Markdown is styled as you type (headings, bold, lists, code), its signs kept. New note starts an empty one; Dictate into this note (microphone) puts what you say at the cursor, without the clipboard or the history, and a second click or Esc ends it; search finds notes by their text; Share and Delete (to the Trash, with Undo) are at the note's top right. If the file changed elsewhere while you typed, your text is saved as a new note next to it. Double-click opens a note in its default app; a right-click or the … button has Show in Finder, Share and Delete. Drag the edge between the list and the note to make the list wider or narrower; a double-click on it puts it back. Works also with the voice note shortcut off |
| Meetings | (beta) Your recorded meetings, newest first, from the same notes folder: read, edit, search, share and delete them as notes. Record meeting… at the top starts one as the menu does, Stop meeting ends the one under way. A meeting being recorded appears at once and grows as it is transcribed. A meeting stays one after you rename its file or change its heading |
| Dictionary | Your words and names, replacements and snippets in one table that fills the window, with how often and when last each was used: Words, Replacements and Snippets, search and Add word above the table, double-click or Return to change a row in place, Delete to remove the selected rows (Undo or ⌘Z brings them back with their counts), and in the … menu Import…, Export…, the vocabulary packs, Open dictionary file and Show in Finder. The folder is chosen in Settings → General. Open Murmeli… in the menu, then Dictionary, opens it |
| Statistics | The period (7 days, 30 days, a year, or all once you have used Murmeli for more than a year), then four figures of the period: words dictated (with the change on the period before), time saved (at your typing speed, set in Settings → General, 60 words per minute until you set it), words per minute (how many times as fast as typing) and days with dictation (days in a row and the longest run); the words per day as bars, a heatmap of the last 53 weeks, which day with Murmeli it is, and Reset statistics, which starts all counts from zero, the dictionary's counts too |

<p align="center"><img src="docs/main-history.png" width="640" alt="The main window at History: dictations of today and yesterday, each with the app it went to, its time and a copy button, and how long dictations are kept at the top"></p>

Settings at the bottom of the sidebar opens the settings (see [Settings](#settings)). Time saved in the statistics compares speaking
with typing at your typing speed.

<p align="center"><img src="docs/main-statistics.png" width="640" alt="The main window at Statistics: the sidebar with History, Notes, Meetings, Dictionary and Statistics and Settings at its bottom, the period in the header, four figures of the last 7 days, the words per day as bars with their scale and weekdays, and a heatmap of the year"></p>

## Voice notes

Voice note's shortcut is ⌥⇧N; change it or turn it off in Settings → Dictation (an earlier installation that
never set it keeps it off). Press it anywhere, also
with no text field, speak, and press it again: the pill shows a note symbol and "Note" while you speak, then
"Saved to Murmeli Notes". The note gets the same clean-up as a dictation (your dictionary, fillers and
self-corrections, Swiss spelling, "new line") and is saved as a Markdown file starting with its title, then the text, named
with the date, the time and that title, for example `2026-12-07 14.32 Call the garage.md`. With rewriting on
(Settings → Rewriting), the language model on your Mac writes the title in German, French, Italian and English,
and can rewrite the note in a style of its own; otherwise, or when its title fails the check, the title is the
note's first words. Nothing is
pasted, the clipboard stays as it is, and notes don't go to the history (the statistics count them). Esc
drops a note. Notes go to `Notes` in the Murmeli folder, `Documents/Murmeli` (macOS asks once for access to
Documents in the setup assistant or when you move into it), or one you choose, for example in iCloud Drive to read them
on your iPhone; an installation from before keeps `Documents/Murmeli Notes` until you move. Notes are
ordinary files: they sync to iCloud when their folder does (also Documents with iCloud's Desktop & Documents
Folders on), Time Machine backs them up, and they stay until you delete them. A file is never
overwritten: a second note with the same name gets a number. If a note can't be saved, the pill says so and
the text is on the clipboard. The menu bar menu has Open last note.

## Transcribing files

Choose Transcribe file… in the menu bar menu, drop audio or video files on the menu bar icon, right-click them in
Finder and choose Quick Actions → Transcribe with Murmeli (or Services, depending on the macOS version), or use Open
With → Murmeli. Each file gets its own window with its progress and Cancel; several files are transcribed one after
another. When it is done, Copy puts the text on the clipboard and Save as Markdown… writes a `.md` file named after
the audio file. M4A, MP3, WAV, AIFF, CAF and the sound of MOV and MP4 videos open; a file longer than four hours, one
without sound, a damaged one or one with only silence gets a message saying so.

The transcript gets the same clean-up as a dictation (your dictionary, fillers and self-corrections, Swiss
spelling) and is cut into pieces of about a minute in quiet moments, so a dictation you start meanwhile is pasted
right away. The file is only read, never changed, and no copy of its audio is written; the transcript stays in its
window until you copy or save it, and does not go to the history or the statistics. Murmeli is never made the
default app for audio or video files. The Finder entry and Open With appear once macOS has seen Murmeli in your
Applications folder; if the Quick Action is missing, turn it on in System Settings → Keyboard → Keyboard Shortcuts
→ Services.

## Meetings

Meetings are a beta: they work, and they are still being tried out and may change. Choose Record meeting… in the menu bar menu. Before every meeting a reminder asks you to tell the others that you
are recording (in some places everyone has to agree first) and names what it will record: the app in a call, which Murmeli
recognizes by itself, also one whose call starts while the reminder is open, or only your microphone. With several calls it is the one in front, else the
longest; without a call, the app in front if it plays sound, or the only one that does. Nothing records until you click the play button. On macOS 14.2 or later the reminder also appears by
itself when a call starts: when a meeting app has used the microphone and played sound for a few seconds, or any other
app, such as a browser, has while a camera is on, with that app chosen. A voice chat with an assistant doesn't bring it; for a
meeting in a browser with the camera off, choose Record meeting… yourself. It leaves the keyboard to the call, goes away when the call ends unless you clicked it, and comes once per
call; it never appears while Murmeli dictates, reads aloud or records, nor for a call in Safari, whose sound Murmeli
can't record on its own. Murmeli only asks macOS which apps use the microphone and play sound, every two seconds (while a reminder opened from the menu is shown, also with the offer turned off), and whether a camera is in use (never a picture), keeps
which app is in a call in memory only while it uses the microphone, and never writes, logs or sends any of it. Turn it off with "Offer to record when a call starts" in Settings → General. A small bar then floats above your windows with the
time, a waveform, Pause and Stop; it never takes the focus from the call.

The meeting stops by itself when the call ends: when the recorded app has let go of the microphone and closed its sound
for 15 seconds, or quits, the transcript is saved as with Stop. When Murmeli isn't sure, it asks "Stop recording?"
under the bar, with Stop and Keep recording: when the app lets go of the microphone but keeps its sound open (muted, or
an app that keeps it open after the call), and when nothing was said for five minutes, also in a meeting with only
your microphone. A question nobody answers stops the meeting after two minutes. For this Murmeli reads the same two
flags for the recorded app while the meeting runs, whatever the offer switch says, and nothing of it is written or
sent. Turn it off with "Stop recording when the call ends" in Settings → General.

Your microphone is transcribed as "Me" and, on macOS 14.2 or later, the chosen app's sound as "Others" (macOS asks
once for the system audio recording permission). macOS's echo cancellation keeps the others' voices from your
speakers out of "Me". The meeting is transcribed in pieces of up to 30 seconds while it runs, with the same clean-up
as a dictation, and written to a Markdown file in your notes folder (`2026-12-12 14.00 Meeting Calls.md`), listed under
Meetings in the main window (Open in the bar shows it there), so Stop
takes only seconds and a crash loses at most what wasn't transcribed yet (when the file can't be written, the bar
says so, offers Save again and Copy transcript, and asks before an unsaved one goes). The display stays on while a meeting
records. Locking the screen or two hours stop and save the
meeting; quitting Murmeli saves it first (waiting up to 15 seconds). Pause stops both recordings until Resume. Safari's
calls can't be told apart from other apps' web views, so record a browser call in another browser or the call's app. Dictation waits while a meeting records. The sound is never written to
disk or sent anywhere, and the transcript does not go to the history or the statistics. If your microphone sends no
sound for half a minute, a note under the bar says so; a meeting with nothing in it says why: your microphone sent no
sound, sound came but no words could be made out, or nothing was said. When it ends, Murmeli logs only counts (seconds,
pieces, the microphone's channels), never what was said.

<p align="center"><img src="docs/main-meetings.png" width="640" alt="The main window at Meetings: the list of recorded meetings and an open transcript with the speakers' names and times"></p>

On macOS 15 or later, turn on Tell the other speakers apart in Settings → General to tell who among the others spoke. The first time, Murmeli
downloads a speaker model (about 35 MB, pyannote community-1 through FluidAudio). The app's sound is then kept in
memory until Stop (about 115 MB an hour), where it is told apart by speaker and each turn transcribed again: an hour
takes about half a minute on an Apple Silicon Mac, with about 750 MB of memory for that moment. The transcript then names Speaker 1, Speaker 2 and so on instead
of Others; Name speakers… in the bar after the meeting puts names in their place. With one speaker, when it would
lose words the live transcript had, or when it fails, the transcript keeps Others. A note you edited before naming
the speakers is never overwritten. A summary comes in a later version.

## Translation

On macOS 26 or later, Translate has the shortcut ⌥⇧T in a new installation (Settings → Dictation; an installation from
before sets it there first, and a shortcut you set before stays). Press it, speak German, French, Italian or English, press it again, and the text is pasted in
the language chosen under Translate into in Settings → Languages (English, German, French or Italian), translated with
the Apple Translation framework on your Mac. macOS downloads the languages once ("Download…" in Settings → Languages
asks it to); nothing is sent anywhere. App and website rules don't rewrite a translated dictation, and a dictation
already in the chosen language stays as you said it. With "Translate while talking" in Settings → Dictation, holding a second
key along with push to talk translates that dictation. The translation is checked like a rewrite, and for a time of
day it moves ("halb zehn" is half past nine); if a check fails, the text is pasted as you said it and the pill says
so. In tests about one translation in twenty into English, and one or two in twenty into German, French or Italian,
still changed a fact the check can't see, and German results sometimes mixed "du" and "Sie", so read it before you
send it.

## Rewriting

Settings → Rewriting (beta, off by default) rewrites what you dictate in the apps and websites you list, in the style
you pick: **formal** (the polite form of address), **informal** (the familiar one), **short** (the greeting and
the facts), **precise** (complete, unambiguous full sentences in your form of address; no legal review) or **developer** (your wording, with terms, commands, paths and spoken symbols as developers
type them: "dash dash force" becomes `--force`, "Swift sechs" becomes "Swift 6", "main ts" becomes `main.ts`). In AI editors whose chat attaches files by name (Cursor, Windsurf, Zed, and VS Code with
`#`), file names and paths outside a command get the sign: "check main ts" becomes `check @main.ts`. It runs Qwen3.5 4B (Apache 2.0) with llama.cpp on your Mac; no text is sent anywhere.

- Turning it on asks before downloading the model (2.7 GB from Hugging Face, checked against its
  checksum). It uses about 3 GB of memory while you dictate into an app with a rule or record a voice
  note, loads when you press the shortcut there or the voice note's and is freed after ten minutes without
  a rewrite. Remove model… in its … menu deletes it, after asking.
- Websites: in Safari, Chrome and other browsers, a rule for the website you are on (for example
  `mail.google.com`) wins over the rule for the browser and covers its subdomains; without one, the
  browser's rule applies. Murmeli reads the page's address only to pick the rule, compares only its host,
  and never stores, logs or sends it. Where a browser doesn't tell the address, the browser's rule applies.
  Switching to another tab or website before the text is pasted pastes it as you said it.
- A website's row shows its icon. While rewriting is on and Settings → Rewriting is open, Murmeli loads it from that
  website (or a subdomain of it) over https, without cookies, and keeps it on your Mac until you remove the rule; a site
  without one is asked again on a later start. The website sees your IP address, the time and that Murmeli asks, and your
  DNS resolver the website's name, nothing else. An icon kept on another website, a site that can't be reached, and
  local names such as `printer.local`, an IP address or a name that resolves to a local network address keep the globe.
- A rewrite takes about a second after you let go; a colored glow turns around the pill while it works. After 10
  minutes without a rewrite the model loads again while you speak, so the first one can take a moment longer.
- German, French, Italian and English are rewritten; German keeps your spelling (Swiss "ss" too).
  Other languages are pasted as you dictated them.
- Every rewrite is checked before it is pasted: if a number went missing or appeared, a name went
  missing, the language changed, the text got much longer, a question stopped being one, the model
  refused, or it took too long, your dictation is pasted as you said it. Numbers written as words
  ("half past nine") are not checked, so read a rewrite before you send it. The developer style may write a
  number you said in words as digits (a version such as "Node eighteen"), never a time like "halb zehn"; it
  got the expected terms right in about nine of ten test dictations, so check commands before you run them.
- Add app lists the apps in your applications folders and the ones running (Other app… picks any other); Add website adds
  a row to type the address into. Remove a rule with its … button, a right-click or the Delete key. While rewriting is off,
  the rules and the voice notes style can be read but not changed; turn it on to set them up.
- Never in password fields, in Murmeli itself or in password apps. The history keeps what was pasted.
- The info buttons of Apps, Websites and Voice notes explain each style, what it changes and what it keeps.
- Voice notes: notes keep what you said by default; "Voice notes" sets a style for them (notes up to 150
  words; longer ones stay as spoken). While rewriting is on, the model also writes each note's title and
  loads while you speak it. A note waits up to about 4 seconds for its title, longer with a style.

<p align="center"><img src="docs/settings-rewriting.png" width="540" alt="Settings, Rewriting: rewriting on, the language model ready, Mail formal, Messages informal and Notes short, the websites mail.google.com formal and web.whatsapp.com informal, and voice notes as spoken"></p>

## Languages

The speech model recognizes the language by itself and cannot be told to use only one. What the
language list does:

- If all your languages use the same alphabet, the model is held to it, so a short word never comes
  out in Cyrillic or Greek letters when you speak German.
- The clean-up works out the language of each dictation among yours. A dictation of fewer than four
  words counts as the language you use most, which Murmeli learns as you dictate (counts only).
- A dictation under three seconds is played to the model after a short recorded sentence in your main
  language, and only the words after it are kept. On its own a single word has too little context:
  in a test with 60 German single words from three macOS voices, 29 came out right without it and 34
  with it ("Nein" was heard as "nine", "Hallo" as "hello"); 8 short English phrases stayed English.
  Because a context sentence can also pull short phrases of another language towards it, it is only
  used when you speak one language or one language makes up at least 60 % of your last dictations
  (after ten). If the model then drops the words, the plain result is used. When English is one of your
  languages, a short dictation is first heard without the sentence, and that result is kept when it has three words
  or more: the sentence turned English terms into German ones ("History als File" came out as "History als Pfeil"),
  while one or two words still need it ("Ja" alone is heard as "Yeah").
- German has one spelling setting, Germany and Austria or Switzerland ("ss" for "ß", 30'000 for 30.000). The model
  hears no difference between dialect and Standard German, so the spelling follows your choice, not
  your accent, and German can't be added twice.

## Fillers and self-corrections

The clean-up runs on the text, with rules that work the same in all five languages:

- Filler sounds are removed wherever they are: "ähm", "äh", "öhm", "ehm", "uh", "uhm", "euh",
  "hm", "mm". English "um" and "er" are removed in English text only, because they are real words
  in German. A lone "M" counts only at the start of a sentence ("Grösse M" stays).
- A correction is recognized when the speaker says a word like "nein", "no", "non", "sorry",
  "I mean", "ich meine", "cioè", "anzi" or "perdón" between pauses, and then repeats the word the
  mistake started with ("um 3, nein, um 4 Uhr" becomes "um 4 Uhr"), or replaces one number or one
  name with another ("am Montag, nein, Dienstag" becomes "am Dienstag").
- When a sentence could be read either way, it is left alone: deleting words you meant is worse
  than leaving a correction in. A dictation that is only a filler writes nothing.

## How it works

```text
shortcut ─▶ AVAudioEngine (16 kHz mono, memory only)
              │  every ~1 s while speaking: transcribe the clip so far ─▶ live text
              ▼
release  ─▶ Parakeet Ultra on the Neural Engine (via FluidAudio)
              ▼
           dictionary words rescored with Parakeet CTC 110M (if any)
              ▼
           replacements, casing, spacing
              ▼
           the whole dictation a snippet's phrase? its text, pasted as written (skips the next step)
              ▼
           rewritten with Qwen3.5 4B via llama.cpp (only in apps and websites with a rule, then checked)
              ▼
           clipboard ─▶ ⌘V ─▶ app reads it ─▶ clipboard restored
              ▼
           field watched for a hand correction (only with Words from corrections on)

voice note ─▶ the same recording and clean-up ─▶ a new .md file in the notes folder (never pasted)
translate  ─▶ the same recording and clean-up ─▶ translated and checked (Apple Translation, on the Mac) ─▶ pasted
```

- `Sources/MurmeliKit`: pure logic with unit tests (dictionary format, fillers and self-corrections,
  text clean-up, shortcut model, statistics, history).
- `Sources/Murmeli`: the app (menu bar, overlay, settings, audio, hotkeys, paste, model).
- Key combinations use Carbon hot keys (no permission needed, the key press never reaches the
  front app). Single modifier keys are watched with event monitors, which need Accessibility access.

## Develop

```bash
make test       # unit tests
make app        # build/Murmeli.app
make tools      # build/tools/Murmeli.app, the app with the command-line tools below
make run        # build and open
make check      # the checks every change must pass, in five languages (see docs/releasing.md, "What the checks cover")
scripts/check.sh --stage release   # those and the release checks, with the end-to-end dictation test
```

### Translations

All user-facing text lives in `Resources/Localizable.xcstrings` (and the microphone prompt in
`Resources/InfoPlist.xcstrings`). Xcode opens these String Catalogs as a table; they are plain JSON
otherwise. Write the English text in the code (`Text("…")`, `String(localized: "…")`), then add the
translations to the catalog. `make check` fails if a string is missing or not translated into German,
French, Italian and Spanish. To see the app in one language without changing your Mac:

```bash
build/Murmeli.app/Contents/MacOS/Murmeli -AppleLanguages "(de)"
```

Transcribe a file with the same pipeline as the app, useful for testing and benchmarking (the tools are only in the build
`make tools` makes, not in the app itself):

```bash
build/tools/Murmeli.app/Contents/MacOS/Murmeli transcribe recording.wav --dictionary my-dictionary.txt --runs 3
```

Test the whole dictation flow (shortcut, recording, paste) with a test build that records from a spoken
clip instead of the microphone; it needs the one-time setup in `docs/releasing.md`:

```bash
TEST_HOOKS=1 scripts/build-app.sh
scripts/test-dictation.sh
scripts/test-first-start.sh   # first start with no models, from a local mirror
```

Render the overlay states, the settings pages and the main window to PNG files:

```bash
build/tools/Murmeli.app/Contents/MacOS/Murmeli render-previews previews/
```

Draw this README's pictures, with made-up content (`light` or `dark`):

```bash
build/tools/Murmeli.app/Contents/MacOS/Murmeli readme-pictures pictures/ light -AppleLanguages "(en)" -AppleLocale en_US
```

`scripts/build-app.sh` signs with your first "Apple Development" identity if you have one (set
`SIGN_IDENTITY` to choose another). With an ad hoc signature macOS asks for Microphone and
Accessibility access again after every rebuild.

Releases (signed and notarized disk image, update feed and Homebrew cask) are made with
`scripts/make-release.sh`; see [docs/releasing.md](docs/releasing.md).

## Uninstall

With Homebrew, `brew uninstall --cask murmeli` removes the app, and `brew uninstall --zap --cask murmeli`
also removes the speech and rewriting models, the history, the settings and a dictionary in Murmeli's own folder. The Murmeli
folder (`Documents/Murmeli` or the one you chose, with your dictionary, voice notes and synced settings) stays where it is;
delete it in Finder if you want. Without Homebrew:

1. Quit Murmeli and delete `/Applications/Murmeli.app`.
2. Delete `~/Library/Application Support/Murmeli`: the speech and rewriting models, the history and a dictionary that never
   moved to the Murmeli folder are in there. The Murmeli folder stays here too. History exports stay where you saved them.
3. Optionally: `defaults delete io.github.nolvane.murmeli` (settings and statistics, the dictionary's counts too), and remove Murmeli from
   System Settings → Privacy & Security → Accessibility and Microphone.

## License

MIT, see [LICENSE](LICENSE). The speech models are licensed under CC BY 4.0, the FluidAudio SDK
under Apache 2.0, the Sparkle update framework under MIT, llama.cpp under MIT and the rewriting model
Qwen3.5 4B under Apache 2.0; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
