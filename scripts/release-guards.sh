# Two stops of make-release.sh (#288, D-146): never build a version that is already published, never write an update that
# installed copies would refuse. Sourced by make-release.sh, tested by test-release-guards.sh with stand-ins.
# shellcheck shell=bash

# Stops when v<version> is a tag on this Mac or on `origin`. A clone may lack the tags, so `origin` is asked too, and not
# being able to ask is a stop as well: a release needs the network for notarization anyway.
check_version_is_new() {
  local version="$1" tag="v$1" remote status=0
  if git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null; then
    echo "$tag is already tagged on this Mac, so $version is published or about to be." >&2
  else
    remote="$(git ls-remote --tags origin "refs/tags/$tag" 2>&1)" || status=$?
    if [ "$status" != 0 ]; then
      echo "Could not ask origin whether $tag is already published: $remote" >&2
      echo "Check the network and try again." >&2
      return 1
    fi
    if [ -z "$remote" ]; then return 0; fi
    echo "$tag is already tagged on origin, so $version is published." >&2
  fi
  echo "Set the next version in Resources/Info.plist first (docs/releasing.md), or use --test for a build that is not for publishing." >&2
  return 1
}

# Stops when the keychain's update key is missing or isn't the one the built app checks updates against. Compares public
# keys only: `generate_keys -p` never prints the private one.
#   check_update_key <app> <generate_keys>
check_update_key() {
  local app="$1" tool="$2" expected actual
  expected="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$app/Contents/Info.plist" 2> /dev/null)" || expected=""
  if [ -z "$expected" ]; then
    echo "The built app has no SUPublicEDKey, so it could never check an update (docs/releasing.md)." >&2
    return 1
  fi
  if ! actual="$("$tool" -p 2> /dev/null)" || [ -z "$actual" ]; then
    echo "No update signing key in the keychain. Set it up or restore it first (docs/releasing.md, Sparkle signing key)." >&2
    return 1
  fi
  if [ "$actual" != "$expected" ]; then
    echo "The update signing key in the keychain is not the one Murmeli checks updates against: installed copies would refuse" >&2
    echo "this update. Restore the right key first (docs/releasing.md, Sparkle signing key)." >&2
    return 1
  fi
}
