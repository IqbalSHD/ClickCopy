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

if (-not ('QuickKeyAutoPaste' -as [type])) {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, WindowsBase
    Add-Type -ReferencedAssemblies 'System.Windows.Forms.dll', ([System.Windows.Automation.AutomationElement].Assembly.Location), ([System.Windows.Automation.AutomationIdentifier].Assembly.Location), ([System.Windows.Point].Assembly.Location) -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Forms;

public sealed class QuickKeyAutoPaste : IDisposable
{
    private const int WH_MOUSE_LL = 14;
    private const int WM_LBUTTONUP = 0x0202;
    private const int WM_RBUTTONUP = 0x0205;
    private const uint GA_ROOT = 2;
    private const uint KEYEVENTF_KEYUP = 2;
    private delegate IntPtr MouseHook(int code, IntPtr message, IntPtr data);
    [StructLayout(LayoutKind.Sequential)]
    private struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)]
    private struct MouseData { public Point Point; public uint MouseDataValue, Flags, Time; public IntPtr ExtraInfo; }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SetWindowsHookEx(int id, MouseHook callback, IntPtr module, uint threadId);
    [DllImport("user32.dll")]
    private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")]
    private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto)]
    private static extern IntPtr GetModuleHandle(string name);
    [DllImport("user32.dll")]
    private static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")]
    private static extern IntPtr GetAncestor(IntPtr window, uint flags);
    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")]
    private static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extraInfo);

    private readonly Form owner;
    private readonly MouseHook callback;
    private readonly Timer timer;
    private IntPtr hook;
    private IntPtr targetWindow;
    private Point clickPoint;
    private string value;

    public QuickKeyAutoPaste(Form owner)
    {
        this.owner = owner;
        callback = OnMouse;
        timer = new Timer();
        timer.Interval = 150;
        timer.Tick += OnTimer;
    }

    public bool Armed { get { return hook != IntPtr.Zero; } }

    public void Arm(string copiedValue)
    {
        Cancel();
        value = copiedValue;
        hook = SetWindowsHookEx(WH_MOUSE_LL, callback, GetModuleHandle(null), 0);
        if (hook == IntPtr.Zero)
        {
            value = null;
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }

    public void Cancel()
    {
        timer.Stop();
        if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook);
        hook = IntPtr.Zero;
        value = null;
    }

    private IntPtr OnMouse(int code, IntPtr message, IntPtr data)
    {
        int buttonUp = SystemInformation.MouseButtonsSwapped ? WM_RBUTTONUP : WM_LBUTTONUP;
        if (code >= 0 && message.ToInt32() == buttonUp)
        {
            MouseData mouse = (MouseData)Marshal.PtrToStructure(data, typeof(MouseData));
            IntPtr window = GetAncestor(WindowFromPoint(mouse.Point), GA_ROOT);
            if ((mouse.Flags & 1) == 0 && window != IntPtr.Zero && window != owner.Handle)
            {
                clickPoint = mouse.Point;
                targetWindow = window;
                UnhookWindowsHookEx(hook);
                hook = IntPtr.Zero;
                timer.Start();
            }
        }
        return CallNextHookEx(IntPtr.Zero, code, message, data);
    }

    private void OnTimer(object sender, EventArgs e)
    {
        timer.Stop();
        string copiedValue = value;
        value = null;
        try
        {
            if (GetAncestor(GetForegroundWindow(), GA_ROOT) != targetWindow ||
                GetAncestor(WindowFromPoint(clickPoint), GA_ROOT) != targetWindow ||
                (GetAsyncKeyState(0x10) & 0x8000) != 0 ||
                (GetAsyncKeyState(0x11) & 0x8000) != 0 ||
                (GetAsyncKeyState(0x12) & 0x8000) != 0 ||
                (GetAsyncKeyState(0x5B) & 0x8000) != 0 ||
                (GetAsyncKeyState(0x5C) & 0x8000) != 0 ||
                !Clipboard.ContainsText() || Clipboard.GetText() != copiedValue) return;

            AutomationElement focused = AutomationElement.FocusedElement;
            object pattern;
            if (focused == null || !focused.Current.IsEnabled ||
                !focused.Current.BoundingRectangle.Contains(new System.Windows.Point(clickPoint.X, clickPoint.Y)) ||
                !focused.TryGetCurrentPattern(ValuePattern.Pattern, out pattern) ||
                ((ValuePattern)pattern).Current.IsReadOnly) return;

            AutomationElement clicked = AutomationElement.FromPoint(new System.Windows.Point(clickPoint.X, clickPoint.Y));
            while (clicked != null && !AutomationElement.Compare(clicked, focused))
                clicked = TreeWalker.ControlViewWalker.GetParent(clicked);
            if (clicked == null || GetAncestor(GetForegroundWindow(), GA_ROOT) != targetWindow ||
                !Clipboard.ContainsText() || Clipboard.GetText() != copiedValue) return;

            keybd_event(0x11, 0, 0, UIntPtr.Zero);
            keybd_event(0x56, 0, 0, UIntPtr.Zero);
            keybd_event(0x56, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
            keybd_event(0x11, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        }
        catch (Exception) { }
    }

    public void Dispose()
    {
        Cancel();
        timer.Dispose();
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
