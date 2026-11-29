using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;

internal static class Program
{
    private static int Main(string[] args)
    {
        if (args.Length != 0 && args[0].StartsWith("--squirrel-", StringComparison.Ordinal))
            return 0;

        if (args.Length == 1 && args[0] == "--version")
        {
            ShowProvenance();
            return 0;
        }

        string mode = "Current";
        int minutes = 10;
        bool json = false;
        bool csv = false;
        string fromUtc = null;
        string toUtc = null;
        for (int index = 0; index < args.Length; index++)
        {
            switch (args[index])
            {
                case "--current": mode = "Current"; break;
                case "--status": mode = "Status"; break;
                case "--health": mode = "Health"; break;
                case "--history": mode = "History"; break;
                case "--report": mode = "Report"; break;
                case "--csv": csv = true; break;
                case "--from-utc":
                    if (++index == args.Length || !IsUtcHour(args[index])) return Usage();
                    fromUtc = args[index];
                    break;
                case "--to-utc":
                    if (++index == args.Length || !IsUtcHour(args[index])) return Usage();
                    toUtc = args[index];
                    break;
                case "--install-startup": mode = "InstallStartup"; break;
                case "--remove-startup": mode = "RemoveStartup"; break;
                case "--json": json = true; break;
                case "--minutes":
                    if (++index == args.Length ||
                        !Int32.TryParse(args[index], NumberStyles.None, CultureInfo.InvariantCulture, out minutes) ||
                        minutes < 1 || minutes > 60)
                        return Usage();
                    break;
                default: return Usage();
            }
        }

        if ((json && csv) || (mode == "Report" && (fromUtc == null || toUtc == null)) ||
            (mode != "Report" && (csv || fromUtc != null || toUtc != null)))
            return Usage();

        try
        {
            if (!json && !csv && mode != "Status" && mode != "Health")
                ShowProvenance();

            string script = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "WifiUsageChecker.ps1");
            if (!File.Exists(script))
                throw new FileNotFoundException("The collector script is missing from the installation.");

            string powerShell = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
            string command = "-NoLogo -NoProfile -NonInteractive -File \"" + script + "\" -Mode " + mode +
                " -Minutes " + minutes.ToString(CultureInfo.InvariantCulture) + (json ? " -Json" : "");
            if (mode == "Report")
                command += " -FromUtc " + fromUtc + " -ToUtc " + toUtc + (csv ? " -Csv" : "");
            using (Process process = Process.Start(new ProcessStartInfo(powerShell, command) { UseShellExecute = false }))
            {
                process.WaitForExit();
                return process.ExitCode;
            }
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error.Message);
            return 1;
        }
    }

    private static bool IsUtcHour(string value)
    {
        DateTimeOffset hour;
        return DateTimeOffset.TryParseExact(value, "yyyy-MM-dd\u0027T\u0027HH\u0027:00:00Z\u0027",
            CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out hour);
    }

    private static void ShowProvenance()
    {
        Console.WriteLine("Wi-Fi Usage Checker " + ProductBuild.Version);
        DateTimeOffset updated;
        if (DateTimeOffset.TryParse(ProductBuild.UpdatedAtUtc, CultureInfo.InvariantCulture,
            DateTimeStyles.RoundtripKind, out updated))
        {
            Console.WriteLine("Updated " + updated.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss 'UTC'zzz",
                CultureInfo.InvariantCulture) + " | source " + ProductBuild.Revision);
        }
        else
        {
            Console.WriteLine("Updated time unavailable.");
        }
    }

    private static int Usage()
    {
        Console.Error.WriteLine("Usage: WiFiUsageChecker.exe [--current|--status|--health|--history|--install-startup|--remove-startup] [--minutes 1-60] [--json]");
        Console.Error.WriteLine("       WiFiUsageChecker.exe --report --from-utc YYYY-MM-DDTHH:00:00Z --to-utc YYYY-MM-DDTHH:00:00Z [--json|--csv]");
        Console.Error.WriteLine("       WiFiUsageChecker.exe --version");
        return 2;
    }
}
