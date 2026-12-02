# Security

Please report vulnerabilities privately through GitHub's private vulnerability reporting:
open the repository's **Security** tab and choose **Report a vulnerability**.
Do not open a public issue for security problems.

## What Murmeli does with your data

- Audio is recorded only while a dictation runs, kept in memory, and transcribed on your Mac.
  It is never written to disk or sent anywhere. Locking the screen or switching to another user
  cancels a dictation.
- The only network requests download the speech models from Hugging Face on first use and, in
  releases, check GitHub for updates: once a day if you allow it, or when you choose Check for
  updates…. GitHub sees your IP address and the version you use. Updates are installed only when
  their signature checks out. A build from source never checks.
- Transcripts are pasted through the clipboard. Murmeli marks its clipboard entry as transient
  (so clipboard managers that honour the convention skip it) and restores your previous
  clipboard afterwards, except a password copied from a password manager: that one is not put
  back, so the password manager's own clearing still works. If no text field has the focus, the
  dictation stays on the clipboard instead.
- The dictionary is a plain text file in `~/Library/Application Support/Murmeli/`, or in a folder you
  choose in Settings, for example in iCloud Drive; Murmeli itself never sends it anywhere.
