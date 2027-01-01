# macOS Personalisation

Sets up a Mac the way you like it. It asks what to apply, puts everything it can in a configuration profile, and runs commands for the rest.

Requires macOS 26 or later.

## Quick start

1. Download this repo with **Code > Download ZIP** and unpack it. A fresh Mac has no `git`.
2. Download `personalise` binary from [Releases](https://github.com/jamestut/macOS-personalisation/releases) and put it in the unpacked folder, next to `setup.sh`.
3. In Terminal, type `zsh`, drag `setup.sh` into the window, and press Enter.
4. Answer the questions. Before confirming, enter `v` to see the whole profile and every command.
5. If macOS asks whether Terminal may administer your computer, click **Allow**.
6. If you chose any profile settings, install the profile when System Settings opens, under **General > Device Management**.
7. Log out and back in.

`setup.sh` removes the quarantine mark that browsers put on downloads, for everything in this folder, and then starts `personalise`.

## How settings are applied

The program uses two methods. The menu groups items by method, and each item uses only one at a time.

- **Configuration profile:** used for everything a profile can do. The program creates one profile with all the settings you choose, and you install it in System Settings.
- **Direct commands:** used for the rest, such as turning off Spotlight indexing. They run as soon as you confirm, either as you or as root.

## Choices

**Who it applies to**

- **This user only:** items that need an administrator or affect the whole Mac are unavailable.
- **All users:** includes accounts created later. Needs an administrator account.

**How the profile behaves**

This choice does not affect direct commands. They make their change once and never lock it.

- **Set once:** users can change the settings afterwards.
- **Locked:** the settings are enforced while the profile is installed.

Two marks in the menu show the limits of "Set once" profiles:

- `!` The item cannot be set by a "Set once" profile, so it is locked instead.
- `*` Accounts created later may miss some or all of the item. Choose "Locked" to cover them.

## Running it again

- The new profile replaces the old one. Anything you leave unticked is no longer locked.
- With Set once, installing the new profile resets the selected settings for everyone it applies to, including changes made since.
- If you switch between "This user only" and "All users", first remove the old profile.

## Undoing it

Remove the profile in **System Settings > General > Device Management**. Locked settings return to each user's own values, except "Never sleep", which stays. Set once values also stay.

Commands are not undone. To remove what they installed:

| Item | Remove |
| --- | --- |
| Remap Spotlight/Dictation keys | `/Library/LaunchDaemons/com.local.KeyRemapping.plist`, then restart |
| Touch ID for sudo | The `pam_tid.so` line in `/etc/pam.d/sudo_local` |
| Passwordless sudo | `/etc/sudoers.d/passwordless-admin` |
| Skip Setup Assistant for new accounts | `/Library/User Template/Non_localized/.skipbuddy` (only affects accounts created afterwards) |
| Fix audiomxd high CPU use | `/Library/LaunchAgents/local.audiomxd-btstub.plist`, then restart |
| Disable services | See [Disable services](#disable-services) |

## Item-specific notes

### Fix audiomxd high CPU use

This item is for Macs where `audiomxd` keeps using a lot of CPU. It replaces a macOS Bluetooth service for every user, so some Bluetooth features may stop working. macOS may also notify you that "sleep" can run in the background.

### Disable services

These items turn off macOS services that a virtual or headless Mac rarely needs, to save memory and CPU. The features in each item's name stop working for every user, including accounts created later. To see the exact services, tick an item and enter `v` before confirming.

- They need System Integrity Protection (SIP) to be off. The program does not turn it off for you. Run `csrutil disable` in Terminal in macOS Recovery. This makes the Mac less secure.
- Restart afterwards. For other accounts, including new ones, log in to them once and then restart again.
- macOS may notify you that "zsh" or "sleep" can run in the background.
- "Bluetooth and misc multimedia" also turns off `audiomxd`, which uses a lot of CPU after a restart until someone logs in to the desktop. Normal sound playback and recording still work. AirPlay and Bluetooth audio may not. You do not need "Fix audiomxd high CPU use" with it.
- "Apple asset downloads" also affects downloads that you start yourself. Software Update and adding voices, dictation languages or fonts may not work until you undo it, and some background security updates may stop. You can still update with a full macOS installer. Content that is already on the Mac stays.
- With "Photos and media analysis" off, Voice Memos does not open.
- With "Spotlight" off, parts of the Spotlight pane in System Settings keep loading.

To undo an item, move its list away so that it is no longer applied at login. This example is for `bluetooth`. The other names are the `.txt` files in the same folder.

```sh
sudo mv "/Library/Application Support/macOS-personalisation/vm-service-trim/bluetooth.txt" /Users/Shared/
```

Then turn the services on again and restart. Each user has to run this in zsh, because part of the setting is per user. The `system` lines need an administrator, and only have to be done once.

```sh
while read -r domain label; do
  if [[ $domain == system ]]; then sudo launchctl enable "system/$label"; else launchctl enable "user/$UID/$label"; fi
done < /Users/Shared/bluetooth.txt
```

For `bluetooth`, also delete `/Library/LaunchAgents/local.accessibility-pane-stub.plist`. For `siri`, delete `local.siri-pane-stub.plist` in the same folder. Otherwise it keeps taking the place of a macOS service.

If you undo all of them, you can also delete `/Library/LaunchAgents/local.vm-service-trim.plist`.

## Changing what it does

`settings.toml` lists the modules that make up the menu. Each module is a folder in `modules/`. You can remove a module from the list, edit one, or add your own. See [Definition files](docs/definition-files.md) for the format.

> Modules can contain commands that run as root. Only use ones you trust.

## Options

| Option | Effect |
| --- | --- |
| `--settings <file>` | Use another file instead of `settings.toml` next to the program |
| `--allow-root` | Allow running as root. "This user only" then means root. |
| `--version` | Show the version |
| `--help` | Show the options |

## Recommended app

The keyboard shortcuts turn off some macOS shortcuts in favour of [InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher), which switches Spaces without animations. Install it, or untick "Keyboard shortcuts" and "InstantSpaceSwitcher".
