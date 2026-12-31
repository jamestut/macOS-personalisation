#!/bin/zsh
set -eu

# Configure appearance and accessibility preferences: solid black wallpaper,
# disabled screen saver idle timeout, Reduce Transparency, and Reduce Motion.
# Also disable idle display/system sleep and the screen lock.
#
# Requirements:
# - An administrator account: `sudo` and `sysadminctl` each prompt for the
#   password.
# - Run as the logged-in user (not `root`) inside an active graphical session
#   where `com.apple.wallpaper.agent` is loaded in the user's `gui` launchd
#   domain.
# - The wallpaper format was observed on macOS 26. Log out and back in after
#   running for all settings to take effect.
#
# Effects:
# - Replaces
#   `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist` with
#   a solid black `com.apple.wallpaper.choice.color` entry for
#   `AllSpacesAndDisplays` and `SystemDefault`, clearing per-space and
#   per-display overrides as well as any linked screen saver choice.
# - Sets `com.apple.screensaver` `idleTime` to `0` (`-currentHost`), and sets
#   `reduceTransparency` and `reduceMotion` to `true` in
#   `com.apple.universalaccess`.
# - Sets `pmset` `displaysleep` and `sleep` to `0` for all power sources, and
#   turns off the password requirement after screen saver or display sleep.
#
# Caveats:
# - An unattended Mac stays unlocked.
# - The wallpaper store (`Index.plist`) and its embedded binary plist payloads
#   use an undocumented internal macOS format observed on macOS 26. Apple does
#   not guarantee this format or schema, and it may behave differently or stop
#   working across macOS updates or builds.

check_requirements() {
    if [[ $(id -u) -eq 0 ]]; then
        print -u2 "Run this script as the logged-in user, not root."
        exit 1
    fi
}

cleanup_wallpaper() {
    if [[ -n "$wallpaper_stopped_pid" ]]; then
        kill -CONT "$wallpaper_stopped_pid" 2>/dev/null || true
    fi
    if [[ -n "$wallpaper_temp_index" ]]; then
        rm -f "$wallpaper_temp_index"
    fi
}

write_black_wallpaper_store() {
    local output="$1" key now choice encoded_options
    now=$(date -u '+%Y-%m-%dT%H:%M:%SZ') || return
    # These binary plists encode the recorded black system color and empty
    # options.
    choice='YnBsaXN0MDDSAQICA1R0eXBlW3N5c3RlbUNvbG9y0QQFVWJsYWNr0AgNEh4hJwAAAAAAAAEBAAAAAAAAAAYAAAAAAAAAAAAAAAAAAAAo'
    encoded_options='YnBsaXN0MDDRAQJWdmFsdWVz0AgLEgAAAAAAAAEBAAAAAAAAAAMAAAAAAAAAAAAAAAAAAAAT'

    cat > "$output" <<EOF || return
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
EOF
    for key in AllSpacesAndDisplays SystemDefault; do
        cat >> "$output" <<EOF || return
    <key>$key</key>
    <dict>
        <key>Type</key><string>linked</string>
        <key>Linked</key>
        <dict>
            <key>LastSet</key><date>$now</date>
            <key>LastUse</key><date>$now</date>
            <key>Content</key>
            <dict>
                <key>Choices</key><array><dict>
                    <key>Provider</key><string>com.apple.wallpaper.choice.color</string>
                    <key>Files</key><array/>
                    <key>Configuration</key><data>$choice</data>
                </dict></array>
                <key>Shuffle</key><string>\$null</string>
                <key>EncodedOptionValues</key><data>$encoded_options</data>
            </dict>
        </dict>
    </dict>
EOF
    done
    cat >> "$output" <<'EOF' || return
    <key>Spaces</key><dict/>
    <key>Displays</key><dict/>
</dict>
</plist>
EOF
    plutil -lint "$output" >/dev/null || return
    plutil -convert binary1 "$output"
}

set_black_wallpaper() {
    local service="gui/$(id -u)/com.apple.wallpaper.agent"
    local service_info store index pid
    # A function-local EXIT trap runs when this function exits or fails.
    trap cleanup_wallpaper EXIT
    if ! service_info=$(launchctl print "$service"); then
        print -u2 "WallpaperAgent is unavailable. Run this script in a logged-in graphical session."
        exit 1
    fi

    store="$HOME/Library/Application Support/com.apple.wallpaper/Store"
    index="$store/Index.plist"
    mkdir -p "$store"
    wallpaper_temp_index=$(mktemp "$store/.Index.plist.XXXXXXXX")
    write_black_wallpaper_store "$wallpaper_temp_index" || return

    # Stop the agent before replacing its store so it cannot save stale state.
    # On failure, the EXIT trap resumes it and removes the temporary file.
    pid=$(print -r -- "$service_info" | awk '/^[[:space:]]*pid = [0-9]+$/ { print $3; exit }')
    if [[ -n "$pid" ]]; then
        kill -STOP "$pid"
        wallpaper_stopped_pid="$pid"
    fi

    mv -f "$wallpaper_temp_index" "$index"

    if [[ -n "$wallpaper_stopped_pid" ]]; then
        kill -KILL "$wallpaper_stopped_pid"
        wallpaper_stopped_pid=""
    fi
    launchctl kickstart "$service"
}

disable_screen_saver() {
    defaults -currentHost write com.apple.screensaver idleTime -int 0
}

disable_idle_sleep() {
    sudo pmset -a displaysleep 0 sleep 0
}

disable_screen_lock() {
    sysadminctl -screenLock off -password -
}

enable_reduced_transparency() {
    defaults write com.apple.universalaccess reduceTransparency -bool true
}

enable_reduced_motion() {
    defaults write com.apple.universalaccess reduceMotion -bool true
}

main() {
    check_requirements
    set_black_wallpaper
    disable_screen_saver
    disable_idle_sleep
    disable_screen_lock
    enable_reduced_transparency
    enable_reduced_motion
    print "Done. Log out and back in for all settings to take effect."
}

# Shared with the wallpaper function's exit trap.
wallpaper_temp_index=""
wallpaper_stopped_pid=""
main "$@"
