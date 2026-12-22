# Releasing Murmeli

A release is a disk image (`Murmeli-<version>.dmg`) signed with a Developer ID and notarized by Apple,
published as an asset of a GitHub release together with the Sparkle appcast, plus a cask in the
Homebrew tap `nolvane/homebrew-tap`. `scripts/make-release.sh` builds all of it locally and publishes
nothing; publishing is done by hand, as below.

## Once per Mac

1. **Developer ID certificate.** In Xcode: Settings → Accounts → Manage Certificates → + →
   Developer ID Application. `security find-identity -v -p codesigning` then lists it.
2. **Notarization credentials.** Create an app-specific password for your Apple Account
   (account.apple.com → Sign-In and Security → App-Specific Passwords). Keep the profile in its own keychain
   file, so it does not depend on the keychain `notarytool` picks by itself (D-33). You type both passwords
   yourself; nothing else needs to see them:

   ```bash
   security create-keychain ~/Library/Keychains/murmeli-notary.keychain-db
   security set-keychain-settings ~/Library/Keychains/murmeli-notary.keychain-db
   xcrun notarytool store-credentials murmeli-notary --apple-id <apple-account> --team-id <team-id> \
     --keychain ~/Library/Keychains/murmeli-notary.keychain-db
   ```

   The first command asks for a password for the new keychain (use one; an empty one lets any program
   of yours read the app-specific password). The second sets no timeout and no lock on sleep. Then tell the
   script where it is, with the full path (no `~`, no relative path), for example in `~/.zshenv`:

   ```bash
   export NOTARY_KEYCHAIN="$HOME/Library/Keychains/murmeli-notary.keychain-db"
   ```

   The script uses the profile `murmeli-notary` (set `NOTARY_PROFILE` for another name). Unlock the
   keychain once per login with `security unlock-keychain "$NOTARY_KEYCHAIN"`; the script says so when it is
   locked. Without `NOTARY_KEYCHAIN` the profile is looked up in the keychain `notarytool` picks, as
   before. If `store-credentials` is run without `--keychain` it saves there, and `security` cannot see it:
   check a profile with `xcrun notarytool history --keychain-profile murmeli-notary [--keychain <file>]`.

   When `make-release.sh` stops at the credential check, its message says which case it is:

   | Message starts with | Meaning | What to do |
   |---|---|---|
   | The notarization profile … was not found | No such profile in that keychain. | Run `store-credentials` again, with `--keychain` when `NOTARY_KEYCHAIN` is set. |
   | Apple rejected the app-specific password | The password was revoked (for example after a change of the Apple Account password) or is wrong. | Create a new app-specific password and store the profile again. |
   | The keychain … is locked | The keychain file is locked. | `security unlock-keychain "$NOTARY_KEYCHAIN"` |
   | NOTARY_KEYCHAIN … does not exist, or … must be an absolute path | The variable is wrong. | Fix the path. |
   | notarytool could not check the credentials | Something else, for example no network. | Read the line it shows and try again. |

3. **Sparkle signing key.** Updates are signed with an EdDSA key so that only you can ship one:

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   It keeps the private key in your login keychain and prints the public key. Put the public key
   (the base64 text only) into `packaging/sparkle-public-key.txt` and commit it. Back up the private
   key (`generate_keys -x <file>`, store the file in your password manager, then delete it). If it is
   lost, a new key can only be rolled out in a disk image signed with the same Developer ID.
4. **Homebrew tap.** A public repository `nolvane/homebrew-tap` with the cask in `Casks/murmeli.rb`;
   `brew install --cask nolvane/tap/murmeli` then finds it.
5. **End-to-end dictation test** (Local CI's release stage, #45). Build the test build once with
   `TEST_HOOKS=1 scripts/build-app.sh` (signed with your Apple Development or Developer ID identity; it
   refuses ad hoc). Then in System Settings → Privacy & Security → Accessibility allow "Murmeli Test"
   (`build/test/Murmeli.app`, add it with +) and "Murmeli Test Keys" (`build/test/Murmeli Test Keys.app`),
   which sends the test's keystrokes. Both grants stay across rebuilds as long as the signing identity
   stays, whether Terminal or an agent runs the checks. The test uses right Control and Control-Option-Shift-F19 and
   takes the keyboard for about a minute. Quit your installed Murmeli before the release stage: each end-to-end check
   compares your Murmeli data before and after, a running Murmeli changes it by itself (dictations past their
   retention, settings from another Mac, notes), so the checks refuse to start while it runs (#258, D-131). The first-start check
   (#93) adds about a minute and a few seconds of keys; it downloads nothing from the internet. The rewriting
   check (#95) needs the rewriting model in Murmeli's Models folder (`scripts/test-rewriting.sh` downloads it on its
   first run) and takes the keyboard for about two more minutes. The model files check (#94) works on a clone
   of your models and takes a few minutes more, most of it preparing the speech model again after its restart. The dictionary folder check (#96) takes
   the keyboard for about ten seconds, the lock, wake and microphone check (#98) for about fifteen. The update check (#97) builds two small
   versions of "Murmeli Update Test" and takes no keyboard; it never uses the release key or the keychain.
   The meeting check (#112) records the sound of a player through the test build's process tap (macOS 14.2 or
   later): allow "Murmeli Test" once under System Settings → Privacy & Security → Screen & System Audio Recording →
   System Audio Recording Only (macOS asks on the check's first run). It takes no keyboard and plays nothing aloud.
   It then records the microphone for 4 s as a meeting does (#262): the terminal that runs Local CI needs microphone
   access under Privacy & Security → Microphone; without it the check fails saying so.

6. **Translation languages (Local CI merge, #65).** macOS 26 or later, with every pair of German, French,
   Italian and English installed: System Settings → General → Language & Region → Translation Languages, download
   the four. `scripts/test-translation.sh` fails naming the missing pairs until then. Apple's output can change
   with a macOS update; when a pair then translates fewer, read the printed results before re-recording
   (`--record`) the baseline.

## Each release

1. Set the version in `Resources/Info.plist` (`CFBundleShortVersionString`): before the first notarized test build after a
   release, since `make-release.sh` refuses a version that already has a tag on this Mac or on GitHub (#288). Add its section to
   `CHANGELOG.md`, write the release notes to `packaging/release-notes/<version>.md` (Markdown, shown
   in the update window), commit everything, and run Local CI with the release stage.
2. Build:

   ```bash
   scripts/make-release.sh 1.0.0 packaging/release-notes/1.0.0.md
   ```

   It builds and signs the app, has Apple notarize it, puts it in a disk image with a link to
   Applications, signs and notarizes the disk image, checks both with Gatekeeper, writes
   `dist/updates/appcast.xml` (signed, only the newest version) and `dist/murmeli.rb`. It stops before anything is
   built when `v1.0.0` is already a tag or GitHub can't be asked, and before anything goes to Apple when the keychain's
   update key isn't the one in the app: installed copies would refuse the update. Restore the right key then
   (`generate_keys -f <file>` with your backup). macOS may ask once whether the key tool may read the key.
3. Install that disk image and try it. Copy "What the checks cover" (below) from the commit the test build was
   built from into the release issue, next to "What to try". Then tag the commit it was built from and push the tag. Publish
   as a draft first, so the feed never points at a release without its files:

   ```bash
   gh release create v1.0.0 dist/updates/Murmeli-1.0.0.dmg dist/updates/appcast.xml \
     --verify-tag --draft --title "Murmeli 1.0.0" --notes-file <the version's changelog section>
   ```

   Check the draft, then publish it (`gh release edit v1.0.0 --draft=false`). Installed copies find it
   through `https://github.com/nolvane/murmeli/releases/latest/download/appcast.xml`.
4. Copy `dist/murmeli.rb` to `Casks/murmeli.rb` in the tap, run `brew audit --cask nolvane/tap/murmeli`
   (Homebrew loads casks from other taps only once trusted: `brew trust --cask nolvane/tap/murmeli`),
   and merge it through a pull request. Installing with the full name, as the README says, trusts the
   cask by itself.

`scripts/make-release.sh --test 1.0.0` builds a disk image with the development signature and no
notarization, to check the packaging on a Mac without a Developer ID. It also builds a version that is already
published.

## What the checks cover

`scripts/check.sh` runs these, by stage (each stage includes the ones before it). A change to what Local CI checks
updates this section in the same pull request (D-46). The release issue gets a copy of it from the commit the test
build was built from, next to "What to try"; the release notes never mention the checks, because Sparkle shows them
to every user.

### Quick

| Step | What it drives | What it checks |
|---|---|---|
| Secret scan | gitleaks over the repository | no keys or tokens in the code or history |
| Build with warnings as errors | `swift build` | the app compiles without warnings; the localizable strings are emitted |
| Translations | `scripts/check-translations.swift` | every string is translated into German, French, Italian and Spanish, and no English text uses a British spelling (#153) |
| Unit tests | `swift test` | MurmeliKit's pure logic: the design system's colors (4.5:1 for every text and ground pair, also with each of macOS's accent colors) and that no view uses a control look, text style or color of macOS's outside the shared styles (#213), a slider included, whose knob edge and filled part reach 3:1 (#231); the slider's steps: a value's step, a click's nearest step and the arrow keys stopping at the ends (#231); Murmeli's own sounds (start and stop clicks of at most 0.1 s, no louder than the system sounds they replace, start above stop, the error two clicks below both, each fading in and out, #150); dictionary, clean-up, shortcuts, statistics, history (with the app's bundle identifier kept, an older file read, and the identifier never searched or exported, #162), rewriting prompts and checks; the clean-up's tuning and held-out sets against their baseline (#123, `scripts/test-disfluencies.sh`); every vocabulary pack word checked against the spell checker in five languages (#110); file references for AI editors: which apps get `@` or `#`, file names and paths with the sign, none inside a command or on library names (#140); read aloud: what is read, password fields and apps refused, a concealed copy never used, the voice language per text (#132); a meeting's transcript in time order, one turn per source, the clock and which helper processes belong to an app, when a call is offered (microphone and sound together for four seconds, once per call, withdrawn after two reads without the microphone, never while busy or for Murmeli itself, #226), when a meeting ends by itself (armed only after the app had the microphone, a stop only after the microphone and the sound were let go for 15 s, a question when the sound stays open or after five quiet minutes, Keep recording holding it, two minutes without an answer, paused, a failed read, #264), the pill's places (the nearest edge centre, the panel 8 pt inside the visible area, other displays and a side Dock, an unknown stored value read as the bottom, #263), and the speakers' turns: numbered by who spoke first, joined across short pauses, overlaps clipped, long turns cut at a pause and padded, too few words falling back, names cleaned (#112) |
| Notarization check | `scripts/test-notary.sh` against a fake `notarytool` | the release script stops with the reason when notarization fails |
| Release stops | `scripts/test-release-guards.sh` with a throwaway `origin`, a stand-in key tool and stand-ins for everything the release script builds, signs or sends (#288) | a version tagged on this Mac, on `origin` or on both is refused before anything is built, and so is one whose tag can't be asked for; `--test` still builds it; a missing or different update key stops the release before anything goes to Apple, with no appcast; a new version with the right key goes through |
| Time limit on say | `scripts/test-voices.sh` against a stand-in `say` with a 2 s limit (#254) | every test script's `say` (through `scripts/voices.sh`) keeps a normal call's file, output and exit status and a failure's status without a retry; a hang is stopped at the limit, its part file removed, tried once more with one note naming the script, line and voice; a second hang fails with 124 naming the call and leaves no process; also under `set -E` with an ERR trap; a hanging voice list fails with its own line |
| Installed Murmeli check | `scripts/test-owner-app.sh` against stand-in apps with made-up bundle identifiers (#258) | an app with the installed Murmeli's identifier counts as running and the test build's, the key app's and the update test's never do; the owner's data check names a Murmeli started during the run and stays quiet when nothing changed; also under `set -E` with an ERR trap |
| App bundle | `scripts/build-app.sh` | `build/Murmeli.app` assembles and signs |

### Merge

| Step | What it drives | What it checks |
|---|---|---|
| End-to-end transcription | `scripts/test-transcription.sh`, macOS voices in five languages | transcripts, the dictionary, a snippet's phrase said alone (its lines pasted) and inside a sentence (left as said, #108), spoken signs and numbered lists in German and English and the sign word inside a sentence (#120), "Ja" and "Nein" alone with German only and with English as a second language (D-13, #114) and the words on screen (of the window you dictate into and of other windows, versioned names); files (#117): two minutes of speech in 12-second pieces come out complete without a doubled or lost word, the file unchanged, AIFF, WAV, CAF and MP4 open, a silent and a damaged file say why |
| End-to-end rewriting | `scripts/test-rewriting.sh`, the real rewriting model | no language and style (formal, informal, short and precise, #116) rewrites fewer or sends more back than `baseline.json`; voice note titles; the developer style keeps all expected terms in no fewer of its 76 dictations than the baseline (#80), and none that had them all in the baseline loses one (#122) |
| End-to-end translation | `scripts/test-translation.sh`, the Apple Translation framework | every pair of German, French, Italian and English, 36 dictations: no pair pastes fewer translations than `translation-baseline.json`; the app links Translation weakly (#65) |
| UI checks | `Murmeli demo check` in five languages | the shared controls by click, their focus ring only with the keyboard (a text field's always), a pop-up menu's choices, role and value, its menu Murmeli's own (#249): opened by a click, Space and Up on the unseen stage, under the pop-up with left edges together and at least as wide, the chosen one checked and marked, the surface pressed while it is open, a click on a choice, a press, drag and release, Down and Return choosing, a letter choosing without opening it, Esc and a second click closing it with the choice kept, VoiceOver's press on the cell and the button opening it, none opening or choosing while it is off, every pop-up of every settings page offering its choices with the chosen one checked inside the visible area, and the meeting reminder's Record choosing an app with C and Return, its panel set to take the keys; and at most one main button per settings page and setup step (#213); the slider taking the nearest step on a click with no ring, and a step per arrow key after Tab up to both ends (#231); unseen (#190): no visible window or panel of the check on a display (help popovers, which AppKit keeps next to their button, drawn transparent and letting clicks through) and Murmeli never the active app, sampled every 50 ms, each permission grant asking once to activate (counted, not done); settings synced between two Macs through one folder (#121): off without a folder, the folder's settings taken when turned on, a change shown without a restart, changes made apart all kept and the newer one winning, rules added on both and a removed one staying gone, a newer version's setting and rule style kept but not used, a damaged file changing nothing, turned off keeping the settings, a dictionary copy merged and gone; the Murmeli folder (#200): an installation from before moved in with stand-in folders (the dictionary copied and the old one kept, notes moved with a taken name kept, this Mac's sync file moved, sync reading the folder's Settings), a folder whose dictionary is there kept, back to the default folder (#233): "Use the default folder…" shown only with another folder in use, asking the move's question (saying when the default folder's dictionary is used), Cancel changing nothing, Move taking the dictionary in use along with the button off meanwhile, and refused during a meeting, from a folder that can't be reached and with Documents declined, a move held by a meeting and one that can't make its folders changing nothing, General's folder section first and no other page with a folder choice; a note always editable like a notebook (#199): shown ready to type in, saved after a pause and on leaving to the same file with one line break, renamed after its first line on leaving with its date kept and never over another file nor while a meeting writes it, a new note getting a file only with text, a change made elsewhere shown when not typed in and, when typed in too, the typed text saved as a new note next to it (also in the same second), a deleted note not made again with its text kept and a failed save asking before leaving, Markdown styled with its signs kept, 5,000 lines read off the main thread and a keystroke in them under 50 ms, a gone folder not made again; dictating into a note with a stand-in dictation: at the cursor fitted to the sentence as a paste is, saved, a second press passed on to end it, no start while another dictation runs, and a note left meanwhile getting the text at its end; a note's lines as wide as the note at the usual, a wide and the smallest window, keeping the selection, and the list's edge (#229): grabbed on and beside the line, dragged wider and narrower, held at 200 and 480 pt and at the note's 320 pt in the smallest window with the dragged width back after, VoiceOver's splitter and increment, kept after another section and a restart, 260 pt on a new installation and after a double-click, never synced, the list's header and rows whole at 200 pt; the notes list's rows with title and preview, a dictated note shown, search by text, none found and cleared, Delete showing the next note; a meeting ending by itself (#264) with stand-in call reads and clock: the call ending stops and saves it, a drop of a few seconds, an app that never had the microphone and a failed read don't, "Stop recording?" when the microphone was let go with the sound open (Stop, Keep recording until the microphone comes back, unanswered for two minutes), paused, the app quitting, the switch off, five quiet minutes without an app, the question's panel without the keys, the call watch handing the app's flags to the meeting with the offer switch off too and keeping the offer's state after it; the Beta mark on meetings (#267): the menu badge on the meeting item only, the tag on the sidebar's Meetings row only with its name whole beside it, on the reminder card and on the beta settings (#264 adds a fourth); the Dock icon and menus while a window is open: shown with the first window, kept while another or a minimized one is open, a minimized one closed without the Dock's restore (that restore is a release check, #260), gone after the last one closes, and the app, Edit and Window menus with their shortcuts (#149); every settings page with its title and the sidebar listing every pane (no Dictionary, #169, and no History, #182; Settings opening on General from closed, an open window keeping its page and About Murmeli opening About, #182; the word switches in Dictation and Choose folder… in General), each page shown whole or scrolling from its top and with a mouse wheel event over it, and a wheel event over a list leaving the page where it is (#182, #184), info buttons scrolled into view, and switching between pages keeping the window's size (#157), every setting's help at most two lines, the styles explained behind the info buttons of Apps, Websites and Voice notes after their own text, in the menus' order with Voice notes' As spoken first, and the tallest at most 640 pt in five languages (#238), website icons with a stand-in loader that never goes online: a site's icon in its row and the globe without one, nothing loaded while rewriting is off or for a local name or an IP address, each site once, kept for a new start, deleted with its rule and loaded again after an Undo, a load not cut off by a new rule or leaving the page, a plate under a dark mark on a dark ground only, a large icon kept at 64 px, text, a PDF and a 2,100 px picture taken for no icon, `localhost` not on the internet, and the real loader's session without cookies, cache or stored passwords (#237), the pill's places (#263): a drag to each of the four places on the stage chosen, stored and snapped to, never stopping the recording, the pill
upright at the left and right and lying at the top and bottom, the upright pill taking a click on itself and none beside
its rounded end, a message there leaving it 44 pt wide (#273), a move under 4 pt still a click, clicks beside it going through after the release, a held pill not hiding, the top place below the meeting bar, the panel never key; a click on the pill (#230): the panel taking
the mouse only on the pill's capsule (not beside its round ends, above it or away from it), the stop square under the
pointer on a listening dictation's and a voice note's pill only, a click sent through the panel stopping once (also a
double click), a transcribing pill and a message taking a click and stopping nothing, the clicked pill still taking a double
click's second click after it hid, and the panel letting everything through once it is gone, each page's name where the app's pages have it, its settings starting under the page's title and as wide as the page up to 900 pt at four window widths up to 1,650 pt (#232), and every page reaching its last line after a resize (#215), the style and language pickers, permissions and the Accessibility grant, the setup assistant (every step on the page's ground up to the window's top under a clear title bar, the step clear of the window's buttons (#239), the model states, the tutorial from Settings → About, coming back after the Accessibility and microphone grants), the main window (History, Notes, Dictionary and Statistics with sample data, the Dictionary section with its lists, import and export, the added word's mark, deleted with Delete, and its info buttons, without its switches, #169; the notes states with and without the voice note shortcut and New note enabled only with a folder that is there (#185), a saved note appearing, 400 notes, the Meetings page (#240): after Notes in the sidebar and reopened on, only the recorded meetings newest first (also renamed, with an edited heading and in English) and Notes without them, a folder with only meetings showing Notes' empty page, looking at a meeting changing no file, its text shown to edit, search by text, Record meeting… and Stop meeting calling the menu's toggle, a meeting's file listed first once made and growing in the note shown, the note read-only with its line while it
records, following a two-hour transcript's new end in under 50 ms, staying where scrolled up and editable after Stop
(#275), a meeting's title without a sign and its speaker names bold, the time not (#272), the window opening at its
default size with a meeting's title whole in the list (#276), the bar's Open showing the meeting selected, no meetings and a gone folder, and 200 meetings among 400 files listed in under 2 s; the list never narrower than its header needs (#240), Return and a double-click opening notes, the section kept, never larger than the screen, #118; the settings pages in its sidebar, Settings… opening General from another section and after closing, keeping a settings page, a pane asked for, the page in the main window and scrolling with the wheel, and no settings window of its own, #181; the sidebar's light tint on the shown section only, a click and the arrow keys moving through it on a freshly shown
window and after a click (#181), the header of every page (#214: its name at one place, every function there, whole and not overlapping at the window's size and its smallest, a click on a control's upper edge, its empty parts moving the window, its line once content is beneath, the flat grounds in light and dark, the window's buttons never moving), the light and stronger ground of a chosen row in the sidebar, the Dictionary and Notes without a border, its text keeping its color, Settings at the sidebar's bottom opening their own view with a way back by button, Esc and ⌘[ and no second window (#197), the translation section on Settings → Languages and on no other page (#201), a read-aloud voice row per spoken language with a voice and the hint to more natural voices only when one has plain voices only (#202), the settings sidebar's search finding every setting by its title in each language and a
click on it opening its page with the row in view, no match saying so and a cleared field showing the sections again
(#181, D-97), every history row's text as wide as its row and showing up to six lines, at the
window's size and its smallest (#181), the window's content area the same in every section, Undo (#216: a dictation out of the file at once and back as it was, by the button and by ⌘Z, never twice, not after "Don't keep" or a closed window; a note back with its date and the last words typed, next to one of the same name; words with their counts), the rows' menus (#216: what a right-click offers in the Dictionary, the History and Notes, for one and for several rows, and that it chooses the row, also the clicked word while the new row is open; Delete from the menu with one Undo; Delete and Remove last behind a divider, also for one that is off (#236); the … buttons only on chosen rows, inside the row and over no text, and their menu under the button with right edges together; Murmeli's own menu (#228): opened by real right-clicks and a Control-click on the unseen stage, at the pointer and inside the visible area, at least 160 pt wide, never taking the keyboard or moving the window's focus, the arrows skipping dividers and items that are off, Home, End and typing, Return running the marked item, Esc and a click outside closing it running nothing, a click on an item that is off doing nothing, a click and press, drag and release running an item, at a corner opening above and to the left, a menu taller than the stage scrolling to its last item, VoiceOver reading a menu of menu items and pressing one; the shortcut field's right-click offering Change, Use the standard shortcut and Remove; the header and settings menus (#248): the History's … with Export history… and Clear history…, both off without dictations, Add language with the languages not chosen and All languages last behind a divider only when some are chosen, opened under its button inside the stage with typing moving to a language, the speech model's Show in Finder off once its files are gone, Add app with Other app… last behind a divider, opened without taking the keyboard, and the rewriting model's Show in Finder and Remove model… last; VoiceOver's actions in the Dictionary; the History's click, arrow keys and Delete), the shortcut fields (#215: all end at the same edge, the standard shortcut refused while another row has it, the refusal giving way once that row changes; #224: one field recording at a time, starting a second ending the first's, and the shortcuts paused until no field records, also when the page is left while one records), the lists inside the settings (#215: no list scrolls inside a page, 30 apps, an added app and website in view, a website added in place, refused while invalid or already there, saved when valid, dropped with Esc, removed with the Delete key, the line of an empty list, off while rewriting is off and then removing nothing, Add app without password apps or Murmeli, a clicked language removed with the Delete key and the last one kept; German's two spelling choices named by country, each shown whole when chosen, also at the window's smallest size, #235), the Dictionary as one table (#198): filling the section at the window's smallest and a large size, 40 pt rows with hairlines and no border or alternating rows, 2,000 words, Add word opening a row at the top and Return the next one, a click into another row while a word is typed or changed saving it and choosing the clicked row, a refused edit kept when Add word is pressed, a changed word saved when the page is left, a click after Esc still choosing its row, Esc clearing the search, a duplicate refused at the row and kept, Esc dropping the new row, Return editing in place, the field's ground and ring exactly while a field is typed in (a new row, an edit in place with its text unmoved, Write instead after Return and after Tab, gone after Return and Esc) and the new row's placeholders whole at the main window's default size in every language (#231), Delete of two rows with undo and redo in their place, a new snippet's text opening at its row, the empty state with one main button, a read-only file turning editing off, the search filtering and saying when nothing matches, the chosen list kept across sections, and its column header unchanged after scrolling, and 100 pointer moves over a year's heatmap each shown, at most 16 ms P99, and every point of a square and its gap taken for that square at four widths, the grid filling each width up to 16 pt squares and 180 new widths each laid out within 16 ms P99 (#227); the Statistics page with its period control only in Statistics, four tiles in one row and two by two at the smallest size, each with its symbol, the activity grid as wide as its card or centered at its largest squares (#227), nothing wider than the page, 300 moves over a year's bars each shown and marked within 16 ms P99, and the empty page with the period control and Reset disabled (#203), #184), the history view (Keep dictations in its header showing the stored choice and no button to Settings, #182; each row's app icon or the placeholder at 24 pt, level with the first line and every text starting at the same place, #162; 2,000 dictations, and a search, a cleared search and a deleted row in 400, #135; with Export history on and off, handing over every dictation during a search, and the export file written readable only by you, or failing in a read-only folder, #113), the vocabulary pack menu in the Dictionary's "…" menu (#236: Import…, Export…, the packs under their title with a checkmark, Open dictionary file and Show in Finder, no empty row or doubled divider, the pack off to click in a read-only file and every item off with a folder that can't be reached, the checked pack removing it and the one off asking with its sheet), its sheet with every word and Escape cancelling it, and adding and removing the pack (#110), the snippets (filled and empty) and the snippet text popover's field (#108, #198) and the menu (its entries in their groups and order, and none of the four moved to the main window, #183); it fails when AppKit warns about a reentrant table operation in any language (#135), and the file windows (#117): only audio and video taken, a damaged file says why, a file waits for the model and the next for it, Cancel and closing a window stop only that file; a meeting from stand-in sources (#112): Me and Others in the notes folder's file while it runs, the bar's wave moved at
the microphone's pace by the louder source, at rest while paused and let go at Stop (#274), quiet speech after a silence
written with its own time (#275), a pause left out of the clock, Stop done within seconds with only one .md file, the two-hour limit, a screen lock, the app quitting with the microphone going on, the app's sound failing to start, the hint after only silence from the app, the app's processes looked at again, a model failing every piece ending as failed, a notes folder that can't be written said while recording with the transcript kept for Copy, nothing said leaving no file, a microphone and an app's sound that go away said, tried again and back, their silence never ending the meeting, Resume without a microphone staying paused (#281), a side that starts late written with its own time, also told apart (#282), the start time in the title at every write, a transcript that couldn't be saved asked about by Close, Record meeting… and Quit and saved again, a piece that never finishes not holding a quit, "Restart now" waiting for the process to end, a saving meeting keeping quitting waiting, speaker separation with a stand-in separator (Speaker 1 and 2 in place of Others, names written, a failure keeping Others and saying so, one speaker keeping Others, a note edited meanwhile never overwritten by names), and the reminder and bar sizes, the panel holding the whole reminder (with an app, the speaker switch and an error), the bar with two notices and the naming card with five speakers inside the visible area, the bar busy for the Meetings page while a meeting records or saves and not after, each write of its file told, and Open showing the meeting in the Meetings page (#240), its top edge kept when the reminder grows, the bar at the top centre (#265: the capsule 44 pt high while recording and paused, its top 8 pt below the visible area's top), and the reminder's one line besides the switch's note only before the model is there (#225); a call noticed in another app from stand-in reads (#226): the reminder by itself with that app chosen and without taking the keys, gone when the call ends unless clicked, not again for the same call after Cancel, offered again for the next call, none while dictating and the call offered afterwards, none while a meeting's bar is shown and not for the same call after its recording, the offered reminder gone when the switch is turned off, none for Murmeli's own microphone, an app that only listens or a short voice message, none with the switch off, and the switch on by default and synced (the real Core Audio flags and a real call are a hand check) |
| Test build | `.build/test-hooks` | the test build of the end-to-end dictation compiles |

### Release

| Step | What it drives | What it checks |
|---|---|---|
| Release checks | the built app bundle | signature, entitlements, icon and notices, the update settings (daily check on, never installs by itself), Info.plist's feed and the release key only, llama.cpp signed and Apple Silicon only, no build path in the binary, no test hooks, test options or test identifiers |
| End-to-end dictation | `scripts/test-dictation.sh`: the test build in English whatever the Mac's language (#255), a spoken clip, push-to-talk and hands-free into a text field of another app | the words arrive, the clipboard comes back, no step holds the main thread over 50 ms, words from corrections (the same hand correction counted twice, the word then in the dictionary and the correction ignored after that, #255), voice notes (saved, Esc, a folder that can't be written); a real click on the pill where Accessibility shows it (#230) ending a hands-free dictation, a push-to-talk hold (letting go afterwards starting and ending nothing) and a voice note, VoiceOver's press on its "Stop dictation" button ending one, and the text field's app still in front after each |
| Window restore from the Dock | `Murmeli demo restore-check` (#260, D-132) | a minimized main window keeps the Dock icon and comes back when shown again, through the Dock's real restore: not minimized, visible, the Dock icon kept, twice on the unseen stage without activating and twice on the display the way the running app shows it; may make Murmeli the active app, so it runs here and not in the unseen UI checks |
| First start | `scripts/test-first-start.sh`: an empty model folder and a local mirror on 127.0.0.1 | the models download from the mirror in order (downloading, preparing, ready), the keyword model too, a dictation works; with the mirror stopped the model fails within its limit |
| Rewriting by app | `scripts/test-rewriting-apps.sh`: stand-in apps without a rule, with an app rule and as a browser with a website rule, each with a plain and a web field | no rule pastes as dictated; the app rule rewrites formal in both fields; the website rule wins and rewrites short; a voice note is titled by the model and, with a style, rewritten; a German clip with the translate shortcut is pasted in English into the app with the rule, not rewritten (needs macOS 26 and the German to English pair); with a developer rule in a stand-in the test build counts as an AI editor, a developer clip's file name comes out as `@main.ts` (#140); the main thread stays under 50 ms while the model works; the step log holds no text |
| Read aloud | `scripts/test-read-aloud.sh`: the test build reads silently from the text field app | selected text is read with its length logged and the clipboard unchanged; a second press and Esc stop; nothing selected gives a notice and reads nothing; a dictation while reading stops the reading before the recording and is pasted; the step log holds no read text (#132) |
| Model files deleted | `scripts/test-model-files.sh`: a clone of the models, deleted while the app runs | Settings says the files were deleted, dictation still works, rewriting falls back to the dictation as spoken; after a restart the speech model comes back from the mirror and the rewriting model stays not downloaded |
| Dictionary folder | `scripts/test-dictionary-folder.sh`: the `dictionary-folder`, `dictionary-import` and `dictionary-export` commands | an empty folder gets a copy, a folder with a dictionary keeps it, an edit reloads before the next key and its replacement applies and is counted once (#109), a snippet in the edit is read with it and not boosted (#108), the export is the file as it is, an import adds only what is missing and grows the word boosting list, the same file again adds nothing, a read-only dictionary, a file that is not text and a missing folder add nothing and say why (#110), a missing folder is reported, nothing created and no counter lost |
| Lock, wake, no microphone | `scripts/test-lock-wake-mic.sh` | a lock during a hold cancels it with nothing pasted; after a lock that swallowed the release and a wake, the next hold works; without a microphone two holds say so and record nothing |
| Meeting | `scripts/test-meeting.sh`: the test build started with `open`, a player speaking a sentence; then `Murmeli meeting-microphone` on the real microphone (#262, D-133) | the meeting's process tap records the player's sound (muted) and the words come out transcribed; only silence fails naming the permission. The microphone, recorded with echo cancellation as a meeting does, gives sound after the conversion to mono, not only silence (the room is enough; it needs the terminal's microphone access) |
| Update | `scripts/test-update.sh`: "Murmeli Update Test" 0.0.1 and 0.0.2, a key made for the run, a feed on 127.0.0.1 | a feed signed with another key is refused and nothing downloaded; with the run's key 0.0.2 installs through Sparkle's window, relaunches by itself and its signature checks out |

Every end-to-end check works on throwaway settings and fails when the owner's settings, history, dictionary or
model files change. Each refuses to start while the installed Murmeli runs, and `check.sh --stage release` refuses
before its quick stage (#258); a Murmeli started during a check is named in its "owner's data" failure.

### What stays for a person

| What | Why no check covers it |
|---|---|
| A real voice into the microphone | the checks play macOS voices into the app in place of the microphone; the real microphone is only checked for sound (#262), not for a voice, so a meeting's "Me" with a real voice is tried by hand |
| Unplugging or switching a microphone | the no-microphone check gives the app an empty device list; real hardware coming and going is not driven |
| A real screen lock, sleep and wake | the checks post the notifications inside the test build only; unlocking needs the person at the Mac |
| An external display | the checks run on the Mac's own screen |
| iCloud Drive across two Macs | the dictionary folder check uses a local folder |
| The real model download from Hugging Face | the checks download from a local mirror only |
| The real GitHub feed and a notarized download | `make-release.sh` notarizes and checks the disk image with Gatekeeper; installing it by hand is "What to try" |
| Real apps like Mail, Messages, Notes and Slack | they use the person's accounts (#84); stand-in windows with a plain and a web field take their place |
| A real browser's page and address bar | the stand-in browser is a WebKit view; real browsers were probed by hand (D-40) |
| The setup assistant on a real first launch | it shows once per Mac and asks macOS for the real permissions; test sessions never show it, the UI checks draw it with permissions simulated. Try it on a Mac or user account that never ran Murmeli, and allow both permissions from System Settings to see the window come back |
| "Download…" for missing languages, and translating with a real microphone | "Download…" shows a system confirmation; the release check translates a spoken clip, not a voice. Try both by hand on macOS 26 or later |
| Reading aloud with sound, the ⌘C fallback and password fields | the release check reads silently in a native text field; an app without Accessibility text (Electron) and a password field are covered by unit tests of what is read and refused. Try them by hand |
| Translation on macOS 14 and 15 | the Mac runs macOS 27; the note "needs macOS 26" is checked only through the weak link |
| Settings sync through iCloud Drive between two real Macs (#121) | the UI checks run two Murmelis in one process on one local folder; iCloud's own timing and its placeholders for files not downloaded yet are tried by hand |
| Dragging the window by its header and full screen (#214) | the UI checks only see which part would move the window; drag the main window by an empty part of a page's header, double-click there, and open it in full screen |
| The real Dock icon and ⌘Tab (#149) | the UI checks switch with a stand-in that only records, so they never take the keyboard; open and close the main window and Settings in the test build and watch the Dock and ⌘Tab |
| Finder's Transcribe with Murmeli, Open With and a drop on the menu bar icon (#117) | macOS offers them only for the installed app it has registered; try them by hand in the test build |
| A 60-minute file and a dictation while it runs (#117) | the check uses two minutes in short pieces; one hour takes minutes of the model |
| Typing in the note editor (#147) | the checks set the editor's text, not keys; ⌘S, copy, paste and undo come from the menus (#149) |
| How the sounds sound (#150) | the unit tests measure length, loudness and pitch, not taste; listen with `Murmeli sounds <folder>` or in the test build |
| The real speaker model (#112, D-83) | it downloads 35 MB and runs only by hand: `Murmeli meeting-speakers <file>` on a meeting from `scripts/meeting-test/` prints the turns and the time |
| A real call (#112) | the checks use stand-in sources and one muted player by its process ID; an app chosen by name with its helper processes, a device at another sample rate, headphones connected mid-call, the echo of the others from the Mac's speakers, a browser call, a call app and the permission prompt are tried by hand in the test build |
| VoiceOver speaking | the UI checks read what the views mark, not what VoiceOver says |
| Tab, Space and the arrows on buttons, switches and segments (#213) | Tab reaches them only with "Keyboard navigation" on in System Settings (the UI checks try it on a Mac that has it on) |
| The meeting reminder offered for a call taking the keys while its Record menu is open (#249) | the unseen stage never takes the keyboard from the app in use (D-98): the checks read that the panel would take them |
| How windows and the pill look | `Murmeli render-previews` renders them; a person looks at them |

## Why it is set up this way

- Release builds are the only ones with `SUPublicEDKey`, so a build from source never checks for
  updates. The daily check is on by default (`SUEnableAutomaticChecks`, D-39) and can be turned off in
  Settings → About; a choice made earlier in Sparkle's question or that checkbox stays.
- `SUVerifyUpdateBeforeExtraction` and `SURequireSignedFeed` make Sparkle check the signature of the
  update and of the appcast, so a compromised download location cannot offer a different app.
- The cask sets `auto_updates true`, because Sparkle updates the app in place; `brew upgrade` only
  touches it with `--greedy`.
- The app and the disk image are both notarized and stapled, so the first launch works offline too.
