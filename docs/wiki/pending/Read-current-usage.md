# Read current usage

Run WiFiUsageChecker.exe --current --minutes 10 for a table. Add --json when another tool needs
the same report as structured data. Valid reporting windows are one through sixty minutes.

The report contains separate download and upload byte counts. Attribution comes from the active
Windows Wi-Fi profile. An unattributed row is traffic that accounting cannot name. Recent
accounting can lag the network activity you are seeing.

You can compare a short reporting window with the router's device totals. The checker sees
traffic attributed on this computer. It does not measure every device on the network or prove
what caused a service interruption.
