# Definition files

The menu comes from `settings.toml` and the modules it lists. All of them are [TOML](https://toml.io) files that you can edit. The program checks them before it asks anything, and reports unknown keys as errors.

> Modules can contain commands that run as root. Only use ones you trust.

## `settings.toml`

```toml
format = 2
include = [
  "modules/preferences/module.toml",
  "modules/system/module.toml",
]
```

| Key | Meaning |
| --- | --- |
| `format` | The version of the file format. Leave it at `2`. |
| `include` | The module files to load, in menu order. Paths are relative to `settings.toml`. |

A module that is not listed is not loaded. To turn one off, remove its line or put `#` in front of it.

## Modules

A module is a folder with a `module.toml` and any files it needs. It contains one or more items:

```toml
[[item]]
title = "Finder"
default = true
[[item.apply]]
[item.apply.profile."com.apple.finder"]
FXPreferredViewStyle = "Nlsv"

[[item]]
title = "zsh as root's shell"
[[item.apply]]
run_as_root = "chsh -s /bin/zsh root"
```

| Key | Meaning |
| --- | --- |
| `title` | The name in the menu. Each title can be used only once. |
| `default` | `true` to tick the item from the start |
| `set_once_gap` | `true` to show the `*` mark, for items that a "Set once" profile does not fully apply to accounts created later |
| `requires_sip_disabled` | `true` if the item only works while System Integrity Protection (SIP) is off. It is unavailable otherwise. |
| `requires` | Titles of other items that this one needs, such as `["Finder"]`. They are ticked with it and cannot be unticked while it is. |
| `apply` | One or more blocks that say how to apply the item |

## `apply` blocks

Each block uses one method: profile settings, `run` or `run_as_root`.

| Key | Meaning |
| --- | --- |
| `profile` | Profile settings, by preference domain |
| `import` | Profile settings read from a plist file, by preference domain. Can be combined with `profile`. |
| `run` | A zsh script that runs as you |
| `run_as_root` | A zsh script that runs as root. Only available for "All users". |

These keys are optional:

| Key | Meaning |
| --- | --- |
| `scope` | Use the block only for `"user"` (this user only) or `"all"` (all users) |
| `mode` | Use the block only for `"once"` or `"locked"` |
| `always_locked` | `true` if a "Set once" profile cannot set this. The item is then locked and gets the `!` mark. |
| `prompts` | A note in the menu about what a command asks for, such as `"your password"` |

### Profile settings

Write whole numbers as `3` and decimals as `3.0`, because macOS treats them as different types. Put quotes around names that contain dots or spaces:

```toml
[item.apply.profile.".GlobalPreferences"]
KeyRepeat = 2
"com.apple.mouse.scaling" = 3.0
```

To use a plist file from the module's folder:

```toml
[[item.apply]]
import."com.apple.Terminal" = "com.apple.Terminal.plist"
```

Two selected items cannot set the same key to different values.

### Which block is used

The program uses the first block that fits the user's choices. If none fits, the item is unavailable. Put specific blocks first:

```toml
[[item]]
title = "Empty the Dock"
[[item.apply]]   # this user only, set once
scope = "user"
mode = "once"
run = '''
defaults write com.apple.dock persistent-apps -array
killall Dock || true
'''
[[item.apply]]   # every other choice
profile."com.apple.dock".persistent-apps = []
```

### Scripts

- Scripts run in the module's folder, so they can use its files by name.
- A script stops at its first failing command. Add `|| true` to a command that is allowed to fail.
- Using a variable that is not set is an error.
- If a script fails, the other items are still applied.
- Use `'''` for scripts with more than one line. The text between them is used exactly as written.
