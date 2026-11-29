# Run the background collector

Run build.bat --run from the source checkout to verify the collector and start it. The setup
registers a shortcut in the current account's Startup folder. It does not require a firewall
exception or a change to the machine's startup settings.

The command WiFiUsageChecker.exe --status reports the collector's latest heartbeat. The
collector waits five minutes after each UTC hour ends before closing the report. A disconnected
period with unavailable accounting remains a gap.

Run WiFiUsageChecker.exe --remove-startup to disable the shortcut and request a cooperative
stop. The existing hourly history stays on the computer.

## Verify a running collector

WiFiUsageChecker.exe --health checks Startup registration, process ownership and heartbeat time
separately. A worker carrying a stale heartbeat remains visible as stale even if the process
still exists. A matching process ID alone does not establish that it is the collector.
