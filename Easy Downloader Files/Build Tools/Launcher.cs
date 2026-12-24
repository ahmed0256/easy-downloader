// Easy Downloader launcher.
// - Built without payload: runs "Easy Downloader Files\Easy Downloader.ps1" next to the exe.
// - Built with payload (single-file version): unpacks the program to %LOCALAPPDATA%\Easy Downloader
//   (only on first run or after a new build) and runs it from there.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Easy Downloader")]
[assembly: AssemblyProduct("Easy Downloader")]
[assembly: AssemblyDescription("Easy Downloader")]
[assembly: AssemblyCompany("Eng. Ahmed Abdelaal [Aba Ayoub]")]
[assembly: AssemblyCopyright("Eng. Ahmed Abdelaal [Aba Ayoub]")]
[assembly: AssemblyVersion("%VERSION%.0")]
[assembly: AssemblyFileVersion("%VERSION%.0")]

static class Launcher
{
    const string Build = "%BUILD%";
    const string Script = "Easy Downloader.ps1";
    const string Payload = "payload/";

    [STAThread]
    static void Main()
    {
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string[] names = asm.GetManifestResourceNames();
            string exeDir = AppDomain.CurrentDomain.BaseDirectory;
            string appDir;
            string self = "";       // the program updates itself only when it came as one file
            if (Array.Exists(names, n => n.StartsWith(Payload)))
            {
                appDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Easy Downloader");
                Unpack(asm, names, appDir);
                self = Application.ExecutablePath;
            }
            else
            {
                appDir = Path.Combine(exeDir, "Easy Downloader Files");
                if (!File.Exists(Path.Combine(appDir, Script))) appDir = exeDir;
            }

            string script = Path.Combine(appDir, Script);
            if (!File.Exists(script))
            {
                Msg("ملفات البرنامج مش موجودة.\nلازم فولدر «Easy Downloader Files» يكون جنب الملف ده.");
                return;
            }
            ProcessStartInfo psi = new ProcessStartInfo(
                Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"");
            psi.UseShellExecute = false;
            psi.EnvironmentVariables["EASYDL_EXE"] = self;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = appDir;
            Process.Start(psi);
        }
        catch (Exception e)
        {
            Msg("حصلت مشكلة في تشغيل البرنامج:\n" + e.Message);
        }
    }

    // Resource names look like "payload/always/<path>" (replaced by every new build)
    // or "payload/once/<path>" (written only if missing, e.g. yt-dlp.exe which updates itself).
    static void Unpack(Assembly asm, string[] names, string dir)
    {
        Directory.CreateDirectory(dir);
        string stampFile = Path.Combine(dir, "build.txt");
        // the stamp is the build time: an older copy of the EXE must not bring an older program back
        bool fresh = !File.Exists(stampFile) || string.CompareOrdinal(Build, File.ReadAllText(stampFile).Trim()) > 0;
        bool allOk = true;
        Form splash = null;
        try
        {
            foreach (string name in names)
            {
                if (!name.StartsWith(Payload)) continue;
                string rest = name.Substring(Payload.Length);
                int i = rest.IndexOf('/');
                string mode = rest.Substring(0, i);
                string target = Path.Combine(dir, rest.Substring(i + 1).Replace('/', '\\'));
                bool exists = File.Exists(target);
                if (exists && (mode == "once" || !fresh)) continue;
                if (splash == null) splash = ShowSplash();
                try
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    string tmp = target + ".new";
                    using (Stream s = asm.GetManifestResourceStream(name))
                    using (GZipStream gz = new GZipStream(s, CompressionMode.Decompress))
                    using (FileStream f = File.Create(tmp)) gz.CopyTo(f);
                    if (exists) File.Delete(target);
                    File.Move(tmp, target);
                }
                catch (IOException) { allOk = false; }          // file in use (program already open)
                catch (UnauthorizedAccessException) { allOk = false; }
                Application.DoEvents();
            }
            if (allOk) File.WriteAllText(stampFile, Build);
        }
        finally
        {
            if (splash != null) splash.Close();
        }
    }

    static Form ShowSplash()
    {
        Form f = new Form();
        f.Text = "Easy Downloader";
        f.FormBorderStyle = FormBorderStyle.None;
        f.StartPosition = FormStartPosition.CenterScreen;
        f.Size = new Size(380, 120);
        f.BackColor = Color.FromArgb(22, 25, 33);
        f.TopMost = true;
        try { f.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        Label l = new Label();
        l.Dock = DockStyle.Fill;
        l.TextAlign = ContentAlignment.MiddleCenter;
        l.ForeColor = Color.White;
        l.Font = new Font("Segoe UI", 12f);
        l.RightToLeft = RightToLeft.Yes;
        l.Text = "Easy Downloader\nجاري تجهيز البرنامج... ثواني بس";
        f.Controls.Add(l);
        f.Show();
        Application.DoEvents();
        return f;
    }

    static void Msg(string text)
    {
        MessageBox.Show(text, "Easy Downloader", MessageBoxButtons.OK, MessageBoxIcon.Error,
            MessageBoxDefaultButton.Button1, MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign);
    }
}
