# Releasing Murmeli

A release is a disk image (`Murmeli-<version>.dmg`) signed with a Developer ID and notarized by Apple,
published as an asset of a GitHub release together with the Sparkle appcast, plus a cask in the
Homebrew tap `nolvane/homebrew-tap`. `scripts/make-release.sh` builds all of it locally and publishes
nothing; publishing is done by hand, as below.

## Once per Mac

1. **Developer ID certificate.** In Xcode: Settings → Accounts → Manage Certificates → + →
   Developer ID Application. `security find-identity -v -p codesigning` then lists it.
2. **Notarization credentials.** Create an app-specific password for your Apple Account
   (account.apple.com → Sign-In and Security → App-Specific Passwords), then save it in the keychain:

   ```bash
   xcrun notarytool store-credentials murmeli-notary --apple-id <apple-account> --team-id <team-id>
   ```

   The script uses the profile `murmeli-notary` (set `NOTARY_PROFILE` for another name).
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
   (`build/test/Murmeli.app`, add it with +) and the app that runs the checks, which sends the test's
   keystrokes (Terminal; when an agent runs them, Claude Code's own `claude.app` under
   `~/Library/Application Support/Claude/claude-code/<version>/`, which the test names when it is missing).
   The test build's grant stays across rebuilds as long as the signing identity stays; Terminal's stays too,
   while Claude Code's has to be given again after each of its updates. The test uses right Control and Control-Option-Shift-F19, so your
   installed Murmeli must not use those; it takes the keyboard for about a minute.

## Each release

1. Set the version in `Resources/Info.plist` (`CFBundleShortVersionString`), add its section to
   `CHANGELOG.md`, write the release notes to `packaging/release-notes/<version>.md` (Markdown, shown
   in the update window), commit everything, and run Local CI with the release stage.
2. Build:

   ```bash
   scripts/make-release.sh 1.0.0 packaging/release-notes/1.0.0.md
   ```

   It builds and signs the app, has Apple notarize it, puts it in a disk image with a link to
   Applications, signs and notarizes the disk image, checks both with Gatekeeper, writes
   `dist/updates/appcast.xml` (signed, only the newest version) and `dist/murmeli.rb`.
3. Install that disk image and try it. Then tag the commit it was built from and push the tag. Publish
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
notarization, to check the packaging on a Mac without a Developer ID.

## Why it is set up this way

- Release builds are the only ones with `SUPublicEDKey`, so a build from source never checks for
  updates. Sparkle asks for permission on the second launch before it checks by itself.
- `SUVerifyUpdateBeforeExtraction` and `SURequireSignedFeed` make Sparkle check the signature of the
  update and of the appcast, so a compromised download location cannot offer a different app.
- The cask sets `auto_updates true`, because Sparkle updates the app in place; `brew upgrade` only
  touches it with `--greedy`.
- The app and the disk image are both notarized and stapled, so the first launch works offline too.
