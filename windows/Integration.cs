using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using Forms = System.Windows.Forms;

namespace PlumeShift;

internal sealed partial class Program
{
    static readonly string Local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    static readonly string Root = Path.Combine(Local, "PlumeShift");
    static readonly string[] Homes = Environment.GetEnvironmentVariable("PHOENIX_HOME") is string home ? [home] :
        new[] { "DiscordCanary", "Discord", "DiscordPTB" }.Select(d => Path.Combine(Local, d, "phoenix", "sunbird"))
        .Append(Path.Combine(Local, "DiscordPhoenix", "sunbird")).ToArray();
    readonly Dictionary<string, System.Windows.Controls.CheckBox> toggles = new();
    readonly Forms.ToolStripMenuItem profiles = new("プロフィール");
    long revision;
    static void Install(string folder)
    {
        Directory.CreateDirectory(folder);
        foreach (string name in new[] { "plumeshift.wasm", "plumeshift-logger.wasm" })
        {
            using var src = Assembly.GetExecutingAssembly().GetManifestResourceStream(name) ?? throw new IOException(name);
            using var buffer = new MemoryStream();
            src.CopyTo(buffer);
            var bytes = buffer.ToArray();
            var path = Path.Combine(folder, name);
            if (File.Exists(path))
            {
                var old = File.ReadAllBytes(path);
                if (old.SequenceEqual(bytes)) continue;
                var backup = path + "." + Convert.ToHexString(SHA256.HashData(old)) + ".bak";
                if (!File.Exists(backup)) File.Copy(path, backup);
            }
            var temp = path + "." + Guid.NewGuid();
            File.WriteAllBytes(temp, bytes);
            File.Move(temp, path, true);
        }
    }
    static bool TestInstall()
    {
        var dir = Directory.CreateTempSubdirectory();
        try { Install(dir.FullName); Install(dir.FullName); return dir.GetFiles("*.wasm").Length == 2; }
        finally { dir.Delete(true); }
    }
    async void Setup()
    {
        if (MessageBox.Show("Sunbird に設定と履歴のプラグインを追加します。履歴の記録は初期状態でオフです。", "PlumeShift · パッチを適用", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
        try
        {
            foreach (var path in Homes.Where(h => Directory.Exists(Path.GetDirectoryName(Path.GetDirectoryName(h))) || h == Homes.Last()))
                Install(Path.Combine(path, "plugins"));
            Directory.CreateDirectory(Root);
            File.WriteAllText(Path.Combine(Root, "installed"), "0.2.0");
            if (!File.Exists(Path.Combine(Local, "Sunbird", "sunbird.exe")) &&
                MessageBox.Show("公式 Sunbird v0.8.1 をダウンロードして起動しますか？ 先に Discord Phoenix を終了してください。", "Sunbird", MessageBoxButton.YesNo) == MessageBoxResult.Yes)
            {
                using var client = new HttpClient();
                var bytes = await client.GetByteArrayAsync("https://github.com/sunbird-tools/sunbird/releases/download/v0.8.1/sunbird-windows-x86_64.exe");
                if (!Convert.ToHexString(SHA256.HashData(bytes)).Equals("ca852811239398ff91bdd02105076edb3be3719849128ece50d85845be4653e7", StringComparison.OrdinalIgnoreCase))
                    throw new IOException("Sunbird の SHA-256 が一致しません。");
                var path = Path.Combine(Root, "sunbird-windows-x86_64.exe");
                File.WriteAllBytes(path, bytes);
                Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
            }
            MessageBox.Show("Sunbird で Discord を起動し直し、ユーザー設定 → Sunbird → Plugins で PlumeShift を有効にしてください。");
        }
        catch (Exception e) { MessageBox.Show(e.Message, "セットアップエラー"); }
    }
    void Import()
    {
        var stamp = Path.Combine(Root, "revision");
        if (revision == 0 && File.Exists(stamp)) long.TryParse(File.ReadAllText(stamp), out revision);
        foreach (var home in Homes)
        {
            var file = new FileInfo(Path.Combine(home, "storage", "plumeshift.json"));
            if (!file.Exists || file.Length >= 16384) continue;
            using var doc = JsonDocument.Parse(File.ReadAllBytes(file.FullName));
            var prefs = doc.RootElement.GetProperty("preferences");
            var next = prefs.GetProperty("revision").GetInt64();
            if (next <= revision) continue;
            var update = Features.ToDictionary(x => x.Id, x => prefs.GetProperty(x.Id switch { "switch" => "switching", "player" => "pinning", _ => x.Id }).GetBoolean());
            foreach (var (k,v) in update) toggles[k].IsChecked = flags[k] = v;
            Directory.CreateDirectory(Root);
            File.WriteAllText(config, JsonSerializer.Serialize(flags));
            File.WriteAllText(stamp, next.ToString());
            revision = next;
        }
    }
    static string ProfilesDir => Path.Combine(Root, "Profiles");
    void Populate()
    {
        profiles.DropDownItems.Clear();
        profiles.DropDownItems.Add("メインに戻る", null, (_,_) => Launch(0));
        int last = 0;
        if (Directory.Exists(ProfilesDir))
            foreach (var path in Directory.GetDirectories(ProfilesDir).Order())
                if (int.TryParse(Path.GetFileName(path), out var id) && id > 0)
                {
                    last = Math.Max(last,id);
                    profiles.DropDownItems.Add($"プロフィール {id}", null, (_,_) => Launch(id));
                }
        profiles.DropDownItems.Add("新しいプロフィールを追加…", null, (_,_) => Launch(last + 1));
    }
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr handle);
    static void Launch(int id)
    {
        try
        {
            var dir = Path.Combine(ProfilesDir, id.ToString());
            var pidFile = Path.Combine(dir, "instance");
            var active = new Dictionary<int, int>();
            if (Directory.Exists(ProfilesDir))
                foreach (var path in Directory.GetDirectories(ProfilesDir).Select(d => Path.Combine(d, "instance")).Where(File.Exists))
                    if (int.TryParse(File.ReadAllText(path), out var pid) && int.TryParse(Path.GetFileName(Path.GetDirectoryName(path)), out var n)) active[pid] = n;
            string? exe = null;
            foreach (var p in Process.GetProcesses())
            {
                using (p)
                {
                    if (p.ProcessName is not ("DiscordCanary" or "Discord" or "DiscordPTB" or "DiscordPhoenix" or "Discord Phoenix") || p.MainWindowHandle == 0) continue;
                    var path = p.MainModule?.FileName;
                    if (path == null || !Path.GetFileName(Path.GetDirectoryName(path))!.StartsWith("phoenix-", StringComparison.OrdinalIgnoreCase)) continue;
                    if (active.GetValueOrDefault(p.Id) == id) { SetForegroundWindow(p.MainWindowHandle); return; }
                    if (!active.ContainsKey(p.Id)) exe = path;
                }
            }
            if (exe == null || id == 0) throw new IOException("先にメインの Phoenix を起動してください。");
            var info = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe)! };
            info.ArgumentList.Add("--multi-instance");
            info.ArgumentList.Add("--no-tray");
            foreach (var key in new[] { "USERPROFILE", "HOME", "LOCALAPPDATA", "APPDATA", "LIBDISCORD_DATA_DIR" })
                info.Environment[key] = Directory.CreateDirectory(Path.Combine(dir, key == "HOME" ? "USERPROFILE" : key)).FullName;
            using var child = Process.Start(info) ?? throw new IOException("起動できませんでした。");
            File.WriteAllText(pidFile, child.Id.ToString());
        }
        catch (Exception e) { MessageBox.Show(e.Message, "プロフィール"); }
    }
}
