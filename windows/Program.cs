using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace PlumeShift;

internal sealed partial class Program : Application
{
    readonly string config = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PlumeShift", "plugins.json");
    readonly Dictionary<string, bool> flags = new();
    readonly Window settings = new() { Title = "PlumeShift", Width = 500, Height = 590, ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.CenterScreen };
    readonly Window badge = new() { WindowStyle = WindowStyle.None, ResizeMode = ResizeMode.NoResize, ShowInTaskbar = false, Topmost = true, ShowActivated = false, Width = 146, Height = 32 };
    readonly Forms.NotifyIcon tray = new() { Icon = System.Drawing.SystemIcons.Application, Text = "PlumeShift" };
    readonly HashSet<int> registered = new();
    readonly Phoenix client = new();
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(300) };
    readonly TextBlock status = new() { TextWrapping = TextWrapping.Wrap, Foreground = Brushes.Aquamarine };
    IntPtr handle;
    bool running, scanning, quitting;
    static readonly (string Id, string Title, string Help)[] Features = {
        ("switch", "アカウント切替", "Ctrl + Alt + Shift + ↑ ↓ または 1〜5"),
        ("voice", "通話に戻る", "Ctrl + Alt + Shift + Enter"),
        ("pip", "配信を引き継ぐ", "切替中に純正 PiP を他のウィンドウの上に表示"),
        ("player", "純正 PiP の表示切替", "Ctrl + Alt + Shift + P でフロート・固定"),
        ("profiles", "追加プロフィール", "通知領域で別の Phoenix ウィンドウを管理"),
        ("badge", "Discord 設定のボタン", "設定サイドバーのそばに PlumeShift を表示")
    };
    static readonly int[] Keys = { 0x26, 0x28, 0x31, 0x32, 0x33, 0x34, 0x35, 0x0D, 0x50 };
    [STAThread]
    static int Main(string[] args)
    {
        if (args.Contains("--selftest")) return TestInstall() && Phoenix.Test() && Keys.Distinct().Count() == Keys.Length ? 0 : 1;
        using var mutex = new Mutex(true, @"Local\PlumeShift.senkkag", out bool first);
        if (!first) return 0;
        var app = new Program { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.Startup += (_, _) => app.Start();
        return app.Run();
    }
    bool On(string id) => flags.GetValueOrDefault(id, true);
    void Open() { settings.Show(); settings.Activate(); }
    void Start()
    {
        try { if (File.Exists(config)) foreach (var pair in JsonSerializer.Deserialize<Dictionary<string, bool>>(File.ReadAllText(config)) ?? new()) flags[pair.Key] = pair.Value; }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { status.Text = "設定を読み込めませんでした。"; }
        var body = new StackPanel { Margin = new Thickness(24) };
        settings.Background = new SolidColorBrush(Color.FromRgb(21, 22, 29));
        settings.Content = body;
        body.Children.Add(new TextBlock { Text = "PlumeShift", FontSize = 25, FontWeight = FontWeights.Bold, Foreground = Brushes.White });
        body.Children.Add(new TextBlock { Text = "プラグイン    /    WINDOWS PREVIEW", Margin = new Thickness(0, 8, 0, 16), Foreground = Brushes.Aquamarine });
        foreach (var (id, title, help) in Features)
        {
            var row = new StackPanel();
            row.Children.Add(new TextBlock { Text = title, Foreground = Brushes.White, FontSize = 15, FontWeight = FontWeights.SemiBold });
            row.Children.Add(new TextBlock { Text = help, Foreground = Brushes.LightGray, Margin = new Thickness(0, 3, 0, 0) });
            var toggle = new CheckBox { IsChecked = On(id), Content = row, Padding = new Thickness(10, 0, 0, 0), Margin = new Thickness(0, 6, 0, 10), VerticalContentAlignment = VerticalAlignment.Center };
            toggles[id] = toggle;
            toggle.Click += (_, _) =>
            {
                flags[id] = toggle.IsChecked == true;
                try { Directory.CreateDirectory(Path.GetDirectoryName(config)!); File.WriteAllText(config, JsonSerializer.Serialize(flags)); }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException) { status.Text = "設定を保存できませんでした。"; }
            };
            body.Children.Add(toggle);
        }
        var reset = new Button { Content = "アカウント順を再取得（次の上下キー操作時）", Padding = new Thickness(5) };
        reset.Click += (_, _) => { if (!running) client.Reset(); };
        body.Children.Add(reset);
        body.Children.Add(status);
        settings.Closing += (_, e) => { if (!quitting) { e.Cancel = true; settings.Hide(); } };
        handle = new WindowInteropHelper(settings).EnsureHandle();
        HwndSource.FromHwnd(handle).AddHook(Receive);
        var open = new Button { Content = "PlumeShift   ·   設定", Background = Brushes.Aquamarine };
        open.Click += (_, _) => Open();
        badge.Content = open;
        tray.ContextMenuStrip = new Forms.ContextMenuStrip();
        tray.ContextMenuStrip.Items.Add("設定・プラグイン", null, (_, _) => Open());
        tray.ContextMenuStrip.Items.Add("Discord にパッチを適用…", null, (_,_) => Setup());
        profiles.DropDownOpening += (_,_) => Populate();
        tray.ContextMenuStrip.Items.Add(profiles);
        tray.ContextMenuStrip.Items.Add("終了", null, (_, _) => { quitting = true; Shutdown(); });
        tray.DoubleClick += (_, _) => Open();
        tray.Visible = true;
        timer.Tick += (_, _) => Tick();
        timer.Start();
        if (!File.Exists(Path.Combine(Root, "installed"))) Setup();
    }
    protected override void OnExit(ExitEventArgs e)
    {
        timer.Stop();
        foreach (var k in registered) UnregisterHotKey(handle, k);
        tray.Dispose();
        base.OnExit(e);
    }
    void Tick()
    {
        try { Import(); } catch (Exception) { status.Text = "Sunbird の設定を読み込めませんでした。"; }
        profiles.Available = On("profiles");
        var target = Phoenix.Foreground();
        foreach (var k in Keys)
        {
            bool wanted = target != 0 && On(k == 0x0D ? "voice" : k == 0x50 ? "player" : "switch");
            if (!wanted && registered.Remove(k)) UnregisterHotKey(handle, k);
            if (wanted && !registered.Contains(k))
            {
                if (RegisterHotKey(handle, k, 0x4007, (uint)k)) registered.Add(k);
                else status.Text = "競合するショートカットがあります。";
            }
        }
        if (target == 0 || !On("badge")) { badge.Hide(); return; }
        if (!scanning) _ = Locate(target);
    }
    async Task Locate(IntPtr target)
    {
        scanning = true;
        try
        {
            var frame = await Task.Run(() => Phoenix.Sidebar(target));
            if (frame.IsEmpty || !On("badge") || target != Phoenix.Foreground()) { badge.Hide(); return; }
            var transform = HwndSource.FromHwnd(handle).CompositionTarget.TransformFromDevice;
            var p = transform.Transform(frame.TopLeft);
            badge.Left = p.X;
            badge.Top = Math.Max(0, p.Y - badge.Height - 4);
            badge.Show();
        }
        catch (Exception) { badge.Hide(); }
        finally { scanning = false; }
    }
    IntPtr Receive(IntPtr hwnd, int message, IntPtr w, IntPtr l, ref bool handled)
    {
        if (message != 0x312 || !registered.Contains((int)w)) return IntPtr.Zero;
        handled = true;
        var target = Phoenix.Foreground();
        if (target != 0 && !running) _ = RunKey(target, (int)w);
        return IntPtr.Zero;
    }
    async Task RunKey(IntPtr target, int key)
    {
        running = true;
        var pip = On("pip");
        try
        {
            var ok = await Task.Run(() => client.Handle(target, key, pip));
            status.Text = ok ? "" : "対象を確認できません。チャット画面で再試行してください。";
            if (!ok) System.Media.SystemSounds.Beep.Play();
        }
        catch (Exception) { status.Text = "Phoenix の操作に失敗しました。"; }
        finally { running = false; }
    }
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hwnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hwnd, int id);
}
