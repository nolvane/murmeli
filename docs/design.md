# Murmeli design

How Murmeli looks and reads. Murmeli follows Apple's Human Interface Guidelines (HIG,
https://developer.apple.com/design/human-interface-guidelines/): it is built from standard macOS controls, and this
page only records what is Murmeli's own and where it departs from the guidelines on purpose. A change to the look
checks this page and the HIG pages it links, and updates this page in the same pull request.

Contents
1. [Principles](#1-principles)
2. [Menu bar icon](#2-menu-bar-icon)
3. [Dictation pill](#3-dictation-pill)
4. [Windows and controls](#4-windows-and-controls)
5. [Text](#5-text)
6. [Accessibility](#6-accessibility)
7. [Known departures and open points](#7-known-departures-and-open-points)

## 1. Principles
1.1. Standard first: settings, menus, alerts, lists and pickers are the system's own controls with their default
look, so they follow light and dark mode, the accent color and accessibility settings without extra code.
1.2. Murmeli stays out of the way: the pill never takes focus (`.nonactivatingPanel`, `ignoresMouseEvents`), the
menu bar icon changes as little as possible, and nothing animates without a reason.
1.3. One look per state: every state of the pill and the icon has one look, defined once in code
(`OverlayPalette`, `StatusIcon`), never repeated as a literal elsewhere.

## 2. Menu bar icon
HIG: [The menu bar, menu bar extras](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
read on 2026-12-09.
2.1. An SF Symbol (`waveform`) at 13 pt in a canvas no taller than 16 pt; the menu bar is 24 pt high (D-22, #15).
2.2. A template image (black and clear), so the system tints it for light and dark menu bars and when it is
selected. The one exception is recording, see 2.4 and 7.1.
2.3. A click opens a menu, not a popover, as the HIG asks.
2.4. States show as a 9 pt badge in the bottom trailing corner with a clear gap around it, and the waveform itself
stays (D-22): a download arrow while the model downloads, three dots while it is prepared, a red dot while you
dictate (owner's decision, 2026-12-09). While transcribing the icon is `waveform.circle`; a failed model shows a
warning triangle.

## 3. Dictation pill
3.1. Liquid Glass on macOS 26 and later (`glassEffect`), a regular material with a thin border and a soft shadow
before. Both follow Reduce Transparency through the system.
3.2. Colors (`OverlayPalette` in `Sources/Murmeli/UI/OverlayView.swift`): the waveform runs from pink through indigo
to cyan; red marks recording, green marks done. Pink also sweeps over the text while rewriting. These are the
only accent colors; the text itself is `.primary`.
3.3. Text: 14 pt medium for the live text, at most two lines, cut at the start so the newest words show; 13 pt
for labels.
3.4. Motion: springs for changes of state; with Reduce Motion a fade of 0.2 s instead, and no shimmer or moving
waveform (`model.reduceMotion`).

## 4. Windows and controls
HIG: [Settings](https://developer.apple.com/design/human-interface-guidelines/settings).
4.1. Settings is a standard macOS settings window: panes switched from the toolbar, the window sized to each pane
and titled after it, grouped forms (`Form` with sections), a
footnote under a section for explanations, and the system's buttons, toggles and pickers.
4.2. The setup assistant and the main window use the same controls. The setup assistant's background gradient
is its only decoration. The main window (#118) is a standard split view: a sidebar of History, Notes and Statistics
with SF Symbols, "Settings…" as a borderless button at the sidebar's bottom, the content reaching under a unified
toolbar that stays in every section, and `ContentUnavailableView` for empty states. The History section's toolbar has
"Export history…" (`square.and.arrow.up`) next to "Clear history…" (#113), both off while the history is empty.
Departure (#135, D-67): the history and the notes list are not SwiftUI `List`s, which warn from about 400 rows. The
notes are an AppKit table in the inset style; the history is a lazy stack drawn like the inset list, its day headers
pinned on the list's background.
4.3. Lists with more than one value per row are standard tables (`Table`, bordered, alternating rows): the
dictionary's words and replacements with how often and when last they were used (#109), sorted by a click on a column
title, numbers right-aligned, "Never" in secondary text. The snippets (#108) are a table of the phrase and the text's
first line, all three lists 96 pt high (the column titles and three rows) so the pane still fits the screen in every language, their explanation behind the section's
info button; the dictionary file's buttons share one row where they fit (`ViewThatFits`), else two. Import and
export (#110) are one icon pull-down button at the right of the section's header, so they need no row.
The vocabulary packs (#110, D-68) are an icon pull-down button (`shippingbox`) after the count in the "Words and
names" header, so they need no row: each pack with its word count, checked when on. Turning one on opens a sheet
with every word of the pack, Cancel (Escape) and Add (Return); turning it off removes it.
4.4. Symbols are SF Symbols at the weight of the text next to them
([SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols)).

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
6.1. Text sizes: macOS's default is 13 pt and its minimum 10 pt; Murmeli uses 12 to 14 pt, and 30 pt for the setup
assistant's title.
6.2. Contrast at least 4.5:1 for text up to 17 pt and 3:1 from 18 pt or bold, in light and dark mode; system colors
are preferred, since they adapt to Increase Contrast.
6.3. Never color alone: every state of the pill also has a symbol or words (a microphone, a checkmark, a message).
6.4. Reduce Motion is followed in the pill (3.4). The UI checks (`Murmeli demo check`) read every pane's controls
and labels in five languages.

## 7. Known departures and open points
7.1. The recording dot in the menu bar is red, so that icon is not a template image while you dictate; its waveform
is drawn in the menu bar's text color instead (D-22). A deliberate departure from 2.2, chosen by the owner.
7.2. `OverlayPalette` uses fixed colors, not system colors, so they don't adapt to Increase Contrast. Kept on
purpose (owner's decision, 2026-12-09): the pill is Murmeli's own look and gives the app its character. A change to
these colors keeps text contrast at the levels of 6.2, since the text itself stays `.primary`.
7.3. On a second display the system draws a copy of the menu bar icon; while recording, the waveform there may keep
the main display's text color when the two menu bars differ (light and dark). Not tested.
