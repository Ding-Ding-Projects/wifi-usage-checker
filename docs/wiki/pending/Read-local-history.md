# Read and protect local history

Run WiFiUsageChecker.exe --history to list recent hourly commits. Each completed sample is a
JSON file under %LOCALAPPDATA%\WiFiUsageChecker\history\samples, grouped by UTC date.

The history records application labels and byte counts only. It has no configured Git remote.
Keep it separate from the public source checkout, and only share a specific reviewed summary
when it is needed for troubleshooting.

A log entry proves that the collector recorded a reporting interval. It does not identify
packet contents, remote destinations, passwords, or a cause of Wi-Fi lag by itself.
