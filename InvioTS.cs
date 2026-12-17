// InvioTS: avvia "Invio Tessera Sanitaria" (server-730.ps1) dalla stessa cartella.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("InvioTS")]
[assembly: AssemblyDescription("Invio delle spese sanitarie al Sistema TS - strumento indipendente, non ufficiale")]
[assembly: AssemblyProduct("InvioTS")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class InvioTS
{
    [STAThread]
    static int Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "server-730.ps1");
        string[] servono = { script, Path.Combine(dir, "Invio Tessera Sanitaria.html"), Path.Combine(dir, "SanitelCF.cer") };
        foreach (string f in servono)
        {
            if (!File.Exists(f))
            {
                MessageBox.Show("Manca il file:\n" + f + "\n\nInvioTS.exe deve stare nella stessa cartella degli altri file del programma.",
                    "InvioTS", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(ps)) ps = "powershell.exe";
        var psi = new ProcessStartInfo(ps, "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"");
        psi.WorkingDirectory = dir;
        psi.UseShellExecute = true;
        psi.WindowStyle = ProcessWindowStyle.Minimized;
        try { Process.Start(psi); }
        catch (Exception e)
        {
            MessageBox.Show("Non riesco ad avviare PowerShell:\n" + e.Message, "InvioTS", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        return 0;
    }
}
