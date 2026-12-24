// Easy Downloader - locked / offline launcher.
// The program's code is kept compressed inside this EXE and is run straight from memory:
// nothing is written to disk as a script. No tie to any GitHub release (no self-update).
// The helper tools (yt-dlp, ffmpeg, aria2, deno) are still downloaded and updated normally.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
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
    [STAThread]
    static void Main()
    {
        try
        {
            // the program's code, decompressed into memory only
            Assembly asm = Assembly.GetExecutingAssembly();
            byte[] script;
            using (Stream s = asm.GetManifestResourceStream("app"))
            using (GZipStream gz = new GZipStream(s, CompressionMode.Decompress))
            using (MemoryStream ms = new MemoryStream())
            {
                gz.CopyTo(ms);
                script = ms.ToArray();
            }

            // where settings, the queue and the downloaded tools live
            string dataDir = Environment.GetEnvironmentVariable("EDL_DATA_OVERRIDE");
            if (string.IsNullOrEmpty(dataDir))
                dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Easy Downloader");
            Directory.CreateDirectory(dataDir);

            // a tiny bootstrap reads the code from the pipe and runs it; the code itself never touches the disk
            string boot = "$i=New-Object IO.StreamReader([Console]::OpenStandardInput(),(New-Object Text.UTF8Encoding $false)); . ([ScriptBlock]::Create($i.ReadToEnd()))";
            string enc = Convert.ToBase64String(Encoding.Unicode.GetBytes(boot));

            ProcessStartInfo psi = new ProcessStartInfo(
                Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -EncodedCommand " + enc);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardInput = true;
            psi.WorkingDirectory = dataDir;
            psi.EnvironmentVariables["EDL_LOCKED"] = "1";
            psi.EnvironmentVariables["EDL_DATA"] = dataDir;
            // no EASYDL_EXE: this build never checks for or installs a new version of itself

            Process p = Process.Start(psi);
            Stream stdin = p.StandardInput.BaseStream;
            stdin.Write(script, 0, script.Length);
            stdin.Flush();
            stdin.Close();
        }
        catch (Exception e)
        {
            MessageBox.Show("حصلت مشكلة في تشغيل البرنامج:\n" + e.Message, "Easy Downloader",
                MessageBoxButtons.OK, MessageBoxIcon.Error,
                MessageBoxDefaultButton.Button1, MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign);
        }
    }
}
