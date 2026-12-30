using System;
using System.IO;
using System.Runtime.Serialization.Json;
using System.Windows.Forms;
using Microsoft.Win32;

namespace WaterBuddy
{
    internal static class Storage
    {
        private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string RunValueName = "WaterBuddy";

        public static string DataDir
        {
            get
            {
                string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                return Path.Combine(appData, "WaterBuddy");
            }
        }

        public static string SettingsPath
        {
            get { return Path.Combine(DataDir, "pet_settings.json"); }
        }

        public static string WaterLogPath
        {
            get { return Path.Combine(DataDir, "pet_water_log.json"); }
        }

        public static bool SettingsFileExists()
        {
            return File.Exists(SettingsPath);
        }

        public static AppSettings LoadSettings()
        {
            try
            {
                if (!File.Exists(SettingsPath))
                {
                    return new AppSettings();
                }
                byte[] bytes = File.ReadAllBytes(SettingsPath);
                if (bytes.Length == 0)
                {
                    return new AppSettings();
                }
                using (MemoryStream ms = new MemoryStream(bytes))
                {
                    DataContractJsonSerializer serializer = new DataContractJsonSerializer(typeof(AppSettings));
                    AppSettings loaded = serializer.ReadObject(ms) as AppSettings;
                    if (loaded == null) return new AppSettings();
                    loaded.Sanitize();
                    return loaded;
                }
            }
            catch
            {
                return new AppSettings();
            }
        }

        public static void SaveSettings(AppSettings settings)
        {
            try
            {
                EnsureDir();
                using (MemoryStream ms = new MemoryStream())
                {
                    DataContractJsonSerializer serializer = new DataContractJsonSerializer(typeof(AppSettings));
                    serializer.WriteObject(ms, settings);
                    WriteAtomic(SettingsPath, ms.ToArray());
                }
            }
            catch
            {
            }
        }

        public static WaterLogData LoadWaterLog()
        {
            try
            {
                if (!File.Exists(WaterLogPath))
                {
                    return new WaterLogData();
                }
                byte[] bytes = File.ReadAllBytes(WaterLogPath);
                if (bytes.Length == 0)
                {
                    return new WaterLogData();
                }
                using (MemoryStream ms = new MemoryStream(bytes))
                {
                    DataContractJsonSerializer serializer = new DataContractJsonSerializer(typeof(WaterLogData));
                    WaterLogData data = serializer.ReadObject(ms) as WaterLogData;
                    if (data == null || data.Days == null) return new WaterLogData();
                    return data;
                }
            }
            catch
            {
                return new WaterLogData();
            }
        }

        public static void SaveWaterLog(WaterLogData data)
        {
            try
            {
                EnsureDir();
                using (MemoryStream ms = new MemoryStream())
                {
                    DataContractJsonSerializer serializer = new DataContractJsonSerializer(typeof(WaterLogData));
                    serializer.WriteObject(ms, data);
                    WriteAtomic(WaterLogPath, ms.ToArray());
                }
            }
            catch
            {
            }
        }

        public static bool SetAutoStart(bool enabled)
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(RunKeyPath, true))
                {
                    if (key == null) return false;
                    if (enabled)
                    {
                        string cmd = "\"" + Application.ExecutablePath + "\" --minimized";
                        key.SetValue(RunValueName, cmd, RegistryValueKind.String);
                    }
                    else
                    {
                        key.DeleteValue(RunValueName, false);
                    }
                    return true;
                }
            }
            catch
            {
                return false;
            }
        }

        private static void EnsureDir()
        {
            string dir = DataDir;
            if (!Directory.Exists(dir))
            {
                Directory.CreateDirectory(dir);
            }
        }

        private static void WriteAtomic(string targetPath, byte[] bytes)
        {
            string tmpPath = targetPath + ".tmp";
            File.WriteAllBytes(tmpPath, bytes);
            if (File.Exists(targetPath))
            {
                try
                {
                    File.Replace(tmpPath, targetPath, null);
                    return;
                }
                catch
                {
                    File.Delete(targetPath);
                }
            }
            File.Move(tmpPath, targetPath);
        }
    }
}
