using Condition = System.Windows.Automation.Condition;
using System;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Automation;
using E = System.Windows.Automation.AutomationElement;

namespace PlumeShift;

internal sealed class Phoenix
{
    string[] order = Array.Empty<string>();
    string? floated;
    uint process;
    public void Reset() { order = Array.Empty<string>(); floated = null; }
    public static IntPtr Foreground()
    {
        var h = GetForegroundWindow();
        if (h == 0) return 0;
        GetWindowThreadProcessId(h, out var pid);
        try
        {
            using var p = Process.GetProcessById((int)pid);
            return p.ProcessName is "DiscordCanary" or "Discord Canary" or "Discord" or "DiscordPTB" or "DiscordPhoenix" or "Discord Phoenix" ? h : 0;
        }
        catch (Exception) { return 0; }
    }
    static E? Find(E root, ControlType type, params string[] names)
    {
        var choices = names.Select(n => (Condition)new PropertyCondition(E.NameProperty, n)).ToArray();
        var filter = new AndCondition(new PropertyCondition(E.ControlTypeProperty, type), choices.Length == 1 ? choices[0] : new OrCondition(choices));
        return root.FindFirst(TreeScope.Descendants, filter);
    }
    static E[] Children(E root) => root.FindAll(TreeScope.Children, Condition.TrueCondition).Cast<E>().ToArray();
    static E? Wait(Func<E?> query)
    {
        for (int i = 0; i < 22; i++)
        {
            try { var el = query(); if (el != null) return el; }
            catch (ElementNotAvailableException) { }
            Thread.Sleep(25);
        }
        return null;
    }
    static bool Click(IntPtr h, E? button)
    {
        if (button == null || Foreground() != h || !button.TryGetCurrentPattern(InvokePattern.Pattern, out var action)) return false;
        ((InvokePattern)action).Invoke();
        return true;
    }
    static E? Profile(E root) => Find(root, ControlType.Button, "プロフィールとステータスを管理", "Manage profile and status", "Manage your profile and status");
    static string Account(E root)
    {
        var p = Profile(root);
        return p == null ? "" : Children(p).LastOrDefault(x => x.Current.ControlType == ControlType.Text)?.Current.Name ?? "";
    }
    static E? Voice(E root)
    {
        var profile = Profile(root);
        if (profile == null) return null;
        var panel = TreeWalker.ControlViewWalker.GetParent(profile);
        return Children(panel).FirstOrDefault(b => b.Current.ControlType == ControlType.Button &&
           (b.Current.Name.EndsWith("に切り替え", StringComparison.Ordinal) || b.Current.Name.StartsWith("Switch to ", StringComparison.Ordinal)));
    }
    bool Learn(IntPtr h, E root)
    {
        if (!Click(h, Profile(root)) || !Click(h, Wait(() => Find(root, ControlType.Button, "アカウントの切り替え", "Switch Accounts")))) return false;
        var list = Wait(() => Find(root, ControlType.List, "アカウントの管理", "Manage Accounts"));
        if (list == null) return false;
        var dialog = TreeWalker.ControlViewWalker.GetParent(list);
        var names = Children(list).Where(r => r.Current.ControlType == ControlType.Group || r.Current.ControlType == ControlType.ListItem)
            .Select(r => r.Current.Name.Split(',')[0].Trim()).ToArray();
        if (!Click(h, Find(dialog, ControlType.Button, "Close", "閉じる"))) return false;
        if (names.Length is < 2 or > 5 || names.Any(string.IsNullOrEmpty) || names.Distinct().Count() != names.Length) return false;
        order = names;
        return Wait(() => Profile(root)) != null;
    }
    static E[] Windows(uint pid) => E.RootElement.FindAll(TreeScope.Children, new PropertyCondition(E.ProcessIdProperty, (int)pid)).Cast<E>().ToArray();
    static E? Menu(uint pid, bool floating)
    {
        foreach (var window in Windows(pid))
        {
            var row = floating ? Find(window, ControlType.MenuItem, "他のウィンドウの上に表示", "Float Above Other Windows")
                              : Find(window, ControlType.MenuItem, "Discord内に固定", "Keep Inside Discord");
            if (row != null) return row;
        }
        return null;
    }
    bool TogglePip(IntPtr h, bool toFloat)
    {
        foreach (var w in Windows(process))
        {
            if ((w.Current.NativeWindowHandle == h.ToInt64()) != toFloat) continue;
            var stop = Find(w, ControlType.Button, "視聴を中止", "Stop Watching");
            if (stop == null) continue;
            var parent = TreeWalker.ControlViewWalker.GetParent(stop);
            var more = Children(parent).FirstOrDefault(b => b.Current.ControlType == ControlType.Button && b.Current.Name is "他のオプション" or "More Options" or "More options");
            if (!Click(h, more)) continue;
            var row = Wait(() => Menu(process, toFloat));
            if (row == null) return false;
            var current = Foreground();
            GetWindowThreadProcessId(current, out var id);
            return id == process && Click(current, row);
        }
        return false;
    }
    public static Rect Sidebar(IntPtr h)
    {
        var root = E.FromHandle(h);
        if (Find(root, ControlType.Button, "Close", "閉じる") == null) return Rect.Empty;
        var link = Find(root, ControlType.Hyperlink, "Phoenix") ?? Find(root, ControlType.ListItem, "Phoenix");
        if (link == null || link.Current.IsOffscreen) return Rect.Empty;
        var search = Find(root, ControlType.Edit, "検索", "Search", "Search settings", "設定を検索");
        if (search == null || Math.Abs(link.Current.BoundingRectangle.Left - search.Current.BoundingRectangle.Left) > 90) return Rect.Empty;
        var pane = TreeWalker.ControlViewWalker.GetParent(search);
        return pane.Current.BoundingRectangle;
    }
    public bool Handle(IntPtr h, int key, bool pip)
    {
        GetWindowThreadProcessId(h, out var pid);
        if (pid != process) { Reset(); process = pid; }
        var root = E.FromHandle(h);
        if (key == 0x50) return TogglePip(h, true) || TogglePip(h, false);
        if (key == 0x0D)
        {
            if (!Click(h, Voice(root))) return false;
        }
        else
        {
            int slot = key - 0x31;
            if (key == 0x26 || key == 0x28)
            {
                if (order.Length == 0 && !Learn(h, root)) return false;
                var at = Array.IndexOf(order, Account(root));
                if (at < 0) return false;
                slot = Next(at, order.Length, key == 0x26 ? -1 : 1);
            }
            if (slot is < 0 or > 4) return false;
            // Phoenix maps Alt+1..5 to the numbered account action.
            if (pip && floated == null && Find(root, ControlType.Button, "Stop Watching", "視聴を中止") != null)
            {
                var owner = Account(root);
                if (owner.Length > 0 && (slot >= order.Length || owner != order[slot]) && TogglePip(h, true))
                {
                    floated = owner;
                    Thread.Sleep(70);
                    return SendSlot(h, slot);
                }
            }
            if (!SendSlot(h, slot)) return false;
        }
        if (pip && floated != null)
        {
            for (int i = 0; i < 14 && Foreground() == h; i++)
            {
                Thread.Sleep(45);
                if (Account(root) == floated)
                {
                    if (TogglePip(h, false)) floated = null;
                    break;
                }
            }
        }
        return true;
    }
    static int Next(int at, int count, int step) => (at + count + step) % count;
    public static bool Test() => Enumerable.Range(2, 4).All(n => Enumerable.Range(0, n).All(i => Next(Next(i, n, 1), n, -1) == i)) && Marshal.SizeOf<Input>() == 40;
    static bool SendSlot(IntPtr h, int slot)
    {
        // Wait for the user's modifiers to clear. Never synthesize their release.
        for (int i = 0; i < 150; i++)
        {
            if (Foreground() != h) return false;
            if (new[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }.All(k => (GetAsyncKeyState(k) & 0x8000) == 0))
            {
                ushort digit = (ushort)(slot + 0x31);
                Input[] sequence = { new(0x12, false), new(digit, false), new(digit, true), new(0x12, true) };
                return SendInput(4, sequence, Marshal.SizeOf<Input>()) == 4;
            }
            Thread.Sleep(8);
        }
        return false;
    }
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    struct Input
    {
        [FieldOffset(0)] public uint type;
        [FieldOffset(8)] public ushort vk;
        [FieldOffset(12)] public uint flags;
        public Input(ushort key, bool up) { type = 1; vk = key; flags = up ? 2u : 0u; }
    }
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern uint SendInput(uint count, Input[] inputs, int size);
}
