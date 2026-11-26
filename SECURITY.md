# Security

Please report vulnerabilities privately through GitHub's private vulnerability reporting:
open the repository's **Security** tab and choose **Report a vulnerability**.
Do not open a public issue for security problems.

## What Murmeli does with your data

- Audio is recorded only while a dictation runs, kept in memory, and transcribed on your Mac.
  It is never written to disk or sent anywhere.
- The only network requests download the speech models from Hugging Face on first use.
- Transcripts are pasted through the clipboard. Murmeli marks its clipboard entry as transient
  (so clipboard managers that honour the convention skip it) and restores your previous
  clipboard afterwards.
- The dictionary is a plain text file in `~/Library/Application Support/Murmeli/`.
