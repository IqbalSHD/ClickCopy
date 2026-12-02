if (-not ('QuickKeyNativeInput' -as [type])) {
    Add-Type -ReferencedAssemblies 'System.Windows.Forms.dll' -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class ClickCopyRoundedWindow
{
    private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
    private const uint DWMWCP_ROUND_SMALL = 2;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(
        IntPtr hwnd,
        int attribute,
        ref uint value,
        int valueSize);

    public static bool TryApply(IntPtr handle)
    {
        try
        {
            uint preference = DWMWCP_ROUND_SMALL;
            return DwmSetWindowAttribute(
                handle,
                DWMWA_WINDOW_CORNER_PREFERENCE,
                ref preference,
                Marshal.SizeOf(typeof(uint))) == 0;
        }
        catch (DllNotFoundException)
        {
            return false;
        }
        catch (EntryPointNotFoundException)
        {
            return false;
        }
    }
}

public static class QuickKeyNativeInput
{
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    [DllImport("user32.dll")]
    private static extern uint MapVirtualKey(uint code, uint mapType);

    public static bool IsDown(int key)
    {
        return GetAsyncKeyState(key) < 0;
    }

    public static int NormalizeKey(int key, long messageData)
    {
        bool extended = (messageData & 0x01000000L) != 0;
        if (key == 0x10)
        {
            uint scan = (uint)((messageData >> 16) & 0xFF);
            uint mapped = MapVirtualKey(scan, 3);
            return mapped == 0 ? key : (int)mapped;
        }
        if (key == 0x11) return extended ? 0xA3 : 0xA2;
        if (key == 0x12) return extended ? 0xA5 : 0xA4;
        return key;
    }
}

public sealed class QuickKeyCapturedEventArgs : EventArgs
{
    public int Code { get; private set; }
    public QuickKeyCapturedEventArgs(int code) { Code = code; }
}

public sealed class QuickKeyCaptureFilter : IMessageFilter
{
    private readonly Form owner;
    public bool Enabled { get; set; }
    public event EventHandler<QuickKeyCapturedEventArgs> KeyCaptured;

    public QuickKeyCaptureFilter(Form owner) { this.owner = owner; }

    public bool PreFilterMessage(ref Message message)
    {
        if (!Enabled || !owner.ContainsFocus ||
            (message.Msg != 0x0100 && message.Msg != 0x0104))
            return false;

        int key = message.WParam.ToInt32() & 0xFFFF;
        key = QuickKeyNativeInput.NormalizeKey(key, message.LParam.ToInt64());
        Enabled = false;
        if (KeyCaptured != null) KeyCaptured(this, new QuickKeyCapturedEventArgs(key));
        return true;
    }
}
'@
}

function Get-MouseInputCode {
    param([System.Windows.Forms.MouseButtons]$Button)

    switch ($Button) {
        ([System.Windows.Forms.MouseButtons]::Left) { return 1 }
        ([System.Windows.Forms.MouseButtons]::Right) { return 2 }
        ([System.Windows.Forms.MouseButtons]::Middle) { return 4 }
        ([System.Windows.Forms.MouseButtons]::XButton1) { return 5 }
        ([System.Windows.Forms.MouseButtons]::XButton2) { return 6 }
        default { return 0 }
    }
}

function Get-PhysicalMouseCode {
    param([int]$Code, [bool]$MouseButtonsSwapped)

    if ($MouseButtonsSwapped) {
        if ($Code -eq 1) { return 2 }
        if ($Code -eq 2) { return 1 }
    }
    return $Code
}

function Test-CopyGesture {
    param(
        [Parameter(Mandatory = $true)]$Settings,
        [Parameter(Mandatory = $true)][int]$MouseCode,
        [Parameter(Mandatory = $true)][bool]$Inside,
        [Parameter(Mandatory = $true)][scriptblock]$IsPressed,
        [Parameter(Mandatory = $true)][bool]$MouseButtonsSwapped
    )

    if (-not $Inside) { return $false }
    $requiredMouse = if ($Settings.Button -eq 'Left') { 1 } else { 2 }
    if ($MouseCode -ne $requiredMouse) { return $false }
    foreach ($entry in $Settings.Inputs) {
        $code = [int]$entry.Code
        if ($entry.Kind -eq 'Mouse') {
            $code = Get-PhysicalMouseCode -Code $code -MouseButtonsSwapped $MouseButtonsSwapped
        }
        if (-not (& $IsPressed $code)) { return $false }
    }
    return $true
}
