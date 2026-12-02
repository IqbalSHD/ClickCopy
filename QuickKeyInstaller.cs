using System;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Forms;

internal static class QuickKeyInstaller
{
    [STAThread]
    private static void Main()
    {
        try
        {
            Install();
        }
        catch (Exception exception)
        {
            MessageBox.Show(
                "Click Copy could not be installed.\r\n\r\n" + exception.Message,
                "Click Copy Setup",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }
    }

    private static void Install()
    {
        string localApplicationData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (String.IsNullOrWhiteSpace(localApplicationData))
        {
            throw new InvalidOperationException("The Windows local application data folder is unavailable.");
        }

        string programsDirectory = Path.Combine(localApplicationData, "Programs");
        string installDirectory = Path.Combine(programsDirectory, "QuickKey");
        DialogResult installChoice = MessageBox.Show(
            "Install Click Copy for the current Windows user?\r\n\r\n" +
            installDirectory +
            "\r\n\r\nThis does not require administrator access.",
            "Click Copy Setup",
            MessageBoxButtons.YesNo,
            MessageBoxIcon.Question);
        if (installChoice != DialogResult.Yes)
        {
            return;
        }

        if (Directory.Exists(installDirectory))
        {
            DialogResult replaceChoice = MessageBox.Show(
                "A Click Copy or QuickKey installation already exists. Replace its application files?\r\n\r\n" +
                "Your saved settings are stored separately and will not be removed.",
                "Click Copy Setup",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Warning);
            if (replaceChoice != DialogResult.Yes)
            {
                return;
            }
        }

        Directory.CreateDirectory(programsDirectory);
        ExtractPackage(programsDirectory);

        string widgetPath = Path.Combine(installDirectory, "QuickKey.exe");
        string configurePath = Path.Combine(installDirectory, "QuickKey-Configure.exe");
        if (!File.Exists(widgetPath) || !File.Exists(configurePath))
        {
            throw new FileNotFoundException("The installed Click Copy launchers are missing.");
        }

        try
        {
            CreateStartMenuShortcuts(installDirectory, widgetPath, configurePath);
        }
        catch (Exception exception)
        {
            MessageBox.Show(
                "Click Copy's files were installed, but its Start Menu shortcuts could not be created.\r\n\r\n" +
                exception.Message,
                "Click Copy Setup",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }

        DialogResult configureChoice = MessageBox.Show(
            "Click Copy is installed. Open its configuration now?",
            "Click Copy Setup",
            MessageBoxButtons.YesNo,
            MessageBoxIcon.Information);
        if (configureChoice == DialogResult.Yes)
        {
            try
            {
                System.Diagnostics.Process.Start(configurePath);
            }
            catch (Exception exception)
            {
                MessageBox.Show(
                    "Click Copy was installed, but configuration could not be opened.\r\n\r\n" +
                    exception.Message,
                    "Click Copy Setup",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
            }
        }
    }

    private static void ExtractPackage(string destinationRoot)
    {
        string resourceName = "QuickKeyInstaller.package.zip";
        Assembly assembly = Assembly.GetExecutingAssembly();
        using (Stream packageStream = assembly.GetManifestResourceStream(resourceName))
        {
            if (packageStream == null)
            {
                throw new InvalidDataException("The installer package is missing its embedded application files.");
            }

            using (ZipArchive archive = new ZipArchive(packageStream, ZipArchiveMode.Read, false))
            {
                string root = Path.GetFullPath(destinationRoot)
                    .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                    + Path.DirectorySeparatorChar;
                string installRoot = Path.GetFullPath(Path.Combine(root, "QuickKey"))
                    .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                    + Path.DirectorySeparatorChar;

                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string relativePath = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                    string destinationPath = Path.GetFullPath(Path.Combine(root, relativePath));
                    if (!destinationPath.StartsWith(installRoot, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new InvalidDataException("The installer package contains an invalid file path.");
                    }

                    if (entry.FullName.EndsWith("/", StringComparison.Ordinal) ||
                        entry.FullName.EndsWith("\\", StringComparison.Ordinal))
                    {
                        Directory.CreateDirectory(destinationPath);
                        continue;
                    }

                    string parentDirectory = Path.GetDirectoryName(destinationPath);
                    Directory.CreateDirectory(parentDirectory);
                    using (Stream input = entry.Open())
                    using (FileStream output = new FileStream(destinationPath, FileMode.Create, FileAccess.Write, FileShare.None))
                    {
                        input.CopyTo(output);
                    }
                }
            }
        }
    }

    private static void CreateStartMenuShortcuts(string installDirectory, string widgetPath, string configurePath)
    {
        string programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
        if (String.IsNullOrWhiteSpace(programs))
        {
            throw new InvalidOperationException("The current user's Start Menu folder is unavailable.");
        }

        string shortcutDirectory = Path.Combine(programs, "Click Copy");
        Directory.CreateDirectory(shortcutDirectory);
        CreateShortcut(Path.Combine(shortcutDirectory, "Click Copy.lnk"), widgetPath, installDirectory);
        CreateShortcut(Path.Combine(shortcutDirectory, "Configure Click Copy.lnk"), configurePath, installDirectory);
    }

    private static void CreateShortcut(string shortcutPath, string targetPath, string workingDirectory)
    {
        Type shellType = Type.GetTypeFromProgID("WScript.Shell");
        if (shellType == null)
        {
            throw new InvalidOperationException("Windows Script Host is unavailable, so Click Copy shortcuts could not be created.");
        }

        object shell = null;
        object shortcut = null;
        try
        {
            shell = Activator.CreateInstance(shellType);
            shortcut = shellType.InvokeMember(
                "CreateShortcut",
                BindingFlags.InvokeMethod,
                null,
                shell,
                new object[] { shortcutPath });

            Type shortcutType = shortcut.GetType();
            shortcutType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
            shortcutType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workingDirectory });
            shortcutType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { "Start Click Copy" });
            shortcutType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
        }
        finally
        {
            if (shortcut != null && Marshal.IsComObject(shortcut))
            {
                Marshal.FinalReleaseComObject(shortcut);
            }
            if (shell != null && Marshal.IsComObject(shell))
            {
                Marshal.FinalReleaseComObject(shell);
            }
        }
    }
}
