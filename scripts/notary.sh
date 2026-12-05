# Sourced by make-release.sh, after NOTARY_PROFILE is set (#62).
#
# NOTARY_KEYCHAIN (optional, an absolute path): a keychain file made for the notarization profile, so it
# does not depend on the keychain notarytool picks by itself (docs/releasing.md). When set, every
# notarytool call gets `--keychain <file>` next to the profile.
#
# notary_args: the arguments that say where the credentials are. Use them in every notarytool call.
# check_notary_credentials: stops the script, saying why, when notarytool cannot use the profile. It tells
# apart a profile that is not there, a password Apple rejects, a locked keychain and anything else, which a
# bare "history" check cannot (D-33). notarytool's output is never printed in full: its first non-empty line,
# with anything that looks like an email address hidden.
notary_args=(--keychain-profile "$NOTARY_PROFILE")
if [ -n "${NOTARY_KEYCHAIN-}" ]; then
  notary_args+=(--keychain "$NOTARY_KEYCHAIN")
fi

check_notary_credentials() {
  local out first
  if [ -n "${NOTARY_KEYCHAIN-}" ]; then
    case "$NOTARY_KEYCHAIN" in
      /*) ;;
      *) echo "NOTARY_KEYCHAIN must be an absolute path, not $NOTARY_KEYCHAIN (docs/releasing.md)." >&2; return 1 ;;
    esac
    if [ ! -f "$NOTARY_KEYCHAIN" ]; then
      echo "NOTARY_KEYCHAIN $NOTARY_KEYCHAIN does not exist (docs/releasing.md)." >&2
      return 1
    fi
  fi
  if out="$(xcrun notarytool history "${notary_args[@]}" 2>&1)"; then
    return 0
  fi
  case "$out" in
    *"No Keychain password item found"*)
      echo "The notarization profile $NOTARY_PROFILE was not found. Store it with" >&2
      echo "  xcrun notarytool store-credentials $NOTARY_PROFILE${NOTARY_KEYCHAIN:+ --keychain \"$NOTARY_KEYCHAIN\"} --apple-id <apple-account> --team-id <team-id>" >&2
      echo "(docs/releasing.md)." >&2 ;;
    *"HTTP status code: 401"* | *"Invalid credentials"*)
      echo "Apple rejected the app-specific password of $NOTARY_PROFILE, so it was revoked or is wrong." >&2
      echo "Create a new app-specific password and store the profile again (docs/releasing.md)." >&2 ;;
    *"is locked"*)
      if [ -n "${NOTARY_KEYCHAIN-}" ]; then
        echo "The keychain $NOTARY_KEYCHAIN is locked. Unlock it, then run this again:" >&2
        echo "  security unlock-keychain \"$NOTARY_KEYCHAIN\"" >&2
      else
        echo "The keychain that holds $NOTARY_PROFILE is locked. Log in to the Mac again or unlock it, then run this again." >&2
      fi ;;
    *)
      first="$(printf '%s\n' "$out" | sed -n '/[^[:space:]]/{p;q;}' | sed -E 's/[^[:space:]]+@[^[:space:]]+/<redacted>/g')" || first="(no output)"
      echo "notarytool could not check the credentials of $NOTARY_PROFILE: $first" >&2 ;;
  esac
  return 1
}
