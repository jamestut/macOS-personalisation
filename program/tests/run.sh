#!/bin/zsh
# Checks the program's menu, validation and profile without changing any settings.
# Every run answers "no" at the end. Run as an administrator, not as root.
# Usage: zsh run.sh <personalise binary> <settings.toml>
set -u
program="${1:A}"
settings="${2:A}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# check <name> <expected text> <actual text>
check() {
    if [[ "$3" == *"$2"* ]]; then print "ok    $1"; else print "FAIL  $1: expected \"$2\" in:\n$3"; failures=$((failures + 1)); fi
}
refute() {
    if [[ "$3" != *"$2"* ]]; then print "ok    $1"; else print "FAIL  $1: did not expect \"$2\""; failures=$((failures + 1)); fi
}
# answer <lines>: runs the real definition with these answers
answer() { print -r -- "$1" | "$program" --settings "$settings" 2>&1 }
# define <module text>: runs a one-module definition, answering "all users, set once, everything, view, no"
define() {
    print 'format = 1\ninclude = ["m.toml"]' > "$work/settings.toml"
    print -r -- "$1" > "$work/m.toml"
    print '2\n1\na\n\nv\nn' | "$program" --settings "$work/settings.toml" 2>&1
}
# The profile from the output of "view everything"
profile() { print -r -- "$1" | sed -n '/^<?xml/,/^<\/plist>/p' }

out=$(answer $'2\n1\n\nv\nn')
check "defaults are ticked" "[x] Finder *" "$out"
check "optional items are not" "[ ] Touch ID for sudo" "$out"
check "locked-only marker" "Black wallpaper !" "$out"
check "audiomxd fix is not ticked" "[ ] Fix audiomxd high CPU use" "$out"
check "script is shown" "mdutil -a -d" "$out"
check "cancel" "Cancelled. Nothing was changed." "$out"
profile "$out" > "$work/once.plist"
check "set-once profile is valid" "OK" "$(plutil -lint "$work/once.plist")"
check "device scope" "System" "$(plutil -extract PayloadScope raw "$work/once.plist")"
check "one payload for all general settings" "1" "$(grep -c '<key>.GlobalPreferences</key>' "$work/once.plist")"
check "integers stay integers" "<integer>2</integer>" "$(grep -A1 '<key>KeyRepeat</key>' "$work/once.plist")"
check "reals stay reals" "<real>0.0</real>" "$(grep -A1 '<key>autohide-delay</key>' "$work/once.plist")"
check "booleans stay booleans" "<false/>" "$(grep -A1 '<key>mru-spaces</key>' "$work/once.plist")"
profile "$(answer $'2\n1\na\n\nv\nn')" > "$work/mixed.plist"
check "locked-only item is locked with Set once" "<string>com.apple.desktop</string>" "$(<"$work/mixed.plist")"
check "other items are still set once" "Set-Once" "$(<"$work/mixed.plist")"

out=$(answer $'2\n2\na\n\nv\nn')
refute "no set-once marker when locked" "Finder *" "$out"
check "audiomxd fix for all users" "plist=/Library/LaunchAgents/" "$out"
profile "$out" > "$work/locked.plist"
check "locked profile is valid" "OK" "$(plutil -lint "$work/locked.plist")"
refute "locked has no set-once payload" "ManagedClient" "$(<"$work/locked.plist")"

out=$(answer $'1\n1\na\n\nv\nn')
check "admin item unavailable for one user" "[-] Disable Spotlight indexing   (needs \"All users\")" "$out"
refute "admin item not run for one user" "mdutil" "$out"
check "Dock command for one user" "defaults write com.apple.dock persistent-apps -array" "$out"
check "user scope" "<string>User</string>" "$out"

check "toggle ranges" "Nothing is selected" "$(answer $'2\n1\nn\n1-3,5\n1 2,3 5\n')"
check "bad input" "\"99\" is not a number or range" "$(answer $'2\n1\n99\nn\n')"
check "reversed range" "\"3-1\" is not a number or range" "$(answer $'2\n1\n3-1\nn\n')"
# The real items depend on whether SIP is off on this Mac.
out=$(answer $'2\n1\na\n\nv\nn')
if [[ "$(csrutil status)" == "System Integrity Protection status: disabled." ]]; then
    check "service items available with SIP off" "[x] Disable services: Spotlight" "$out"
    check "service list is shown" "gui com.apple.Spotlight" "$out"
else
    check "service items need SIP off" "[-] Disable services: Spotlight   (needs SIP turned off)" "$out"
    refute "services are not disabled with SIP on" "install.sh" "$out"
fi

# requires <input lines>: A requires B, and B requires C. Chooses these for all users, set once.
requires() {
    print 'format = 2\ninclude = ["r.toml"]' > "$work/requires.toml"
    print '[[item]]\ntitle = "A"\nrequires = ["B"]\n[[item.apply]]\nrun = "true"\n[[item]]\ntitle = "B"\nrequires = ["C"]\n[[item.apply]]\nrun = "true"\n[[item]]\ntitle = "C"\n[[item.apply]]\nrun = "true"' > "$work/r.toml"
    print -r -- $'2\n1\n'"$1" | "$program" --settings "$work/requires.toml" 2>&1
}
out=$(requires $'1\n\nn')
check "required item is ticked" "[x] B (this user only)   (needed by \"A\")" "$out"
check "indirectly required item is applied" "- C (this user only)   (needed by \"B\")" "$out"
check "required item cannot be unticked" "\"B\" is needed by \"A\". Untick that first." "$(requires $'1\n2\n\nn')"
check "required item returns to its own state" "Nothing is selected" "$(requires $'1\n1\n\n')"
check "range unticks an item and what it needs" "Nothing is selected" "$(requires $'1-3\n1-3\n\n')"
check "item is unavailable if a required one is" "[-] A   (needs \"B\")" "$(define $'[[item]]\ntitle = "A"\nrequires = ["B"]\n[[item.apply]]\nrun = "true"\n[[item]]\ntitle = "B"\n[[item.apply]]\nscope = "user"\nrun = "true"')"
check "required item must exist" "requires \"B\", which is not in the loaded modules" "$(define $'[[item]]\ntitle = "A"\nrequires = ["B"]\n[[item.apply]]\nrun = "true"')"

check "end of input" "Cancelled. Nothing was changed." "$(answer $'2\n1')"

check "unknown key" "unknown key \"titel\"" "$(define $'[[item]]\ntitle = "A"\ntitel = 1\n[[item.apply]]\nrun = "true"')"
check "two methods in a block" "exactly one of" "$(define $'[[item]]\ntitle = "A"\n[[item.apply]]\nrun = "true"\nrun_as_root = "true"')"
check "bad scope" "\"everyone\" is not a valid \"scope\"" "$(define $'[[item]]\ntitle = "A"\n[[item.apply]]\nscope = "everyone"\nrun = "true"')"
check "missing import" "Cannot read" "$(define $'[[item]]\ntitle = "A"\n[[item.apply]]\nimport."x" = "none.plist"')"
check "syntax error has a line" "Line 2" "$(define $'[[item]]\ntitle = = "A"')"
check "duplicate title" "more than one item" "$(define $'[[item]]\ntitle = "A"\n[[item.apply]]\nrun = "true"\n[[item]]\ntitle = "A"\n[[item.apply]]\nrun = "true"')"
check "conflicting values" "\"A\" and \"B\" set x k to different values" "$(define $'[[item]]\ntitle = "A"\n[[item.apply]]\nprofile.x.k = 1\n[[item]]\ntitle = "B"\n[[item.apply]]\nprofile.x.k = 2')"
print 'format = 3\nnew = 1' > "$work/new.toml"
check "newer format" "Download a newer version" "$("$program" --settings "$work/new.toml" 2>&1)"
check "missing settings" "Cannot read" "$("$program" --settings "$work/none.toml" 2>&1)"

print "$failures failed"
(( failures == 0 ))
