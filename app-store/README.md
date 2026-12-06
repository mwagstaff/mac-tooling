# Archive and upload iOS apps

The shell configuration provides `a`, backed by `archive_ios.zsh` and a Python 3
helper. Requires Xcode, its command-line tools, Python 3, and an Apple Developer
account configured for signing. No Fastlane or extra Python packages are required.
Reload your shell with `exec zsh` after installation.

```zsh
a --list
a top-scores --dry-run
a top-scores --archive-only
a top-scores                    # Archives AND uploads to App Store Connect
a train-track --archive-only
a                              # Detect from current directory; archives AND uploads
a --upload-archive '/path/to/App.xcarchive'  # Upload without rebuilding
```

Discovery searches `~/dev` (override with `--root`), ignoring hidden directories,
worktrees, dependencies and build output. Names match repository/project names,
then abbreviations, substrings or globs. Exact names take priority. Ambiguous
matches prompt in a terminal and fail in scripts. `--scheme 'Name'` overrides
scheme selection. Shared schemes with a primary iOS application are selected;
the resolved build settings must identify exactly one phone application. A
workspace explicitly referencing the project takes priority over the project.
Complex workspace groups or schemes requiring custom preparation may need a
project-specific setup before this helper can archive them.

The scheme's archive configuration is used (normally Release), targeting generic
iOS devices. Embedded watch apps/extensions follow the project's dependencies.
Current working files, including uncommitted changes, are built. No source version
numbers are edited. Archives are kept under `~/Library/Developer/Xcode/Archives`,
with an adjacent `.archive.log` and, for uploads, `.distribution` directory holding
export options and `upload.log`. Cancellation or errors preserve those artifacts.
The helper checks embedded app/extension versions against the main app before
uploading. A failed upload prints a retry command.

`--archive-only` never invokes export or upload. `--dry-run` prints build/upload
commands without executing them; Xcode still resolves build settings and may
resolve package dependencies. Ordinary invocations upload immediately, without
a confirmation prompt. Upload uses `app-store-connect`, uploads symbols and lets
Xcode manage upload build numbers. Builds are eligible for external TestFlight
and the App Store, rather than being restricted to internal testers.

By default, Xcode uses its configured developer account. For API-key authentication,
set all three variables below; keep the private key outside repositories:

```zsh
export ASC_KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_YOURKEY.p8"
export ASC_KEY_ID="YOURKEY"
export ASC_ISSUER_ID="YOUR_ISSUER_ID"
```

Signing access, certificates/profiles, an App Store Connect app record and account
agreements must be ready. The helper permits Xcode provisioning updates. Upload
success means Apple accepted the transfer, not that processing or review finished.
TestFlight groups, export compliance and App Review remain in App Store Connect.
The helper does not submit a review or release an app publicly.

## Build and run on a device

`i` (backed by `run_ios.zsh`) builds the selected app,
installs it on a paired physical device and launches it. The scheme's Run
configuration (normally Debug) is used. Each project or workspace has a separate
`run-ios-*` directory under Xcode’s DerivedData so incremental device builds can
run alongside Xcode and simulator tests. Xcode waits up to 180 seconds for the
destination during settings lookup and build. The device defaults to "Mike's iPhone" and must be unlocked to launch.
Discovery skips Swift package checkouts and stops descending a folder once it finds an Xcode project there.
A repository or project name prefix takes precedence over a substring match, so `i tab` selects Tab1.
For device builds, each target uses its configured development team, falling back
to the Top Scores team (`SJ8X4DLAN9`) if empty. This only affects the current build.
If Xcode reports “No Accounts”, `i` retries the build once using the App Store
Connect key configured above. Without a configured key it retries with locally
installed profiles. Those profiles must cover every target and its entitlements,
including any embedded watch app or extension.

```zsh
i                                  # Pick from a list of all apps
i train-uk                         # Mike’s iPhone
i top watch                        # Install Top Scores on Mike’s iPhone, then install and launch on Mike’s Apple Watch
i stone both                       # Build once, install and launch on both iPads
i stone skyla                      # Stone Age Settlers on Ippygelda (Skyla’s iPad)
i princess nova                    # Princess Ball on Ippy (Nova’s iPad)
i top*                             # Prompts if several projects match
i --device 'Ippy (Nova’s iPad)' tube
i --list
```

For `watch`, the selected iPhone scheme must embed a companion watch app.
Both devices must be reachable and unlocked. The command builds once and takes
the watch app and its bundle identifier from the resulting iPhone app. Watch unlock
checks allow 45 seconds. If the watch connection drops during installation, the
command waits three seconds and retries the watch install once using the same build.

Before selecting a project or invoking Xcode build tools, `i` checks whether Xcode
can reach the requested physical device over USB or Wi-Fi. If Xcode reports a
recovery suggestion, the command prints it. `i` checks the selected device’s lock state before fetching build settings
and again after installation, immediately before launch. In a terminal it asks you to unlock a
locked device and checks every three seconds until you do. Press Ctrl-C to
cancel. Noninteractive runs exit if the device is locked. If Xcode cannot read
the lock state, the command exits with retry instructions. `i --list` works offline.

Install and open the companion menu bar app with `app-store/phone-status/install.sh`
from the repository root. Phone Status checks Mike’s iPhone every three seconds. Open its menu for the connection and lock status of Skyla’s
and Nova’s iPads. The menu bar icon follows Mike’s iPhone.
A phone with a lock means locked, a checkmark means unlocked, a plain phone
means connected with unknown lock state, a slashed phone means unavailable,
and a question mark means the check failed. Hover for details or choose **Check
Again** from the menu. To keep it running after login, add **Phone Status** from
`~/Applications` to **System Settings → General → Login Items & Extensions**.

Run automated checks with:

```zsh
python3 -m unittest discover -s app-store -p 'test_*.py'
```
