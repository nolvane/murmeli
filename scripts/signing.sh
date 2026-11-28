# Sourced by build-app.sh and make-release.sh.
#
# resolve_identity <query>: finds the first valid codesigning identity in the keychain whose SHA-1 hash
# is the query, or whose name contains it, and sets identity_hash and identity_name. Sign with the hash:
# codesign does not find an identity by a name with letters outside ASCII, such as an umlaut.
resolve_identity() {
  local match
  match="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "\(.*\)"$/\1 \2/p' \
    | awk -v query="$1" '$1 == toupper(query) || index(substr($0, 42), query) > 0 { print; exit }')" || true
  if [ -z "$match" ]; then
    echo "No valid codesigning identity matching \"$1\" in the keychain." >&2
    return 1
  fi
  identity_hash="${match%% *}"
  identity_name="${match#* }"
}
