# Wi-Fi Usage Checker

See which applications have recently used Wi-Fi on your Windows computer. The collector runs after
you sign in and commits a JSON summary of each completed UTC hour to a local Git history.

## Install and use

1. Run `.\build.bat --run` from the checkout. It checks the collector, acquires a verified Git
   package if needed, registers a startup shortcut for the current account and starts the collector.
2. Run this command to see the last ten minutes of recorded traffic.

```powershell
powershell.exe -NoProfile -File .\WifiUsageChecker.ps1 -Mode Current -Minutes 10 -Json
```

The table view is the default. Add `-Json` for automation, `-Mode Status` to check the worker, or
`-Mode History` to list recent commits. Run `-Mode RemoveStartup` to stop the collector and remove
its startup shortcut while keeping the local history.

## What gets stored

The live accounting comes from the active Wi-Fi profile. The data can lag real traffic and may
identify an app, a service or an unattributed bucket. Rates are not inferred from process socket
counts. A five-minute delay lets the accounting settle before each hourly summary. The first
successful startup records the latest completed hour. Gaps while the collector cannot run or
Wi-Fi is unavailable remain gaps.

The runtime writes labels and byte counts to `%LOCALAPPDATA%\WiFiUsageChecker\history`. It does
not collect packet contents, destinations, network names or credentials. The history has no Git
remote. The source checkout has a different purpose and never contains live usage records.

## Verify

Run `build.bat` to check the script and exercise the hourly recorder against synthetic readings.
The test verifies the completed-hour boundary, exact commit scope, duplicate prevention and
remote refusal. For additional usage examples, see the [operator guide](docs/index.html).

See the [required feature status](docs/feature-status.md) for verified behavior and open work.

## Packages and the phone guide

Run `build-installer.bat /s` to create the unsigned Squirrel.Windows package. A built launcher
prints its source, version and recorded update time with `--version`. Windows may show an
unknown-publisher warning for the unsigned package.

Build the phone-size PDF from the tracked guide and pending wiki with
`python scripts/build-guide-pdf.py`. Its Python versions are listed in `requirements-docs.txt`.

A successful publication-language scan for a push to main starts the release workflow. It builds
from the scanned commit with `build-installer.bat --production`, which skips collector tests and
retains installer output validation. The workflow does not start the collector or read its usage
history. To publish a new release, increment the version in `product.json`. The release tag
identifies the source commit. An existing tag for another commit is rejected.

The normal release contains `Setup.exe`, `RELEASES`, the full Squirrel package, the phone guide
and `SHA256SUMS`. The publisher downloads the attachments and checks their hashes before reporting
success. For local collector verification, keep using `build.bat`.

## Summarize committed hourly usage

`WiFiUsageChecker.exe --report --from-utc 2026-11-29T05:00:00Z --to-utc 2026-11-29T08:00:00Z --json`

The range uses whole UTC hours, an inclusive start and an exclusive end. Reports cover up to
168 settled hours and distinguish missing records from recorded zero traffic. `--csv` produces
application totals and missing-hour rows. Redirect output only to a location you intend to use.

## Check collector health

`WiFiUsageChecker.exe --health` returns JSON with Startup registration, worker identity
verification, heartbeat time and the last recorded UTC hour. Use `Worker` to distinguish
running, stopped, stale and unverifiable states. `ReportingState` records what the worker last
reported. The existing `--status` command still returns the saved status.

## Dim Sum condition

The dim sum code (the dim sum surprise, its switch and the dim sum release code
names) can never be turned off and may not be modified, removed or bypassed
without written permission. See `LICENSE`.

## Feature conditions

Each feature the software ships is protected by its own condition in `LICENSE`. No one may modify,
remove, disable or bypass a protected feature without written permission.
