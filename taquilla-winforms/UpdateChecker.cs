using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace MHplayTaquilla
{
    public class UpdateCheckResult
    {
        public bool SourceConfigured { get; set; }
        public bool HasUpdate { get; set; }
        public string CurrentVersion { get; set; }
        public string LatestVersion { get; set; }
        public string InstallerUrl { get; set; }
        public string Notes { get; set; }
        public string ErrorMessage { get; set; }
    }

    public static class UpdateChecker
    {
        public static string ResolveManifestUrl(LocalConfig config)
        {
            if (config != null && !string.IsNullOrWhiteSpace(config.UpdateUrl))
            {
                return config.UpdateUrl.Trim();
            }
            if (!string.IsNullOrWhiteSpace(BuildInfo.DefaultUpdateManifestUrl))
            {
                return BuildInfo.DefaultUpdateManifestUrl.Trim();
            }
            return "";
        }

        private static Version SafeParseVersion(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return new Version(1, 0, 0, 0);
            string clean = raw.Trim();
            if (clean.StartsWith("v", StringComparison.OrdinalIgnoreCase))
            {
                clean = clean.Substring(1).Trim();
            }
            Version v;
            if (Version.TryParse(clean, out v))
            {
                return v;
            }
            return new Version(1, 0, 0, 0);
        }

        private static string AddCacheBuster(string url)
        {
            if (string.IsNullOrWhiteSpace(url)) return "";
            string sep = url.Contains("?") ? "&" : "?";
            return url + sep + "t=" + DateTime.UtcNow.Ticks.ToString();
        }

        private static string GetStr(Dictionary<string, object> dict, string key)
        {
            if (dict == null || !dict.ContainsKey(key) || dict[key] == null) return "";
            return dict[key].ToString().Trim();
        }

        private static string UpdateThrottlePath
        {
            get { return Path.Combine(LocalConfig.PersistentAppDir, "last_update_check.txt"); }
        }

        private static bool ShouldSkipSilentCheck()
        {
            try
            {
                if (!File.Exists(UpdateThrottlePath)) return false;
                string raw = (File.ReadAllText(UpdateThrottlePath, Encoding.UTF8) ?? "").Trim();
                long ticks;
                if (long.TryParse(raw, out ticks))
                {
                    DateTime lastUtc = new DateTime(ticks, DateTimeKind.Utc);
                    if ((DateTime.UtcNow - lastUtc).TotalHours < 6)
                    {
                        return true;
                    }
                }
            }
            catch
            {
                // Ignore throttle read errors
            }
            return false;
        }

        private static void RecordUpdateCheck()
        {
            try
            {
                string dir = Path.GetDirectoryName(UpdateThrottlePath);
                if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                File.WriteAllText(UpdateThrottlePath, DateTime.UtcNow.Ticks.ToString(), Encoding.UTF8);
            }
            catch
            {
                // Ignore throttle write errors
            }
        }

        public static Task<UpdateCheckResult> CheckForUpdateAsync(LocalConfig config, bool silent = false)
        {
            return Task.Factory.StartNew<UpdateCheckResult>(delegate
            {
                var result = new UpdateCheckResult
                {
                    CurrentVersion = BuildInfo.AppVersion,
                    LatestVersion = BuildInfo.AppVersion,
                    HasUpdate = false,
                    SourceConfigured = false
                };

                string manifestUrl = ResolveManifestUrl(config);
                if (string.IsNullOrWhiteSpace(manifestUrl))
                {
                    result.ErrorMessage = "No hay URL de actualizaciones configurada en esta compilacion local.";
                    return result;
                }

                result.SourceConfigured = true;
                if (silent && ShouldSkipSilentCheck())
                {
                    return result;
                }
                try
                {
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(AddCacheBuster(manifestUrl));
                    req.Method = "GET";
                    req.Accept = "application/json";
                    req.Timeout = 10000;
                    req.ReadWriteTimeout = 10000;
                    req.AllowAutoRedirect = true;
                    req.UserAgent = "MHplay-Taquilla-Updater/2.0";

                    using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                    using (Stream stream = resp.GetResponseStream())
                    using (StreamReader reader = new StreamReader(stream, Encoding.UTF8))
                    {
                        string json = (reader.ReadToEnd() ?? "").Trim();
                        var ser = new JavaScriptSerializer();
                        var dict = ser.Deserialize<Dictionary<string, object>>(json);

                        string latest = GetStr(dict, "version");
                        string installerUrl = GetStr(dict, "installerUrl");
                        string notes = GetStr(dict, "notes");

                        if (string.IsNullOrWhiteSpace(installerUrl))
                        {
                            installerUrl = BuildInfo.DefaultInstallerUrl;
                        }

                        if (string.IsNullOrWhiteSpace(latest))
                        {
                            result.ErrorMessage = "El manifiesto de actualizacion no especifica numero de version.";
                            return result;
                        }

                        result.LatestVersion = latest;
                        result.InstallerUrl = installerUrl;
                        result.Notes = notes;

                        Version vCurr = SafeParseVersion(BuildInfo.AppVersion);
                        Version vRemote = SafeParseVersion(latest);
                        result.HasUpdate = vRemote > vCurr && !string.IsNullOrWhiteSpace(installerUrl);
                        RecordUpdateCheck();
                        return result;
                    }
                }
                catch (Exception ex)
                {
                    result.ErrorMessage = ex.Message;
                    return result;
                }
            });
        }

        public static Task<string> DownloadInstallerAsync(UpdateCheckResult update)
        {
            return Task.Factory.StartNew<string>(delegate
            {
                if (update == null || string.IsNullOrWhiteSpace(update.InstallerUrl))
                {
                    throw new Exception("URL del instalador no disponible.");
                }

                string safeVer = (update.LatestVersion ?? "latest").Replace(" ", "_").Replace("/", "_");
                string targetPath = Path.Combine(Path.GetTempPath(), "MHplay-Taquilla-Setup-" + safeVer + ".exe");
                if (File.Exists(targetPath))
                {
                    try { File.Delete(targetPath); } catch { }
                }

                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(AddCacheBuster(update.InstallerUrl));
                req.Method = "GET";
                req.Timeout = 60000;
                req.ReadWriteTimeout = 60000;
                req.AllowAutoRedirect = true;
                req.UserAgent = "MHplay-Taquilla-Updater/2.0";

                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                using (Stream inStream = resp.GetResponseStream())
                using (FileStream outStream = new FileStream(targetPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    byte[] buffer = new byte[16384];
                    int read;
                    while ((read = inStream.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        outStream.Write(buffer, 0, read);
                    }
                }

                var fi = new FileInfo(targetPath);
                if (!fi.Exists || fi.Length < 102400)
                {
                    throw new Exception("El archivo descargado esta incompleto o dañado.");
                }

                byte[] magic = new byte[2];
                using (FileStream fs = new FileStream(targetPath, FileMode.Open, FileAccess.Read, FileShare.Read))
                {
                    fs.Read(magic, 0, 2);
                }
                if (magic[0] != 0x4D || magic[1] != 0x5A)
                {
                    throw new Exception("El archivo descargado no es un instalador .exe valido de Windows.");
                }

                return targetPath;
            });
        }

        public static void LaunchSilentInstaller(string installerPath)
        {
            if (string.IsNullOrWhiteSpace(installerPath) || !File.Exists(installerPath))
            {
                throw new Exception("No se encontro el instalador descargado.");
            }

            var psi = new ProcessStartInfo
            {
                FileName = installerPath,
                Arguments = "/SP- /SILENT /CLOSEAPPLICATIONS /NORESTART",
                UseShellExecute = true
            };
            Process.Start(psi);
        }
    }
}
