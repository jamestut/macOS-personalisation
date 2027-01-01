# Disables the services listed on standard input, one "<system|gui> <label>" per line. Runs as root.
# "system" services (LaunchDaemons) are disabled once for the whole Mac. "gui" services (LaunchAgents) are disabled per user, so a login agent does that for accounts that are not logged in now.
# Usage: zsh install.sh <name of the list>
set -eu
folder="/Library/Application Support/macOS-personalisation/vm-service-trim"
agent=local.vm-service-trim.plist

install -d -o root -g wheel -m 755 "${folder:h}" "$folder"
install -o root -g wheel -m 644 disable-agents.sh "$folder/disable-agents.sh"
cat > "$folder/$1.txt"
chmod 644 "$folder/$1.txt"
install -o root -g wheel -m 644 "$agent" "/Library/LaunchAgents/$agent"

awk '$1 == "system" { print $2 }' "$folder/$1.txt" | while read -r label; do
  launchctl disable "system/$label"
done
for uid in $(ps -axo uid= | sort -un); do
  (( uid >= 500 )) || continue
  zsh -f "$folder/disable-agents.sh" "$uid" || print "Some services could not be disabled now for user ${uid}. This is tried again at their next login."
done
print "Restart the Mac to stop these services."
