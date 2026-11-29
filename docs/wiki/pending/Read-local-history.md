# Read and protect local history

Run WiFiUsageChecker.exe --history to list recent hourly commits. Each completed sample is a
JSON file under %LOCALAPPDATA%\WiFiUsageChecker\history\samples, grouped by UTC date.

The history records application labels and byte counts only. It has no configured Git remote.
Keep it separate from the public source checkout, and only share a specific reviewed summary
when it is needed for troubleshooting.

A log entry proves that the collector recorded a reporting interval. It does not identify
packet contents, remote destinations, passwords, or a cause of Wi-Fi lag by itself.

## Summarize a range

Use the installed launcher to read a time range in UTC. Start is inclusive and end is exclusive.
Use whole hours, one through 168 hours, ending no later than the latest settled hour.

~~~powershell
WiFiUsageChecker.exe --report --from-utc 2026-11-29T05:00:00Z --to-utc 2026-11-29T08:00:00Z --json
~~~

The report reads a single committed revision, lists missing hours and keeps recorded zero-traffic
hours distinct. Omit --json for a table, or use --csv for application totals and missing-hour rows.
CSV adds a leading apostrophe to application labels that look like spreadsheet formulas.
