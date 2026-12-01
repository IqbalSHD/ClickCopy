# QuickKey

![QuickKey logo](logo.png)

QuickKey is a small, always-on-top Windows widget for copying frequently used
text. Configure up to ten numbered buttons and copy a value without displaying
it in the widget.

## Features

- One to ten configurable copy buttons, with leading and trailing spaces
  preserved.
- Choose normal left-click copying or a custom trigger with a required mouse
  click and up to two additional keyboard or mouse inputs.
- A compact, draggable window and notification-area icon.
- Optional startup when the current user signs in.
- Local settings encrypted for the current Windows user.

## Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 and Windows Script Host, available by default on
  supported Windows installations. Organization policies may disable them.
- No additional packages or administrator access.

The launchers start PowerShell with an execution-policy bypass for that
process; they do not change the system execution policy.

## Download

For a versioned Windows package, open the
[GitHub Releases](https://github.com/IqbalSHD/QuickKey/releases) page and
download and run `QuickKey-setup-<version>.exe`. Setup installs QuickKey for
the current Windows user without administrator access, creates Start Menu
shortcuts, and offers to open configuration. The matching `SHA256SUMS.txt`
release asset contains the installer's SHA-256 checksum.

The installer is unsigned, so Windows may show a warning. Review the source
before running it. Organization policies may block PowerShell.

GitHub also provides a **Source code (zip)** archive on each release page for
people who want the source files without the compiled launchers.

## Getting started

1. Download and run the Windows setup as described above, or download the
   source archive or clone the repository.
2. From the Start Menu, open **Configure QuickKey**. For a source-only archive
   or repository clone, open `configure-items.vbs`.
3. Choose 1–10 buttons and enter a value for each one. The entries are masked.
4. Scroll below the values and choose **Normal copy** or **Copy with a secret
   trigger**. For a secret trigger, select the required click and optionally
   record up to two additional inputs.
5. Select **Save and restart**. QuickKey opens with your buttons.
6. To start QuickKey automatically at sign-in, run `install-startup.cmd` from
   the installed or source folder.

Open **QuickKey** from the Start Menu or `start-widget.vbs` from a source-only
folder to start the widget manually. Windows must finish signing in before the
widget can appear.

## Using QuickKey

- In **Normal copy** mode, left-click a numbered button.
- In **Secret trigger** mode, use your chosen click while holding any
  additional inputs from the press until the mouse button is released.
- Drag the `:` grip to move the widget.
- Select **-** to hide it. Click its notification-area icon to show it again,
  or right-click the icon for **Show widget**, **Configure...** and **Exit**.
- Select **x** to exit. If startup is enabled, QuickKey reopens at sign-in.

To change the number of buttons, their values, or the copy mode, open
**Configure...** from the notification-area menu or run `configure-items.vbs`.
Leave a saved field blank to keep that value. To record an optional trigger
input, select **Record input**, then press the desired key or click the
listening button with the desired mouse button. Use **Clear** or
**Cancel capture** as needed.

A saved secret trigger is hidden when configuration is reopened; use
**Replace saved trigger** to choose a new one. Some system-reserved or
vendor-specific inputs may not be detectable. Retry or select another input
if recording times out.

Saving a lower button count permanently removes saved values above that
count after confirmation. Adding those buttons later requires their values to
be entered again. **Cancel**, or declining the confirmation, changes nothing.

If upgrading from an earlier version, open `configure-items.vbs` and choose a
copy mode. Existing saved values remain available; the widget asks for this
one-time setup before copying.

## Privacy and security

Settings are stored outside the project at
`%LOCALAPPDATA%\QuickKey\settings.json` and encrypted using Windows data
protection for the current Windows user. The selected copy mode and trigger
are encrypted too. Do not share the settings file. Settings must be entered
again for another Windows account.

Other programs running as your account may access the data, trigger or clipboard.
Clipboard history and synchronization may retain copied values. The mouse and
keyboard gesture prevents accidental copies; it is not authentication.
QuickKey is not a replacement for a password manager.

## Uninstall

Exit the widget. If startup was enabled, press **Win+R**, enter `shell:startup`
and remove the **QuickKey** shortcut. Delete the **QuickKey** folder from
Start Menu > Programs and `%LOCALAPPDATA%\Programs\QuickKey`. To delete your
saved values too, delete `%LOCALAPPDATA%\QuickKey` separately. Setup does not
include an automatic uninstaller.

If you move the project, remove the old startup shortcut and run
`install-startup.cmd` from the new location.

## Troubleshooting

- If the widget is hidden, click its notification-area icon. If it is not
  running, open **QuickKey** from the Start Menu or `start-widget.vbs` from a
  source-only folder.
- If copying fails, close any application holding the clipboard and try again.
- If settings cannot be decrypted, restore the original Windows account or
  remove the saved settings and configure your values again.
- If an interrupted save leaves settings missing, close QuickKey and rename
  `%LOCALAPPDATA%\QuickKey\.quickkey-recovery-settings.json.bak` to
  `settings.json` in the same folder. If both files exist, confirm the
  current settings before removing the encrypted recovery file.
- If an existing QuickKey startup shortcut points to another installation,
  remove that shortcut before installing the new one.

## Tests

From the project directory, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tests\run-tests.ps1"
```

The tests use temporary synthetic data and do not modify saved settings or the
Startup folder. A real desktop sign-in is still needed to verify startup.

## License

[MIT](LICENSE)
