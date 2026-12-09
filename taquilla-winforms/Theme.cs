using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace MHplayTaquilla
{
    public static class Theme
    {
        // Paleta oficial MHplay (Oscuro Obsidiana + Verde Esmeralda)
        public static readonly Color BgCanvas = Color.FromArgb(9, 16, 23);       // #091017
        public static readonly Color BgSurface = Color.FromArgb(16, 24, 33);     // #101821
        public static readonly Color BgCard = Color.FromArgb(22, 33, 44);        // #16212C
        public static readonly Color BgInput = Color.FromArgb(11, 19, 27);       // #0B131B
        public static readonly Color BgTabBar = Color.FromArgb(20, 30, 40);      // #141E28
        public static readonly Color BgActiveTab = Color.FromArgb(40, 54, 69);   // #283645
        public static readonly Color BorderSubtle = Color.FromArgb(38, 52, 66);

        public static readonly Color Emerald = Color.FromArgb(16, 185, 129);     // #10B981
        public static readonly Color EmeraldDark = Color.FromArgb(5, 150, 105);  // #059669
        public static readonly Color EmeraldBg = Color.FromArgb(14, 58, 49);
        public static readonly Color EmeraldText = Color.FromArgb(110, 231, 183);

        public static readonly Color AmberText = Color.FromArgb(252, 211, 77);
        public static readonly Color RoseText = Color.FromArgb(251, 113, 133);
        public static readonly Color RoseBg = Color.FromArgb(66, 24, 34);

        public static readonly Color RouletteGreen = Color.FromArgb(4, 120, 87);
        public static readonly Color RouletteRed = Color.FromArgb(185, 28, 28);
        public static readonly Color RouletteBlack = Color.FromArgb(29, 34, 48);
        public static readonly Color BlueAction = Color.FromArgb(29, 99, 184);
        public static readonly Color IndigoAccent = Color.FromArgb(99, 102, 241);

        public static readonly Color TextPrimary = Color.FromArgb(241, 245, 249);
        public static readonly Color TextSecondary = Color.FromArgb(176, 190, 206);
        public static readonly Color TextMuted = Color.FromArgb(130, 148, 168);

        // Tipografia comoda (+2 peldanos respecto al estandar de Windows Forms)
        public static readonly Font FontTitle = new Font("Segoe UI", 14f, FontStyle.Bold);
        public static readonly Font FontHeading = new Font("Segoe UI", 11.5f, FontStyle.Bold);
        public static readonly Font FontBody = new Font("Segoe UI", 10.5f, FontStyle.Regular);
        public static readonly Font FontBodyBold = new Font("Segoe UI", 10.5f, FontStyle.Bold);
        public static readonly Font FontSmall = new Font("Segoe UI", 9.5f, FontStyle.Regular);
        public static readonly Font FontMono = new Font("Consolas", 11f, FontStyle.Regular);
        public static readonly Font FontMonoBold = new Font("Consolas", 11.5f, FontStyle.Bold);
        public static readonly Font FontBigTotal = new Font("Consolas", 16f, FontStyle.Bold);

        private static Image _cachedLogo;
        private static Image _cachedUpdateIcon;
        private static Icon _cachedAppIcon;

        public static Icon LoadAppIcon()
        {
            if (_cachedAppIcon != null) return _cachedAppIcon;

            try
            {
                Icon assoc = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (assoc != null)
                {
                    _cachedAppIcon = assoc;
                    return _cachedAppIcon;
                }
            }
            catch { }

            try
            {
                var asm = Assembly.GetExecutingAssembly();
                using (var stream = asm.GetManifestResourceStream("MHplayTaquilla.app.ico"))
                {
                    if (stream != null)
                    {
                        _cachedAppIcon = new Icon(stream);
                        return _cachedAppIcon;
                    }
                }
            }
            catch { }

            return null;
        }

        public static Image LoadLogo()
        {
            if (_cachedLogo != null) return _cachedLogo;

            try
            {
                var asm = Assembly.GetExecutingAssembly();
                using (var stream = asm.GetManifestResourceStream("MHplayTaquilla.logo.png"))
                {
                    if (stream != null)
                    {
                        _cachedLogo = Image.FromStream(stream);
                        return _cachedLogo;
                    }
                }
            }
            catch { }

            try
            {
                string localFile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "logo.png");
                if (File.Exists(localFile))
                {
                    _cachedLogo = Image.FromFile(localFile);
                    return _cachedLogo;
                }
            }
            catch { }

            return null;
        }

        public static Image LoadUpdateIcon()
        {
            if (_cachedUpdateIcon != null) return _cachedUpdateIcon;

            try
            {
                var asm = Assembly.GetExecutingAssembly();
                using (var stream = asm.GetManifestResourceStream("MHplayTaquilla.update_icon.png"))
                {
                    if (stream != null)
                    {
                        _cachedUpdateIcon = Image.FromStream(stream);
                        return _cachedUpdateIcon;
                    }
                }
            }
            catch { }

            try
            {
                string localFile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "update_icon.png");
                if (File.Exists(localFile))
                {
                    _cachedUpdateIcon = Image.FromFile(localFile);
                    return _cachedUpdateIcon;
                }
            }
            catch { }

            return null;
        }

        private static readonly object _animalImgLock = new object();
        private static readonly Dictionary<string, Image> _animalImgCache = new Dictionary<string, Image>(StringComparer.Ordinal);
        private static readonly HashSet<string> _animalImgFailed = new HashSet<string>(StringComparer.Ordinal);
        private static readonly Dictionary<string, List<Control>> _animalImgPending = new Dictionary<string, List<Control>>(StringComparer.Ordinal);

        private static string GetAnimalCacheFilePath(string url)
        {
            string baseDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "MHplay",
                "animal-cache"
            );
            using (var sha = SHA256.Create())
            {
                byte[] hash = sha.ComputeHash(Encoding.UTF8.GetBytes(url));
                var sb = new StringBuilder(hash.Length * 2);
                for (int i = 0; i < hash.Length; i++)
                {
                    sb.Append(hash[i].ToString("x2"));
                }
                return Path.Combine(baseDir, sb.ToString() + ".img");
            }
        }

        private static Image DecodeImageBytesSafe(byte[] bytes)
        {
            if (bytes == null || bytes.Length == 0) return null;
            using (var ms = new MemoryStream(bytes))
            using (var src = Image.FromStream(ms))
            {
                return new Bitmap(src);
            }
        }

        public static Image GetCachedAnimalImage(string imageUrl)
        {
            if (string.IsNullOrWhiteSpace(imageUrl)) return null;
            string key = imageUrl.Trim();

            lock (_animalImgLock)
            {
                Image cached;
                if (_animalImgCache.TryGetValue(key, out cached)) return cached;
                if (_animalImgFailed.Contains(key)) return null;
            }

            if (key.StartsWith("data:image/", StringComparison.OrdinalIgnoreCase))
            {
                try
                {
                    int commaIdx = key.IndexOf(',');
                    if (commaIdx > 0 && commaIdx + 1 < key.Length)
                    {
                        string b64 = key.Substring(commaIdx + 1).Trim();
                        byte[] bytes = Convert.FromBase64String(b64);
                        Image bmp = DecodeImageBytesSafe(bytes);
                        if (bmp != null)
                        {
                            lock (_animalImgLock)
                            {
                                if (!_animalImgCache.ContainsKey(key)) _animalImgCache[key] = bmp;
                                else bmp.Dispose();
                                return _animalImgCache[key];
                            }
                        }
                    }
                }
                catch { }

                lock (_animalImgLock) { _animalImgFailed.Add(key); }
                return null;
            }

            if (key.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                key.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                try
                {
                    string cacheFile = GetAnimalCacheFilePath(key);
                    if (File.Exists(cacheFile))
                    {
                        byte[] bytes = File.ReadAllBytes(cacheFile);
                        Image bmp = DecodeImageBytesSafe(bytes);
                        if (bmp != null)
                        {
                            lock (_animalImgLock)
                            {
                                if (!_animalImgCache.ContainsKey(key)) _animalImgCache[key] = bmp;
                                else bmp.Dispose();
                                return _animalImgCache[key];
                            }
                        }
                    }
                }
                catch { }
            }

            return null;
        }

        public static void RequestAnimalImageAsync(string imageUrl, Control controlToInvalidate)
        {
            if (string.IsNullOrWhiteSpace(imageUrl)) return;
            string key = imageUrl.Trim();
            if (!key.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
                !key.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                return;
            }

            bool startWorker = false;
            lock (_animalImgLock)
            {
                if (_animalImgCache.ContainsKey(key) || _animalImgFailed.Contains(key)) return;
                List<Control> waiters;
                if (_animalImgPending.TryGetValue(key, out waiters))
                {
                    if (controlToInvalidate != null && !waiters.Contains(controlToInvalidate))
                    {
                        waiters.Add(controlToInvalidate);
                    }
                    return;
                }
                waiters = new List<Control>();
                if (controlToInvalidate != null) waiters.Add(controlToInvalidate);
                _animalImgPending[key] = waiters;
                startWorker = true;
            }

            if (!startWorker) return;

            ThreadPool.QueueUserWorkItem(delegate
            {
                Image loaded = null;
                try
                {
                    try
                    {
                        ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
                    }
                    catch { }

                    using (var wc = new WebClient())
                    {
                        wc.Headers.Add("User-Agent", "MHplay-Taquilla/1.0");
                        byte[] bytes = wc.DownloadData(key);
                        if (bytes != null && bytes.Length > 0 && bytes.Length <= 5 * 1024 * 1024)
                        {
                            loaded = DecodeImageBytesSafe(bytes);
                            if (loaded != null)
                            {
                                try
                                {
                                    string cacheFile = GetAnimalCacheFilePath(key);
                                    string dir = Path.GetDirectoryName(cacheFile);
                                    if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                                    {
                                        Directory.CreateDirectory(dir);
                                    }
                                    File.WriteAllBytes(cacheFile, bytes);
                                }
                                catch { }
                            }
                        }
                    }
                }
                catch
                {
                    loaded = null;
                }

                List<Control> callbacks = null;
                lock (_animalImgLock)
                {
                    _animalImgPending.TryGetValue(key, out callbacks);
                    _animalImgPending.Remove(key);
                    if (loaded != null)
                    {
                        if (!_animalImgCache.ContainsKey(key)) _animalImgCache[key] = loaded;
                        else loaded.Dispose();
                    }
                    else
                    {
                        _animalImgFailed.Add(key);
                    }
                }

                if (loaded != null && callbacks != null)
                {
                    for (int i = 0; i < callbacks.Count; i++)
                    {
                        Control ctl = callbacks[i];
                        if (ctl != null && !ctl.IsDisposed && ctl.IsHandleCreated)
                        {
                            try
                            {
                                Control capturedCtl = ctl;
                                capturedCtl.BeginInvoke((MethodInvoker)delegate
                                {
                                    if (!capturedCtl.IsDisposed) capturedCtl.Invalidate();
                                });
                            }
                            catch { }
                        }
                    }
                }
            });
        }

        public static Button CreatePrimaryButton(string text, int height = 38)
        {
            var btn = new Button
            {
                Text = text,
                Height = height,
                FlatStyle = FlatStyle.Flat,
                BackColor = Emerald,
                ForeColor = Color.White,
                Font = FontBodyBold,
                Cursor = Cursors.Hand
            };
            btn.FlatAppearance.BorderColor = EmeraldText;
            btn.FlatAppearance.BorderSize = 1;
            btn.FlatAppearance.MouseOverBackColor = EmeraldDark;
            return btn;
        }

        public static Button CreateSecondaryButton(string text, int height = 34)
        {
            var btn = new Button
            {
                Text = text,
                Height = height,
                FlatStyle = FlatStyle.Flat,
                BackColor = BgCard,
                ForeColor = TextPrimary,
                Font = FontSmall,
                Cursor = Cursors.Hand
            };
            btn.FlatAppearance.BorderColor = BorderSubtle;
            btn.FlatAppearance.BorderSize = 1;
            btn.FlatAppearance.MouseOverBackColor = BgActiveTab;
            return btn;
        }

        public static Button CreateDangerButton(string text, int height = 34)
        {
            var btn = new Button
            {
                Text = text,
                Height = height,
                FlatStyle = FlatStyle.Flat,
                BackColor = RoseBg,
                ForeColor = RoseText,
                Font = FontSmall,
                Cursor = Cursors.Hand
            };
            btn.FlatAppearance.BorderColor = RoseText;
            btn.FlatAppearance.BorderSize = 1;
            return btn;
        }

        public static TextBox CreateTextBox(bool mono = false)
        {
            return new TextBox
            {
                BackColor = BgInput,
                ForeColor = TextPrimary,
                BorderStyle = BorderStyle.FixedSingle,
                Font = mono ? FontMono : FontBody
            };
        }

        public static void StyleDataGrid(DataGridView grid)
        {
            grid.BackgroundColor = BgSurface;
            grid.BorderStyle = BorderStyle.FixedSingle;
            grid.GridColor = BorderSubtle;
            grid.EnableHeadersVisualStyles = false;
            grid.ColumnHeadersBorderStyle = DataGridViewHeaderBorderStyle.Single;
            grid.ColumnHeadersDefaultCellStyle.BackColor = BgCard;
            grid.ColumnHeadersDefaultCellStyle.ForeColor = TextSecondary;
            grid.ColumnHeadersDefaultCellStyle.Font = FontBodyBold;
            grid.ColumnHeadersHeight = 36;
            grid.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;

            grid.DefaultCellStyle.BackColor = BgSurface;
            grid.DefaultCellStyle.ForeColor = TextPrimary;
            grid.DefaultCellStyle.SelectionBackColor = EmeraldBg;
            grid.DefaultCellStyle.SelectionForeColor = Color.White;
            grid.DefaultCellStyle.Font = FontSmall;
            grid.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(19, 29, 39);
            grid.RowHeadersVisible = false;
            grid.RowTemplate.Height = 34;
            grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            grid.MultiSelect = false;
            grid.ReadOnly = true;
            grid.AllowUserToAddRows = false;
            grid.AllowUserToDeleteRows = false;
            grid.AllowUserToResizeRows = false;
            grid.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        }
    }
}
