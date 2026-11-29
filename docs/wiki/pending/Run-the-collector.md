# Run the background collector

Run build.bat --run from the source checkout to verify the collector and start it. The setup
registers a shortcut in the current account's Startup folder. It does not require a firewall
exception or a change to the machine's startup settings.

The command WiFiUsageChecker.exe --status reports the collector's latest heartbeat. The
collector waits five minutes after each UTC hour ends before closing the report. A disconnected
period with unavailable accounting remains a gap.

Run WiFiUsageChecker.exe --remove-startup to disable the shortcut and request a cooperative
stop. The existing hourly history stays on the computer.
