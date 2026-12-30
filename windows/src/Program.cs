using System;
using System.Threading;
using System.Windows.Forms;

namespace WaterBuddy
{
    internal static class Program
    {
        public static readonly uint WM_SHOW_EXISTING =
            NativeMethods.RegisterWindowMessage("WaterBuddy_DesktopPet_ShowExisting_Msg");

        [STAThread]
        private static void Main(string[] args)
        {
            AppLaunchOptions options = ParseArgs(args);

            bool createdNew;
            using (Mutex mutex = new Mutex(true, @"Local\WaterBuddy_DesktopPet_SingleInstance", out createdNew))
            {
                if (!createdNew)
                {
                    NativeMethods.PostMessage((IntPtr)NativeMethods.HWND_BROADCAST, WM_SHOW_EXISTING, IntPtr.Zero, IntPtr.Zero);
                    return;
                }

                NativeMethods.EnableDpiAwareness();
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);

                using (KittenAppContext context = new KittenAppContext(options))
                {
                    Application.Run(context);
                }

                GC.KeepAlive(mutex);
            }
        }

        private static AppLaunchOptions ParseArgs(string[] args)
        {
            AppLaunchOptions opts = new AppLaunchOptions();
            if (args == null) return opts;
            for (int i = 0; i < args.Length; i++)
            {
                string raw = args[i] == null ? "" : args[i].Trim();
                string a = raw.ToLowerInvariant();
                if (a == "--debug" || a == "-debug")
                {
                    opts.DebugMode = true;
                }
                else if (a == "--no-autostart")
                {
                    opts.NoAutoStart = true;
                }
                else if (a == "--minimized" || a == "-minimized" || a == "--silent")
                {
                    opts.StartMinimized = true;
                }
                else if (a == "--dashboard" || a == "--open-dashboard")
                {
                    opts.OpenDashboardOnStart = true;
                }
                else if (a == "--settings" || a == "--tab=settings")
                {
                    opts.OpenDashboardOnStart = true;
                    opts.OpenDashboardTab = 1;
                }
                else if (a.StartsWith("--preview="))
                {
                    opts.PreviewState = raw.Substring("--preview=".Length);
                }
                else if (a.StartsWith("--style="))
                {
                    opts.OverrideStyle = raw.Substring("--style=".Length);
                }
                else if (a.StartsWith("--breed="))
                {
                    opts.OverrideBreed = raw.Substring("--breed=".Length);
                }
            }
            return opts;
        }
    }
}
