Option Explicit

Dim shell, fileSystem, folder, powerShellPath, widgetPath, quote, command
Set shell = CreateObject("WScript.Shell")
Set fileSystem = CreateObject("Scripting.FileSystemObject")
folder = fileSystem.GetParentFolderName(WScript.ScriptFullName)
powerShellPath = shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"
widgetPath = fileSystem.BuildPath(folder, "widget.ps1")
quote = Chr(34)

If Not fileSystem.FileExists(powerShellPath) Or Not fileSystem.FileExists(widgetPath) Then
    MsgBox "Could not start Click Copy because a required file is missing.", vbCritical, "Click Copy"
    WScript.Quit 1
End If

command = quote & powerShellPath & quote & " -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " & quote & widgetPath & quote
shell.Run command, 0, False
