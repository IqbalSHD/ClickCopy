# Click Copy

![Click Copy logo](logo.png)

Click Copy is a compact, always-on-top Windows widget that puts frequently used
text within easy reach. Save up to ten entries behind numbered buttons, then
copy a selected entry directly to the clipboard without displaying its
contents on the widget.

## The challenge

People who work across multiple applications and systems often repeat the
same lookup-and-paste steps throughout the day. A computer restart or an
expired session can mean signing in again and retrieving the same account
details or other information. Finding the right value may require reopening a
password manager, file, or another application, interrupting the task at hand.

## The solution

Click Copy keeps frequently reused text in one small window. Select
a numbered button to copy its saved value, then click an input box to paste it.
Click Copy helps simplify retrieval; it does not sign in to services or
reconnect expired sessions.

## Intended audience

Click Copy is designed for Windows users with recurring copy-and-paste tasks,
including developers, system administrators, support professionals, and
others who regularly reuse account details, commands, API keys, or text
snippets. Use it only for information you are permitted to store this way;
see [Privacy and security](#privacy-and-security) before storing credentials.

## Features

- One to ten numbered copy buttons; leading and trailing spaces are preserved.
- A compact, draggable, always-on-top widget with a notification-area icon.
- Normal left-click copying or an optional custom trigger consisting of a
  required mouse click and up to two additional keyboard or mouse inputs.
- One-shot automatic paste on the next primary click outside the widget, when
  the clicked control is recognized as editable.
- Optional startup when the current user signs in to Windows.
- Saved values and copy settings encrypted using Windows data protection for
  the current Windows user.

## UI previews

These are source-based illustrations, not screenshots captured from a running
copy of Click Copy. The configuration preview uses masked, synthetic values.

- <img src="docs/screenshots/widget-preview.svg" alt="Click Copy widget preview illustration" width="100">

---

- <img src="docs/screenshots/configuration-preview.svg" alt="Click Copy configuration preview illustration" width="400">

## Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 and Windows Script Host. Organization policies may
  disable or restrict them.
- No additional packages or administrator access are required.

The launchers start PowerShell with an execution-policy bypass for that
process; they do not change the system execution policy.

## Download and install

1. Open the [GitHub Releases](https://github.com/IqbalSHD/ClickCopy/releases)
   page and download `ClickCopy-setup-<version>.exe`. Earlier releases use
   the previous QuickKey branding; for example, v0.3.0 is named
   `QuickKey-setup-0.3.0.exe`.
2. Run the setup EXE. It installs for the current Windows user, creates Start
   Menu shortcuts, and offers to open configuration.
3. If you want to check the download, compare its SHA-256 hash with the
   matching `SHA256SUMS.txt` release asset.

The setup EXE is unsigned, so Windows may show a warning. Review the source
before running it. Organization policies may block PowerShell. The setup EXE
installs the launcher EXEs and their required PowerShell scripts and assets;
the installed app uses those files together.

GitHub also provides a **Source code (zip)** archive on each release page for
people who want the source without the compiled launchers.

## Getting started

1. From the Start Menu, open **Configure Click Copy**. In the published
   v0.3.0 preview, the shortcut is **Configure QuickKey**. If using a source
   archive or repository clone instead, open `configure-items.vbs`.
2. Choose 1-10 buttons and enter a value for each one. The entries are masked.
3. Scroll below the values and choose **Normal copy** or **Copy with a secret
   trigger**. For a secret trigger, select the required click and optionally
   record up to two additional inputs.
4. Select **Save and restart**. The widget opens with your numbered buttons.
5. To start Click Copy automatically, check **Start Click Copy when I sign in
   to Windows** before saving. Startup is optional and occurs after sign-in.
   You can also enable it by running `install-startup.cmd` from the installed
   or source folder.

To open the widget manually, select **Click Copy** from the Start Menu
(**QuickKey** in v0.3.0) or run `start-widget.vbs` from a source-only folder.

## Using Click Copy

- In **Normal copy** mode, left-click a numbered button.
- In **Secret trigger** mode, use your chosen click while holding any
  additional inputs from the press until the mouse button is released.
- After copying, click an editable input box to paste once. The next primary
  click outside the widget consumes the pending paste, even if it is not an
  editable input. Copy again to retry; choosing another numbered button replaces
  the pending value. Manual Ctrl+V remains available.
- Drag the three-dot grip to move the widget.
- Select the gear button to open configuration.
- Select **-** to hide it. Click its notification-area icon to show it again,
  or right-click the icon for **Show widget**, **Configure...** and **Exit**.
- Select **x** to exit. If startup is enabled, Click Copy reopens at sign-in.

To change the number of buttons, their values, copy mode or startup setting,
select the gear button, open **Configure...** from the notification-area menu
or run `configure-items.vbs`.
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
`%LOCALAPPDATA%\QuickKey\settings.json`. Saved values and the selected copy
mode and trigger are encrypted using Windows data protection for the current
Windows user. Do not share the settings file. Settings must be entered again
for another Windows account.

The numbered buttons do not display the saved values, and the optional trigger
helps prevent accidental copying. Neither is authentication: someone who
knows or observes the trigger may use it, and someone with access to your
unlocked account may be able to access or decrypt the settings without knowing
the trigger. Programs running as your account may also access the data,
trigger, or clipboard. Clipboard history and synchronization may retain copied
values.

Automatic paste sends Ctrl+V to the selected input. Some applications,
including elevated applications or controls that do not expose their editable
state to Windows accessibility, may not support it. If the clipboard changes
or modifier keys are held when you click, automatic paste is skipped.

Lock your computer when leaving it unattended. Use an approved password
manager and follow your organization's security policies for passwords, API
keys, and other sensitive credentials. Click Copy does not provide the access
controls of a password manager.

To report a security concern privately, follow
[SECURITY.md](SECURITY.md).

## Uninstall

Exit the widget. If startup was enabled, press **Win+R**, enter `shell:startup`
and remove the **QuickKey** shortcut. Delete the **Click Copy** folder from
Start Menu > Programs and `%LOCALAPPDATA%\Programs\QuickKey`. If present,
also remove the old **QuickKey** Start Menu folder (used by v0.3.0). To delete
your saved values too, delete `%LOCALAPPDATA%\QuickKey` separately. Setup does
not include an automatic uninstaller.

The application and settings folders, launcher filenames, and startup shortcut
retain their QuickKey names for compatibility with existing installations.

If you move the project, remove the old startup shortcut and run
`install-startup.cmd` from the new location.

## Troubleshooting

- If the widget is hidden, click its notification-area icon. If it is not
  running, open **Click Copy** from the Start Menu (**QuickKey** in v0.3.0)
  or `start-widget.vbs` from a source-only folder.
- If copying fails, close any application holding the clipboard and try again.
- If settings cannot be decrypted, restore the original Windows account or
  remove the saved settings and configure your values again.
- If an interrupted save leaves settings missing, close Click Copy and rename
  `%LOCALAPPDATA%\QuickKey\.quickkey-recovery-settings.json.bak` to
  `settings.json` in the same folder. If both files exist, confirm the
  current settings before removing the encrypted recovery file.
- If an existing **QuickKey** startup shortcut points to another installation,
  configuration disables the startup checkbox. Remove or rename that shortcut
  and reopen configuration to change startup.
- If startup settings are unavailable, configuration reports the error and
  still allows other settings to be saved. If changing startup fails after
  saving values, the values remain saved; resolve the error and retry.

## Tests

From the project directory, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tests\run-tests.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tests\test-release-package.ps1"
```

The tests use temporary data and do not modify saved settings or the Startup
folder. The package test builds and extracts the installer files without
running setup. Verify startup, clipboard, and cross-application automatic paste
behavior separately on a Windows desktop.

## License

[MIT](LICENSE)
