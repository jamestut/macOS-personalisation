#!/bin/zsh
# Prepares the downloaded program and starts it. Options are passed on to it.
# Run as `zsh setup.sh`, which also works while this file is quarantined.

folder="${0:A:h}"
program="$folder/personalise"

if [[ ! -f "$program" ]]; then
    print -u2 "The program is missing. Download \"personalise\" from https://github.com/jamestut/macOS-personalisation/releases and put it in $folder"
    exit 1
fi

# Browsers mark downloads as quarantined and drop the executable permission.
xattr -rd com.apple.quarantine "$folder" 2>/dev/null
if xattr -p com.apple.quarantine "$program" >/dev/null 2>&1; then
    print -u2 "Cannot remove the quarantine mark from $program"
    exit 1
fi
chmod +x "$program" || exit 1

exec "$program" "$@"
