# Contributing

## Layout

- `program/`: the Swift program. `Definition.swift` reads the TOML files, `Menu.swift` is the interface, `Profile.swift` builds the profile, and `Commands.swift` runs scripts.
- `modules/` and `settings.toml`: what the program offers. Changing these needs no new build. See [Definition files](docs/definition-files.md) for the format.
- `setup.sh`: prepares the downloaded program and starts it.

The program must not contain any root commands of its own. They belong in the modules.

## Building

Needs Xcode with Swift 6.2 or later.

```sh
cd program
swift build
```

## Testing

```sh
zsh program/tests/run.sh program/.build/debug/personalise settings.toml
```

These tests cover the menu, the checks on the definition files, and the generated profile. They answer "no" at the end, so they change nothing. Run them as an administrator, because the "All users" choice needs one.

Test the settings themselves in a throwaway virtual machine. Profiles have to be installed by hand in System Settings.

## Releasing

1. Update `version` in `program/Sources/personalise/main.swift`.
2. Run `zsh program/build-release.sh`. It builds a universal binary, strips it and signs it ad hoc.
3. Attach `program/dist/personalise` and `program/THIRD-PARTY-NOTICES` to a GitHub release.

If an older program cannot read the new definition files, increase `format` in `settings.toml` and `supportedFormat` in `Definition.swift` together. The older program then asks the user to download a newer one.
