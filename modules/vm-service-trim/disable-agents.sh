# Disables every per-user service ("gui" lines) in the saved lists for one user. Takes effect at that user's next login.
# The LaunchAgent runs this at each login, without root. install.sh also runs it for users who are logged in.
# Usage: zsh disable-agents.sh [uid]
uid=${1:-$UID}
(( uid >= 500 )) || exit 0   # macOS has its own accounts for services
lists=("${0:A:h}"/*.txt(N))
(( $#lists )) || exit 0

already=$(launchctl print-disabled "user/$uid")
failed=0
for label in $(awk '$1 == "gui" { print $2 }' $lists | sort -u); do
  [[ $already == *"\"$label\" => disabled"* ]] && continue
  launchctl disable "user/$uid/$label" || failed=1
done
exit $failed
