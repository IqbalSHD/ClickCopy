using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

internal static class QuickKeyLauncher
{
    [STAThread]
    private static void Main()
    {
        try
        {
            string directory = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string executableName = Path.GetFileNameWithoutExtension(Assembly.GetExecutingAssembly().Location);
            bool configure = string.Equals(executableName, "QuickKey-Configure", StringComparison.OrdinalIgnoreCase);
            string scriptName = configure ? "configure-items.ps1" : "widget.ps1";
            string scriptPath = Path.Combine(directory, scriptName);
            string windowsDirectory = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string powershellPath = Path.Combine(windowsDirectory, @"System32\WindowsPowerShell\v1.0\powershell.exe");

            if (!File.Exists(scriptPath))
            {
                throw new FileNotFoundException("A required Click Copy script is missing.", scriptPath);
            }
            if (!File.Exists(powershellPath))
            {
                throw new FileNotFoundException("Windows PowerShell 5.1 was not found.", powershellPath);
            }

            ProcessStartInfo startInfo = new ProcessStartInfo();
            startInfo.FileName = powershellPath;
            startInfo.Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " + QuoteArgument(scriptPath);
            startInfo.WorkingDirectory = directory;
            startInfo.CreateNoWindow = true;
            startInfo.WindowStyle = ProcessWindowStyle.Hidden;
            startInfo.UseShellExecute = false;
            Process.Start(startInfo);
        }
        catch (Exception exception)
        {
            MessageBox.Show(
                "Could not start Click Copy.\r\n\r\n" + exception.Message,
                "Click Copy",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }
    }

    private static string QuoteArgument(string value)
    {
        return "\"" + value.Replace("\"", "\\\"") + "\"";
    }
}
