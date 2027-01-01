# HonkPass

HonkPass is a native macOS client for [Vaultwarden](https://github.com/dani-garcia/vaultwarden), written in Swift.
It stores passwords, passkeys and other vault items, with native macOS controls and Liquid Glass surfaces.
The interface supports 35 language variants. It uses your preferred macOS language when available.
You can also choose a language in HonkPass settings and restart the app.

HonkPass is an independent, unofficial client. It is not affiliated with Bitwarden Inc.

## Features

- Vault editing, search and synchronization, with folders, favorites, archive and trash.
- Multiple accounts, organizations and collections.
- Password and username generation, authenticator codes, and SSH keys.
- Quick Access from the menu bar or a keyboard shortcut.
- Login form filling in browsers and Mac applications through Accessibility.
- System AutoFill for passwords, passkeys and authenticator codes.
- Application assignments from installed or running applications, with an assignment choice when filling a login.
- Master password, PIN and Touch ID unlock.
- SSH approval, Send, import and export.
- Signed application updates through Sparkle.

With background mode enabled, closing the main window hides the Dock icon and keeps HonkPass in the menu bar.
Settings → General offers two optional shortcuts when background mode is enabled. Both are off by default.
You can start HonkPass in the menu bar without opening a window or showing a Dock icon.
This works independently of Open at Login. You can also use a left click on the menu bar icon to show
or hide the main window without closing an editor. By default a left click opens the menu.
Right-click and Control-click always open the menu.
Quick Access opens in the center of the screen and closes when it loses focus.

In Settings → Appearance, turn on **New vault layout** to move item types and favorites below search.
The Send section above Tools gives direct access to All, Text, and File.
Open **My folders** to pin folders to the sidebar, or turn on **Show the full folder tree** in Appearance.
Both switches take effect immediately. The original layout is the default.
HonkPass remembers the layout on this Mac and stores folder pins separately for each account and server.

For account pictures, HonkPass sends a SHA-256 hash of the account email address to Gravatar. You can turn off Gravatar in Settings.

## Requirements

HonkPass requires macOS 26.4 or later on Apple Silicon.
It connects to a Vaultwarden server.

For a new login, HonkPass accepts PBKDF2 with 600,000 to 2,000,000 iterations.
For Argon2id, it accepts 2 to 10 iterations, 32 to 1,024 MiB of memory, and 1 to 16 lanes.
Memory in MiB multiplied by the iteration count must reach 192. For example, 64 MiB with three iterations meets this requirement.
If your account uses other values, review its key derivation settings in the Vaultwarden web vault.

To build the application, install these tools:

- Xcode 27 and its command line tools.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), Fish and `jq`.
- Rust through `rustup`.
- Python 3.11 or later for license inventory and source packaging.
- Docker for the local test server.

An Apple Developer team and signing credentials are required for the signed build.

## Build

Run these commands in a Fish terminal from the repository directory.
First, copy the local signing template:

```fish
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

Set `DEVELOPMENT_TEAM` in `Config/Local.xcconfig` to your team identifier.
Your team must own the application identifier.
If needed, set `APP_BUNDLE_ID` to an identifier that your team owns.
Keep this local file out of Git.

Prepare the SDK and build the application:

```fish
make prepare-sdk
make build
make run
```

`make prepare-sdk` downloads the pinned SDK, applies the patch in `support/patches/` and builds the macOS bindings.
Normal builds use the committed interface resources.
Workflow logs are stored under `.build/logs/`.

If you built the SDK with an older patch, move its package and source into a temporary directory.
Then build the SDK with the current patch.

```fish
set sdk_backup (mktemp -d)
mv .local-dependencies/BitwardenSdk .local-dependencies/bitwarden-sdk-source $sdk_backup/
make prepare-sdk
```

## Vault search

The vault and Quick Access accept the same search terms. Combine terms with spaces,
quote a phrase such as `"team portal"`, or exclude matches with `-test`.
Search ignores case and diacritics. The sidebar selection boosts related results.

| Query | Matches |
| --- | --- |
| `type:ssh` | SSH keys. Other types are `login`, `card`, `identity` and `note`. |
| `user:martin url:github.com` | Logins whose username and one saved URL contain the given text |
| `folder:"Work accounts"` | Items in a folder with that full name |
| `has:totp`, `has:passkey`, `has:attachment` | Items with the specified feature |
| `type:login -has:totp` | Logins without an authenticator code |

In the main window, type `type:`, `has:` or `folder:` to see suggestions. Click one
or use Tab to accept the first. Space or Return turns a complete filter into a removable
chip. Clear all removes the filters while keeping the free text. Quick Access keeps the
query as editable text and Return opens the selected result.

## AutoFill and Quick Access

Enable system AutoFill in HonkPass.
Select HonkPass as a provider in macOS System Settings.
Quick Access can search and copy without permission to control other apps. Return opens the selected item.
To fill a field in another app, choose Fill or press Shift-Return in Quick Access.
You can also use the fill shortcut or the AutoFill command in the menu bar.
Only these actions ask macOS for access to the focused field and form.
macOS can show this permission as System & App Protection Override.
System AutoFill works separately.

An unlocked vault uses passkeys after your selection without another prompt when the website does not require identity verification.
Required verification uses Touch ID or the Mac password, unless you unlock the vault within that passkey request.
Selecting a passkey gives consent but does not count as identity verification.

Shortcut filling uses the active application or website to find matching logins.
It fills an authenticator code when the login contains one and the form exposes a clearly identified code field.
If that code field has focus, the shortcut fills only the code.
Ambiguous fields require an explicit field choice in Quick Access.
HonkPass does not submit the form.

A login can include a signed Mac application alongside its website addresses.
Use the application chooser in the login editor, or save the application assignment when you approve filling.
HonkPass identifies an application by its bundle identifier and developer signature.
Browser logins use website addresses instead.

## SSH agent

Open Settings in HonkPass and select SSH. Enable the SSH agent.
For Git signatures, select **Allow once** or **Allow until vault locks**.
HonkPass offers the second choice only when it can identify a local signed app.
The approval covers Git signatures across repositories for that app, its helper programs and the selected key.
It does not cover SSH logins, forwarded requests or other signature types.
Lock the vault to clear the approval. Changing the account, SSH settings or available keys also clears it.

To use it by default, turn on **Use HonkPass as the default SSH agent**.
This sets `SSH_AUTH_SOCK` for new apps in your macOS login session.
Quit and reopen running clients, including Terminal.
An explicit OpenSSH `IdentityAgent` setting or a shell override takes precedence.
When the agent stops, HonkPass restores the previous value unless another app changed it.
If macOS assigns its SSH agent a new launchd address, HonkPass keeps your selection
and restores the new address when it stops.
Enable **Keep HonkPass as the default SSH agent** to reclaim the address even if
another agent takes over. This option is off by default. While the HonkPass socket is
listening, it checks on wake, when HonkPass becomes active and every 30 seconds.
It saves the latest displaced address and restores it on shutdown if HonkPass still owns the setting.
Restart clients that started with the wrong address. This option does not change shell or OpenSSH configuration.
Turn off the default option to keep HonkPass from selecting itself when the agent starts again.

For a persistent OpenSSH rule, select Configure automatically in Settings > SSH.
Review the proposed change to `~/.ssh/config` before you confirm it.
HonkPass appends a marked `Host *` block and leaves earlier host rules in place.
If it detects a default `IdentityAgent`, HonkPass stops the edit. It does not read included files.
The rule still points to the HonkPass socket after the app quits.

Before each change to an existing file, HonkPass saves a copy in `~/.ssh/.honkpass-backups/`.
Select Undo changes to remove the marked block and keep other edits.
If HonkPass created the file and only its block remains, undo removes the file.

To select HonkPass for the current Fish session, set its socket path:

```fish
set -gx SSH_AUTH_SOCK ~/.passvault-ssh-agent.sock
```

With the vault unlocked, list its SSH public keys:

```fish
ssh-add -L
```

HonkPass creates Ed25519 keys by default. A hybrid key combines an ML-DSA-44 signature with an Ed25519 signature.
To create one, select ML-DSA-44 + Ed25519 under Key type. You can also import a hybrid key in OpenSSH format.
Your SSH client and the service must support `ssh-mldsa44-ed25519`. OpenSSH 10.6 and later support this key type.
Your SSH client and server negotiate the key exchange for the connection independently of this choice.
The approval window identifies the requesting application and the requested key.

## Updates

Release builds use Sparkle to find and install signed updates.
In Settings → General, choose Manual, Check and notify, or Download and install.
By default, HonkPass checks daily and notifies you. If you enable automatic installation, Sparkle can install a downloaded update when you quit.
Stable releases are the default. Turn on **Receive beta updates** to also receive beta
builds, then use **Check for Updates** to check immediately. This setting is independent
of the update mode. Turning it off leaves your current build installed until a newer
stable build is available.

Before installation, close editors.
Finish active operations before you continue.
HonkPass locks the vault during the update and retains the stored accounts and preferences.

## Development and tests

Use synthetic data and the local Vaultwarden server for development.
The server runs at `http://localhost:8642` and uses the synthetic accounts in `support/vaultwarden/`.
Debug builds allow HTTP only on localhost, 127.0.0.1 and ::1. Release builds require HTTPS for every
Vaultwarden server. Previously saved HTTP accounts remain available offline. Confirm the HTTPS
address with the server administrator before signing in again. HonkPass never rewrites a saved server URL.
Docker must run before you start the server.

```fish
make server
make test
```

`make test` runs engine tests and adapter tests against the local server.
The development server uses Vaultwarden 1.38.0. The regular seed creates legacy accounts.
To exercise V2, create the synthetic account from `webVaultV2RoundTrip` in the local
web vault with `make server-https`. Use only the test address and test password in
that function. Run the extended suite with the same local server running.

```fish
env HONKPASS_TEST_V2=1 make test
```

The V2 test verifies the account format, creates and edits items, and checks them
after locking, unlocking and syncing. The Send tests use Mailpit for verification codes.

Before GUI tests, quit the installed HonkPass. Test builds share its application identifier.
The smoke tests open windows and take keyboard focus.

```fish
make smoke
```

Both commands must end with `OK`.
Runs with `OFFLINE=1` cover only part of the tests and end with `PARTIAL`.
`make check` also runs the workflow and updater tests.

For hybrid signature tests, use OpenSSH 10.6 or later. Set `HONKPASS_TEST_OPENSSH_DIR` to its binary directory before you run `make test`.

After a Debug build, test shortcut filling with synthetic AppKit and WebKit forms:

```fish
fish scripts/test-fill.fish
```

This test needs Accessibility permission for the test build.
Automated tests do not establish complete coverage of Touch ID, Safari, passkeys or external login forms.

See [visual review](docs/reference/README.md) for synthetic screen captures.
Run `make help` for all build targets.

## Distribution

Developer ID distribution requires the matching certificate, provisioning profiles and an Apple notarization profile in Keychain.
Commit the source changes before archiving.
The archive command requires a clean working tree and current license resources.

```fish
make archive
make notarize NOTARY_PROFILE=your-notary-profile
```

`make archive` exports the signed application and its corresponding source archive under `.build/distribution/`.
`make notarize` sends that export to Apple and packages the accepted application as a ZIP.
These commands do not install the application.

Offer the notarized ZIP or DMG, matching `HonkPass-source.tar.gz` and `release-manifest.json` as separate downloads on the same release page.
The DMG contains the application and an Applications shortcut. It does not contain the source archive.
Keep a clear source download link beside each binary download, including update downloads.
The manifest records their hashes. The signed application records its source revision and archive hash.
Rebuilding requires the tools above and network access for dependencies.

The [public source list](support/public-source-files.txt) selects files for both source publication and the corresponding source archive.
Add new build inputs to this list before packaging a release.
Public release commits also include `public-source.json`, which records the original revision and the exported file hashes.
For releases prepared from a tag, `project.yml` contains the release version and build number.
The metadata also records the original project version, build number and file hash.

Published GitHub releases include the signed, notarized application and its corresponding source archive.

## License

HonkPass uses [GPL-3.0-only](LICENSE) and comes without warranty to the extent permitted by law.
Third-party components retain their licenses, copyright notices and attribution.
The Bitwarden SDK uses its GPL option. HonkPass does not use its commercial license.

Bundled resources include adapted Bitwarden client resources, Inter under OFL-1.1, the Public Suffix List under MPL-2.0, and original HonkPass artwork.
The application menu and About dialog open the bundled license notices without a network request.
The [license inventory](App/PassVault/Legal/inventory.json) records component versions, resource hashes and upstream modifications.

With the SDK prepared, regenerate and inspect the notices after resource or dependency changes:

```fish
make reference-source
make licenses
make check-licenses
```

The corresponding source archive includes the application, upstream source, modifications and dependency notices required by the packaging workflow.
