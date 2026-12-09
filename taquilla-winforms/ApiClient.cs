using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace MHplayTaquilla
{
    public class ApiClient
    {
        private readonly JavaScriptSerializer _json;
        private string _configuredUrl;
        private string _baseUrl;
        private string _supabaseApiKey;
        private string _authToken;
        private string _deviceId;

        private sealed class CacheEntry
        {
            public object Value;
            public DateTime ExpiresUtc;
        }

        private readonly Dictionary<string, CacheEntry> _cache = new Dictionary<string, CacheEntry>();
        private readonly object _cacheLock = new object();
        private DateTime _staticConfigResolvedUtc = DateTime.MinValue;

        public ApiClient(string baseUrl, string supabaseApiKey = null, string deviceId = null)
        {
            _json = new JavaScriptSerializer();
            _json.MaxJsonLength = int.MaxValue;
            _supabaseApiKey = string.IsNullOrWhiteSpace(supabaseApiKey)
                ? LocalConfig.DefaultSupabaseKey
                : supabaseApiKey.Trim();
            _deviceId = (deviceId ?? "").Trim();
            SetBaseUrl(baseUrl);
        }

        public string BaseUrl
        {
            get { return _baseUrl; }
        }

        public string ConfiguredBaseUrl
        {
            get { return string.IsNullOrEmpty(_configuredUrl) ? _baseUrl : _configuredUrl; }
        }

        private bool IsSupabaseMode
        {
            get
            {
                return _baseUrl.IndexOf("supabase.co", StringComparison.OrdinalIgnoreCase) >= 0 ||
                       _baseUrl.IndexOf("supabase.in", StringComparison.OrdinalIgnoreCase) >= 0;
            }
        }

        public void SetBaseUrl(string url)
        {
            string clean = (url ?? "").Trim().TrimEnd('/');
            if (string.IsNullOrEmpty(clean))
            {
                clean = LocalConfig.DefaultSupabaseUrl;
            }
            if (!clean.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
                !clean.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                clean = "https://" + clean;
            }

            try
            {
                Uri parsed;
                if (Uri.TryCreate(clean, UriKind.Absolute, out parsed))
                {
                    clean = parsed.GetLeftPart(UriPartial.Authority).TrimEnd('/');
                }
            }
            catch
            {
                // Keep sanitized string if Uri parsing fails
            }

            _configuredUrl = clean;
            _baseUrl = clean;
            _staticConfigResolvedUtc = DateTime.MinValue;
            ClearCache();
        }

        public void ClearToken()
        {
            _authToken = null;
            ClearCache();
        }

        public void ClearCache()
        {
            lock (_cacheLock)
            {
                _cache.Clear();
            }
        }

        private bool TryGetCached<T>(string key, out T value)
        {
            string scopedKey = (_authToken ?? "anon") + "::" + key;
            lock (_cacheLock)
            {
                CacheEntry entry;
                if (_cache.TryGetValue(scopedKey, out entry) && entry != null && DateTime.UtcNow < entry.ExpiresUtc)
                {
                    if (entry.Value is T)
                    {
                        value = (T)entry.Value;
                        return true;
                    }
                }
            }
            value = default(T);
            return false;
        }

        private void SetCached(string key, object value, int ttlSeconds)
        {
            if (value == null || ttlSeconds <= 0) return;
            string scopedKey = (_authToken ?? "anon") + "::" + key;
            lock (_cacheLock)
            {
                _cache[scopedKey] = new CacheEntry
                {
                    Value = value,
                    ExpiresUtc = DateTime.UtcNow.AddSeconds(ttlSeconds)
                };
            }
        }

        public static void ClampDateRangeMax7Days(string rawFrom, string rawTo, out string clampedFrom, out string clampedTo)
        {
            DateTime today = DateTime.UtcNow.AddHours(-4).Date;
            DateTime toDt;
            if (string.IsNullOrWhiteSpace(rawTo) ||
                !DateTime.TryParseExact(rawTo.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out toDt))
            {
                toDt = today;
            }
            DateTime fromDt;
            if (string.IsNullOrWhiteSpace(rawFrom) ||
                !DateTime.TryParseExact(rawFrom.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out fromDt))
            {
                fromDt = toDt;
            }
            if (fromDt > toDt) fromDt = toDt;
            DateTime minFrom = toDt.AddDays(-6);
            if (fromDt < minFrom) fromDt = minFrom;
            clampedFrom = fromDt.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            clampedTo = toDt.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        }

        private class ErrorEnvelope
        {
            public string error { get; set; }
            public string message { get; set; }
            public string code { get; set; }
            public string hint { get; set; }
        }

        private class LoginEnvelope
        {
            public string token { get; set; }
            public HierarchyNode user { get; set; }
        }

        private class ProductsEnvelope
        {
            public List<LotteryProduct> products { get; set; }
        }

        private class DrawsEnvelope
        {
            public List<DrawResult> draws { get; set; }
        }

        private class TicketEnvelope
        {
            public Ticket ticket { get; set; }
        }

        private class TicketsEnvelope
        {
            public List<Ticket> tickets { get; set; }
        }

        private class PrinterEnvelope
        {
            public ServerPrinterSettings settings { get; set; }
        }

        private class TopesCheckEnvelope
        {
            public bool valid { get; set; }
            public List<string> errors { get; set; }
        }

        private class TopesListEnvelope
        {
            public List<TopeJugada> topes { get; set; }
        }

        private class PermissionsEnvelope
        {
            public string role { get; set; }
            public Dictionary<string, bool> permissions { get; set; }
        }

        private class HierarchyEnvelope
        {
            public List<HierarchyNode> nodes { get; set; }
        }

        private class RemoteRuntimeConfig
        {
            public string supabaseUrl { get; set; }
            public string supabasePublishableKey { get; set; }
        }

        private Task ResolveSupabaseFromStaticHostAsync()
        {
            return Task.Factory.StartNew(delegate
            {
                if (IsSupabaseMode)
                {
                    return;
                }
                if (_staticConfigResolvedUtc != DateTime.MinValue &&
                    (DateTime.UtcNow - _staticConfigResolvedUtc).TotalMinutes < 10)
                {
                    return;
                }

                try
                {
                    string configUrl = _baseUrl.TrimEnd('/') + "/mhplay-config.json";
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(configUrl);
                    req.Method = "GET";
                    req.Accept = "application/json";
                    req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
                    req.Timeout = 8000;
                    req.ReadWriteTimeout = 8000;
                    req.UserAgent = "MHplay-Taquilla-WinForms/2.0";

                    using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                    using (Stream respStream = resp.GetResponseStream())
                    using (StreamReader reader = new StreamReader(respStream, Encoding.UTF8))
                    {
                        string text = (reader.ReadToEnd() ?? "").Trim();
                        if (text.StartsWith("{", StringComparison.Ordinal))
                        {
                            RemoteRuntimeConfig cfg = _json.Deserialize<RemoteRuntimeConfig>(text);
                            if (cfg != null && !string.IsNullOrWhiteSpace(cfg.supabaseUrl))
                            {
                                _baseUrl = cfg.supabaseUrl.Trim().TrimEnd('/');
                                if (!string.IsNullOrWhiteSpace(cfg.supabasePublishableKey))
                                {
                                    _supabaseApiKey = cfg.supabasePublishableKey.Trim();
                                }
                                _staticConfigResolvedUtc = DateTime.UtcNow;
                                return;
                            }
                        }
                    }
                }
                catch
                {
                    // Fall through to *.pages.dev fallback below
                }

                if (_baseUrl.IndexOf(".pages.dev", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    _baseUrl.IndexOf(".workers.dev", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    _baseUrl = LocalConfig.DefaultSupabaseUrl;
                    _supabaseApiKey = LocalConfig.DefaultSupabaseKey;
                }
            });
        }

        private Task<T> SendAsync<T>(string method, string path, object body)
        {
            return Task.Factory.StartNew<T>(delegate
            {
                return SendSyncInternal<T>(method, path, body, true);
            });
        }

        private Task<T> RpcAsync<T>(string rpcName, object body)
        {
            return SendAsync<T>("POST", "/rest/v1/rpc/" + rpcName, body ?? new Dictionary<string, object>());
        }

        private Task<string> SendRawAsync(string method, string path, object body)
        {
            return Task.Factory.StartNew<string>(delegate
            {
                return SendSyncRaw(method, path, body, true);
            });
        }

        private Task<string> RpcRawAsync(string rpcName, object body)
        {
            return SendRawAsync("POST", "/rest/v1/rpc/" + rpcName, body ?? new Dictionary<string, object>());
        }

        private T SendSyncInternal<T>(string method, string path, object body, bool allowHttpsUpgradeRetry)
        {
            string text = SendSyncRaw(method, path, body, allowHttpsUpgradeRetry);
            try
            {
                return _json.Deserialize<T>(text);
            }
            catch (Exception ex)
            {
                throw new Exception("Respuesta JSON inesperada en " + path + " (HTTP 200): " + ex.Message);
            }
        }

        private string SendSyncRaw(string method, string path, object body, bool allowHttpsUpgradeRetry)
        {
            string url = _baseUrl + path;
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = method;
            req.ContentType = "application/json; charset=utf-8";
            req.Accept = "application/json";
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            req.AllowAutoRedirect = false;
            req.Timeout = 20000;
            req.ReadWriteTimeout = 20000;
            req.UserAgent = "MHplay-Taquilla-WinForms/2.0";

            if (IsSupabaseMode)
            {
                req.Headers["apikey"] = _supabaseApiKey;
                if (!string.IsNullOrEmpty(_authToken))
                {
                    req.Headers["x-mhplay-token"] = _authToken;
                }
            }
            else if (!string.IsNullOrEmpty(_authToken))
            {
                req.Headers["Authorization"] = "Bearer " + _authToken;
            }

            if (body != null)
            {
                string payload = _json.Serialize(body);
                byte[] bytes = Encoding.UTF8.GetBytes(payload);
                req.ContentLength = bytes.Length;
                using (Stream reqStream = req.GetRequestStream())
                {
                    reqStream.Write(bytes, 0, bytes.Length);
                }
            }
            else if (method == "POST" || method == "PUT")
            {
                req.ContentLength = 0;
            }

            try
            {
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                {
                    int code = (int)resp.StatusCode;
                    if (code >= 300 && code < 400)
                    {
                        string loc = resp.Headers["Location"] ?? "";
                        if (allowHttpsUpgradeRetry &&
                            _baseUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
                            loc.StartsWith("https://", StringComparison.OrdinalIgnoreCase) &&
                            loc.IndexOf("__cookie_check", StringComparison.OrdinalIgnoreCase) < 0 &&
                            loc.IndexOf("accounts.google", StringComparison.OrdinalIgnoreCase) < 0)
                        {
                            _baseUrl = "https://" + _baseUrl.Substring(7);
                            return SendSyncRaw(method, path, body, false);
                        }

                        if (loc.IndexOf("__cookie_check", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            loc.IndexOf("accounts.google", StringComparison.OrdinalIgnoreCase) >= 0 ||
                            loc.IndexOf("ServiceLogin", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            throw new Exception("La URL ais-dev es vista previa privada de AI Studio. Usa tu URL de Supabase: " + LocalConfig.DefaultSupabaseUrl);
                        }

                        throw new Exception("El servidor redirigio la peticion (" + code + ") hacia: " + loc);
                    }

                    using (Stream respStream = resp.GetResponseStream())
                    using (StreamReader reader = new StreamReader(respStream, Encoding.UTF8))
                    {
                        string text = (reader.ReadToEnd() ?? "").Trim();
                        if (string.IsNullOrEmpty(text))
                        {
                            throw new Exception("El servidor respondio vacio (HTTP " + code + "). Verifica la URL del servidor.");
                        }
                        if (text.StartsWith("<", StringComparison.Ordinal))
                        {
                            throw new Exception("La URL respondio HTML en vez de JSON (HTTP " + code + "). Usa tu URL de Supabase.");
                        }
                        return text;
                    }
                }
            }
            catch (WebException ex)
            {
                string serverMsg = null;
                HttpWebResponse errResp = ex.Response as HttpWebResponse;
                if (errResp != null)
                {
                    int errCode = (int)errResp.StatusCode;
                    if (errCode >= 300 && errCode < 400)
                    {
                        string loc = errResp.Headers["Location"] ?? "";
                        if (allowHttpsUpgradeRetry &&
                            _baseUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
                            loc.StartsWith("https://", StringComparison.OrdinalIgnoreCase) &&
                            loc.IndexOf("__cookie_check", StringComparison.OrdinalIgnoreCase) < 0 &&
                            loc.IndexOf("accounts.google", StringComparison.OrdinalIgnoreCase) < 0)
                        {
                            _baseUrl = "https://" + _baseUrl.Substring(7);
                            return SendSyncRaw(method, path, body, false);
                        }
                    }

                    try
                    {
                        using (Stream errStream = errResp.GetResponseStream())
                        using (StreamReader reader = new StreamReader(errStream, Encoding.UTF8))
                        {
                            string errText = (reader.ReadToEnd() ?? "").Trim();
                            if (errText.StartsWith("{", StringComparison.Ordinal))
                            {
                                ErrorEnvelope env = _json.Deserialize<ErrorEnvelope>(errText);
                                if (env != null)
                                {
                                    if (!string.IsNullOrEmpty(env.error)) serverMsg = env.error;
                                    else if (!string.IsNullOrEmpty(env.message)) serverMsg = env.message;
                                }
                            }
                            else if (errCode == 404)
                            {
                                serverMsg = "Endpoint no encontrado (404). Verifica que hayas ejecutado el SQL en Supabase.";
                            }
                        }
                    }
                    catch
                    {
                        // Fallback to generic message below
                    }
                }
                if (!string.IsNullOrEmpty(serverMsg))
                {
                    throw new Exception(serverMsg);
                }
                throw new Exception("No se pudo conectar con Supabase / servidor MHplay (" + ex.Message + ").");
            }
        }

        public async Task<HierarchyNode> LoginAsync(string username, string password)
        {
            await ResolveSupabaseFromStaticHostAsync();

            LoginEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_username"] = (username ?? "").Trim();
                payload["p_password"] = password ?? "";
                payload["p_portal"] = null;
                payload["p_device_id"] = string.IsNullOrEmpty(_deviceId) ? null : _deviceId;
                res = await RpcAsync<LoginEnvelope>("mhplay_login", payload);
            }
            else
            {
                var payload = new Dictionary<string, object>();
                payload["username"] = (username ?? "").Trim();
                payload["password"] = password ?? "";
                payload["portal"] = "taquilla";
                if (!string.IsNullOrEmpty(_deviceId))
                {
                    payload["device_id"] = _deviceId;
                }
                res = await SendAsync<LoginEnvelope>("POST", "/api/auth/login", payload);
            }

            if (res == null || string.IsNullOrEmpty(res.token) || res.user == null)
            {
                throw new Exception("Respuesta invalida del servidor al iniciar sesion.");
            }
            _authToken = res.token;
            ClearCache();
            return res.user;
        }

        public async Task LogoutAsync()
        {
            try
            {
                if (IsSupabaseMode)
                {
                    await RpcAsync<Dictionary<string, object>>("mhplay_logout", null);
                }
                else
                {
                    await SendAsync<Dictionary<string, object>>("POST", "/api/auth/logout", null);
                }
            }
            catch
            {
                // Ignore network errors on logout
            }
            finally
            {
                _authToken = null;
                ClearCache();
            }
        }

        public async Task<HierarchyNode> RefreshCurrentUserAsync(int userId, bool forceRefresh = false)
        {
            string cacheKey = "hierarchy_user_" + userId;
            HierarchyNode cached;
            if (!forceRefresh && TryGetCached(cacheKey, out cached))
            {
                return cached;
            }
            HierarchyEnvelope res = IsSupabaseMode
                ? await RpcAsync<HierarchyEnvelope>("mhplay_get_hierarchy", null)
                : await SendAsync<HierarchyEnvelope>("GET", "/api/hierarchy", null);
            if (res == null || res.nodes == null) return null;
            foreach (HierarchyNode n in res.nodes)
            {
                if (n != null && n.id == userId)
                {
                    SetCached(cacheKey, n, 300);
                    return n;
                }
            }
            return null;
        }

        private static string GetStr(IDictionary<string, object> dict, string key, string fallback = null)
        {
            object v;
            if (dict == null || !dict.TryGetValue(key, out v) || v == null) return fallback;
            return Convert.ToString(v, CultureInfo.InvariantCulture);
        }

        private static int GetInt(IDictionary<string, object> dict, string key, int fallback = 0)
        {
            object v;
            if (dict == null || !dict.TryGetValue(key, out v) || v == null) return fallback;
            if (v is bool) return ((bool)v) ? 1 : 0;
            try { return Convert.ToInt32(Convert.ToDouble(v, CultureInfo.InvariantCulture)); }
            catch { return fallback; }
        }

        private static int? GetNullableInt(IDictionary<string, object> dict, string key)
        {
            object v;
            if (dict == null || !dict.TryGetValue(key, out v) || v == null) return null;
            try { return Convert.ToInt32(Convert.ToDouble(v, CultureInfo.InvariantCulture)); }
            catch { return null; }
        }

        private static double GetDouble(IDictionary<string, object> dict, string key, double fallback = 0)
        {
            object v;
            if (dict == null || !dict.TryGetValue(key, out v) || v == null) return fallback;
            try { return Convert.ToDouble(v, CultureInfo.InvariantCulture); }
            catch { return fallback; }
        }

        private static bool GetBool(IDictionary<string, object> dict, string key, bool fallback = false)
        {
            object v;
            if (dict == null || !dict.TryGetValue(key, out v) || v == null) return fallback;
            if (v is bool) return (bool)v;
            if (v is int || v is long || v is double || v is decimal)
            {
                try { return Convert.ToDouble(v, CultureInfo.InvariantCulture) != 0; }
                catch { return fallback; }
            }
            string s = Convert.ToString(v, CultureInfo.InvariantCulture);
            return s.Equals("true", StringComparison.OrdinalIgnoreCase) || s == "1";
        }

        public async Task<List<LotteryProduct>> GetProductsAsync()
        {
            string raw = IsSupabaseMode
                ? await RpcRawAsync("mhplay_get_products", null)
                : await SendRawAsync("GET", "/api/products", null);
            return ParseProductsFromRaw(raw);
        }

        public async Task<List<LotteryProduct>> GetProductsLiteAsync(bool forceRefresh = false)
        {
            List<LotteryProduct> cached;
            if (!forceRefresh && TryGetCached("products_lite", out cached))
            {
                return cached;
            }
            List<LotteryProduct> result = null;
            if (IsSupabaseMode)
            {
                try
                {
                    string liteRaw = await RpcRawAsync("mhplay_get_products_lite", null);
                    result = ParseProductsFromRaw(liteRaw);
                }
                catch
                {
                    // Fallback to full RPC if SQL 018 has not been applied yet
                }
            }
            if (result == null)
            {
                result = await GetProductsAsync();
            }
            SetCached("products_lite", result, 600);
            return result;
        }

        private static string GetAnimalCachePath(int productId)
        {
            return Path.Combine(LocalConfig.PersistentAppDir, "cache", "animals_" + productId + ".json");
        }

        public async Task<List<AnimalitoEntry>> GetProductAnimalsAsync(int productId, bool forceRefresh = false)
        {
            if (!IsSupabaseMode || productId <= 0)
            {
                return new List<AnimalitoEntry>();
            }
            string cacheKey = "animals_" + productId;
            List<AnimalitoEntry> memCached;
            if (!forceRefresh && TryGetCached(cacheKey, out memCached))
            {
                return memCached;
            }

            string diskPath = GetAnimalCachePath(productId);
            if (!forceRefresh && File.Exists(diskPath))
            {
                try
                {
                    DateTime age = File.GetLastWriteTimeUtc(diskPath);
                    if ((DateTime.UtcNow - age).TotalHours < 24)
                    {
                        string diskRaw = File.ReadAllText(diskPath, Encoding.UTF8);
                        if (!string.IsNullOrWhiteSpace(diskRaw))
                        {
                            object diskObj = _json.DeserializeObject(diskRaw);
                            var diskDict = diskObj as IDictionary<string, object>;
                            object diskAnimalsObj = null;
                            if (diskDict != null && diskDict.TryGetValue("animals", out diskAnimalsObj))
                            {
                                List<AnimalitoEntry> parsedDisk = ParseAnimalsEnumerable(diskAnimalsObj);
                                if (parsedDisk.Count > 0)
                                {
                                    SetCached(cacheKey, parsedDisk, 1800);
                                    return parsedDisk;
                                }
                            }
                        }
                    }
                }
                catch
                {
                    // Ignore corrupted disk cache and fetch fresh
                }
            }

            var payload = new Dictionary<string, object>();
            payload["p_product_id"] = productId;
            string raw = await RpcRawAsync("mhplay_get_product_animals", payload);
            object rootObj = _json.DeserializeObject(raw);
            var rootDict = rootObj as IDictionary<string, object>;
            if (rootDict == null) return new List<AnimalitoEntry>();
            object animalsObj = null;
            if (!rootDict.TryGetValue("animals", out animalsObj)) return new List<AnimalitoEntry>();
            List<AnimalitoEntry> parsed = ParseAnimalsEnumerable(animalsObj);
            if (parsed.Count > 0)
            {
                SetCached(cacheKey, parsed, 1800);
                try
                {
                    string cacheDir = Path.GetDirectoryName(diskPath);
                    if (!string.IsNullOrEmpty(cacheDir)) Directory.CreateDirectory(cacheDir);
                    File.WriteAllText(diskPath, raw, Encoding.UTF8);
                }
                catch
                {
                    // Best-effort disk cache write
                }
            }
            return parsed;
        }

        private List<AnimalitoEntry> ParseAnimalsEnumerable(object animalsObj)
        {
            var result = new List<AnimalitoEntry>();
            var animalsEnum = animalsObj as IEnumerable;
            if (animalsEnum == null || (animalsObj is string)) return result;

            foreach (object ao in animalsEnum)
            {
                var ad = ao as IDictionary<string, object>;
                if (ad == null) continue;
                var ae = new AnimalitoEntry();
                ae.number = GetStr(ad, "number", "");
                ae.name = GetStr(ad, "name", "");
                ae.image_url = GetStr(ad, "image_url", GetStr(ad, "imagen_url", null));
                ae.has_image = GetBool(ad, "has_image", !string.IsNullOrWhiteSpace(ae.image_url));
                object multObj;
                if (ad.TryGetValue("multiplier", out multObj) && multObj != null)
                {
                    try { ae.multiplier = Convert.ToDouble(multObj, CultureInfo.InvariantCulture); }
                    catch { ae.multiplier = null; }
                }
                result.Add(ae);
            }
            return result;
        }

        private List<LotteryProduct> ParseProductsFromRaw(string raw)
        {
            try
            {
                ProductsEnvelope res = _json.Deserialize<ProductsEnvelope>(raw);
                if (res != null && res.products != null)
                {
                    return res.products;
                }
            }
            catch
            {
                // Fallback to null-safe dynamic parsing below
            }

            object rootObj = _json.DeserializeObject(raw);
            IEnumerable items = null;
            var rootDict = rootObj as IDictionary<string, object>;
            if (rootDict != null)
            {
                object pObj;
                if (rootDict.TryGetValue("products", out pObj))
                {
                    items = pObj as IEnumerable;
                }
            }
            else if (rootObj is IEnumerable && !(rootObj is string))
            {
                items = rootObj as IEnumerable;
            }

            var list = new List<LotteryProduct>();
            if (items == null) return list;

            foreach (object item in items)
            {
                var d = item as IDictionary<string, object>;
                if (d == null) continue;

                var p = new LotteryProduct();
                p.id = GetInt(d, "id", 0);
                p.code = GetStr(d, "code", GetStr(d, "codigo", ""));
                p.name = GetStr(d, "name", GetStr(d, "nombre", ""));
                p.payout_multiplier = GetDouble(d, "payout_multiplier", GetDouble(d, "multiplicador", 30));
                p.animal_set = GetStr(d, "animal_set", GetStr(d, "conjunto_animales", "loto_activo_38"));
                p.close_minutes_before = GetInt(d, "close_minutes_before", GetInt(d, "minutos_cierre", 5));
                p.min_bet = GetDouble(d, "min_bet", GetDouble(d, "apuesta_min", 1));
                p.max_bet = GetDouble(d, "max_bet", GetDouble(d, "apuesta_max", 5000));
                p.currency = GetStr(d, "currency", GetStr(d, "moneda", "Bs."));
                p.active = d.ContainsKey("active") ? GetInt(d, "active", 1) : (GetBool(d, "activo", true) ? 1 : 0);
                p.is_default = d.ContainsKey("is_default") ? GetInt(d, "is_default", 0) : (GetBool(d, "es_default", false) ? 1 : 0);
                p.tipo_juego_id = GetNullableInt(d, "tipo_juego_id");
                p.game_type_code = GetStr(d, "game_type_code", null);
                p.game_type_name = GetStr(d, "game_type_name", null);
                p.selecciones_por_jugada = Math.Max(1, GetInt(d, "selecciones_por_jugada", 1));
                p.orden_importa = GetBool(d, "orden_importa", false);
                p.permite_repetidos = GetBool(d, "permite_repetidos", false);
                p.formato_numero = GetStr(d, "formato_numero", null);
                p.modo_evaluacion = GetStr(d, "modo_evaluacion", "exacto");
                p.comision_base_pct = GetDouble(d, "comision_base_pct", 15);
                p.cupo_base_max = GetDouble(d, "cupo_base_max", p.max_bet);
                p.producto_referencia_id = GetNullableInt(d, "producto_referencia_id");
                p.producto_referencia_nombre = GetStr(d, "producto_referencia_nombre", null);

                object animalsObj = null;
                if (!d.TryGetValue("animals", out animalsObj)) d.TryGetValue("animales_json", out animalsObj);
                p.animals = ParseAnimalsEnumerable(animalsObj);

                object timesObj = null;
                if (!d.TryGetValue("draw_times", out timesObj)) d.TryGetValue("horarios_json", out timesObj);
                var timesEnum = timesObj as IEnumerable;
                if (timesEnum != null && !(timesObj is string))
                {
                    foreach (object to in timesEnum)
                    {
                        if (to != null) p.draw_times.Add(Convert.ToString(to, CultureInfo.InvariantCulture));
                    }
                }

                if (p.id > 0) list.Add(p);
            }
            return list;
        }

        public async Task<List<TopeJugada>> GetTopesAsync(bool forceRefresh = false)
        {
            if (!IsSupabaseMode) return new List<TopeJugada>();
            List<TopeJugada> cached;
            if (!forceRefresh && TryGetCached("topes", out cached))
            {
                return cached;
            }
            string raw = await RpcRawAsync("mhplay_get_topes", null);
            try
            {
                TopesListEnvelope res = _json.Deserialize<TopesListEnvelope>(raw);
                if (res != null && res.topes != null)
                {
                    SetCached("topes", res.topes, 300);
                    return res.topes;
                }
            }
            catch
            {
                // Fallback to null-safe dynamic parsing below
            }

            object rootObj = _json.DeserializeObject(raw);
            IEnumerable items = null;
            var rootDict = rootObj as IDictionary<string, object>;
            if (rootDict != null)
            {
                object tObj;
                if (rootDict.TryGetValue("topes", out tObj))
                {
                    items = tObj as IEnumerable;
                }
            }
            else if (rootObj is IEnumerable && !(rootObj is string))
            {
                items = rootObj as IEnumerable;
            }

            var list = new List<TopeJugada>();
            if (items == null) return list;

            foreach (object item in items)
            {
                var d = item as IDictionary<string, object>;
                if (d == null) continue;
                var tj = new TopeJugada();
                tj.id = GetInt(d, "id", 0);
                tj.nodo_id = GetNullableInt(d, "nodo_id");
                tj.nodo_nombre = GetStr(d, "nodo_nombre", null);
                tj.nodo_rol = GetStr(d, "nodo_rol", null);
                tj.producto_id = GetNullableInt(d, "producto_id");
                tj.producto_nombre = GetStr(d, "producto_nombre", null);
                tj.numero_animal = GetStr(d, "numero_animal", null);
                tj.moneda = GetStr(d, "moneda", "BOLIVARES");
                tj.porcentaje = GetDouble(d, "porcentaje", 0);
                tj.participa = GetDouble(d, "participa", 0);
                tj.limite_minimo = GetDouble(d, "limite_minimo", 0);
                tj.venta_fraccion = GetDouble(d, "venta_fraccion", 0);
                tj.monto_maximo = GetDouble(d, "monto_maximo", 0);
                tj.limite_tiempo = GetDouble(d, "limite_tiempo", 0);
                tj.limite_final = GetDouble(d, "limite_final", 0);
                tj.limite_terminal = GetDouble(d, "limite_terminal", 0);
                tj.activo = GetBool(d, "activo", true);
                list.Add(tj);
            }
            SetCached("topes", list, 300);
            return list;
        }

        public async Task<Dictionary<string, bool>> GetMyPermissionsAsync(bool forceRefresh = false)
        {
            Dictionary<string, bool> cached;
            if (!forceRefresh && TryGetCached("permissions", out cached))
            {
                return cached;
            }
            PermissionsEnvelope res = IsSupabaseMode
                ? await RpcAsync<PermissionsEnvelope>("mhplay_get_my_permissions", null)
                : await SendAsync<PermissionsEnvelope>("GET", "/api/auth/permissions", null);
            var perms = (res != null && res.permissions != null) ? res.permissions : new Dictionary<string, bool>();
            SetCached("permissions", perms, 600);
            return perms;
        }

        public async Task<List<DrawResult>> GetDrawsAsync(string dateIso, bool forceRefresh = false)
        {
            string cleanDate = string.IsNullOrWhiteSpace(dateIso) ? "" : dateIso.Trim();
            string clampedFrom;
            string clampedTo;
            ClampDateRangeMax7Days(cleanDate, cleanDate, out clampedFrom, out clampedTo);
            string cacheKey = "draws_" + clampedFrom + "_" + clampedTo;
            List<DrawResult> cached;
            if (!forceRefresh && TryGetCached(cacheKey, out cached))
            {
                return cached;
            }

            DrawsEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_date"] = cleanDate;
                payload["p_product_id"] = 0;
                payload["p_from"] = clampedFrom;
                payload["p_to"] = clampedTo;
                payload["p_limit"] = 250;
                payload["p_offset"] = 0;
                res = await RpcAsync<DrawsEnvelope>("mhplay_get_draws", payload);
            }
            else
            {
                string qs = string.IsNullOrWhiteSpace(cleanDate)
                    ? ""
                    : "?date=" + Uri.EscapeDataString(cleanDate);
                res = await SendAsync<DrawsEnvelope>("GET", "/api/draws" + qs, null);
            }
            var draws = (res != null && res.draws != null) ? res.draws : new List<DrawResult>();
            SetCached(cacheKey, draws, 120);
            return draws;
        }

        public async Task<Ticket> CreateTicketAsync(int agencyId, List<DraftPlay> plays, string currency = null)
        {
            var items = new List<Dictionary<string, object>>();
            foreach (DraftPlay p in plays)
            {
                var item = new Dictionary<string, object>();
                item["product_id"] = p.ProductId;
                item["draw_date"] = p.DrawDate;
                item["draw_time"] = p.DrawTime;
                item["animal_number"] = p.AnimalNumber;
                if (p.Selections != null && p.Selections.Count > 0)
                {
                    item["selections"] = p.Selections;
                }
                item["amount"] = p.Amount;
                items.Add(item);
            }

            TicketEnvelope res;
            if (IsSupabaseMode)
            {
                var checkPayload = new Dictionary<string, object>();
                checkPayload["p_agency_id"] = agencyId;
                checkPayload["p_items"] = items;
                checkPayload["p_currency"] = string.Equals(currency, "$", StringComparison.Ordinal) ? "$" : "Bs.";
                TopesCheckEnvelope check = await RpcAsync<TopesCheckEnvelope>("mhplay_check_topes", checkPayload);
                if (check != null && !check.valid && check.errors != null && check.errors.Count > 0)
                {
                    throw new Exception(check.errors[0]);
                }

                var payload = new Dictionary<string, object>();
                payload["p_agency_id"] = agencyId;
                payload["p_items"] = items;
                if (string.Equals(currency, "$", StringComparison.Ordinal))
                {
                    payload["p_currency"] = "$";
                }
                res = await RpcAsync<TicketEnvelope>("mhplay_create_ticket", payload);
            }
            else
            {
                var payload = new Dictionary<string, object>();
                payload["agency_id"] = agencyId;
                payload["items"] = items;
                if (!string.IsNullOrWhiteSpace(currency))
                {
                    payload["currency"] = currency;
                }
                res = await SendAsync<TicketEnvelope>("POST", "/api/tickets", payload);
            }

            if (res == null || res.ticket == null)
            {
                throw new Exception("No se recibio el ticket emitido por el servidor.");
            }
            return res.ticket;
        }

        public async Task<List<Ticket>> GetTicketsAsync(string status, string fromDate, string toDate, string search, int limit = 150, int offset = 0)
        {
            string clampedFrom;
            string clampedTo;
            ClampDateRangeMax7Days(fromDate, toDate, out clampedFrom, out clampedTo);
            int safeLimit = Math.Min(Math.Max(limit, 1), 300);
            int safeOffset = Math.Max(offset, 0);

            TicketsEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_status"] = string.IsNullOrWhiteSpace(status) ? "all" : status;
                payload["p_from"] = clampedFrom;
                payload["p_to"] = clampedTo;
                payload["p_agency_id"] = 0;
                payload["p_search"] = (search ?? "").Trim();
                payload["p_limit"] = safeLimit;
                payload["p_offset"] = safeOffset;
                res = await RpcAsync<TicketsEnvelope>("mhplay_get_tickets", payload);
            }
            else
            {
                var parts = new List<string>();
                if (!string.IsNullOrWhiteSpace(status))
                    parts.Add("status=" + Uri.EscapeDataString(status));
                parts.Add("from=" + Uri.EscapeDataString(clampedFrom));
                parts.Add("to=" + Uri.EscapeDataString(clampedTo));
                if (!string.IsNullOrWhiteSpace(search))
                    parts.Add("search=" + Uri.EscapeDataString(search.Trim()));
                parts.Add("limit=" + safeLimit.ToString(CultureInfo.InvariantCulture));
                parts.Add("offset=" + safeOffset.ToString(CultureInfo.InvariantCulture));

                string suffix = parts.Count > 0 ? "?" + string.Join("&", parts.ToArray()) : "";
                res = await SendAsync<TicketsEnvelope>("GET", "/api/tickets" + suffix, null);
            }
            return (res != null && res.tickets != null) ? res.tickets : new List<Ticket>();
        }

        public async Task<Ticket> VerifyTicketAsync(string query)
        {
            TicketEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_query"] = (query ?? "").Trim();
                res = await RpcAsync<TicketEnvelope>("mhplay_verify_ticket", payload);
            }
            else
            {
                string path = "/api/tickets/verify?q=" + Uri.EscapeDataString((query ?? "").Trim());
                res = await SendAsync<TicketEnvelope>("GET", path, null);
            }
            if (res == null || res.ticket == null)
            {
                throw new Exception("Ticket no encontrado.");
            }
            return res.ticket;
        }

        public async Task<Ticket> PayTicketAsync(int ticketId)
        {
            TicketEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_ticket_id"] = ticketId;
                res = await RpcAsync<TicketEnvelope>("mhplay_pay_ticket", payload);
            }
            else
            {
                res = await SendAsync<TicketEnvelope>("POST", "/api/tickets/" + ticketId + "/pay", null);
            }
            if (res == null || res.ticket == null)
            {
                throw new Exception("No se pudo registrar el pago del ticket.");
            }
            return res.ticket;
        }

        public async Task<Ticket> VoidTicketAsync(int ticketId, string reason)
        {
            string cleanReason = string.IsNullOrWhiteSpace(reason) ? "Anulado desde Taquilla Windows" : reason;
            TicketEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_ticket_id"] = ticketId;
                payload["p_reason"] = cleanReason;
                res = await RpcAsync<TicketEnvelope>("mhplay_void_ticket", payload);
            }
            else
            {
                var payload = new Dictionary<string, object>();
                payload["reason"] = cleanReason;
                res = await SendAsync<TicketEnvelope>("POST", "/api/tickets/" + ticketId + "/void", payload);
            }
            if (res == null || res.ticket == null)
            {
                throw new Exception("No se pudo anular el ticket.");
            }
            return res.ticket;
        }

        public async Task<SalesReportResponse> GetReportsAsync(string fromDate, string toDate)
        {
            string clampedFrom;
            string clampedTo;
            ClampDateRangeMax7Days(fromDate, toDate, out clampedFrom, out clampedTo);
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_from"] = clampedFrom;
                payload["p_to"] = clampedTo;
                return await RpcAsync<SalesReportResponse>("mhplay_get_reports", payload);
            }
            string path = "/api/reports?from=" + Uri.EscapeDataString(clampedFrom) + "&to=" + Uri.EscapeDataString(clampedTo);
            return await SendAsync<SalesReportResponse>("GET", path, null);
        }

        public async Task<ServerPrinterSettings> GetPrinterSettingsAsync(bool forceRefresh = false)
        {
            ServerPrinterSettings cached;
            if (!forceRefresh && TryGetCached("printer_settings", out cached))
            {
                return cached;
            }
            string raw = IsSupabaseMode
                ? await RpcRawAsync("mhplay_get_printer_settings", null)
                : await SendRawAsync("GET", "/api/settings/printer", null);
            try
            {
                PrinterEnvelope res = _json.Deserialize<PrinterEnvelope>(raw);
                if (res != null && res.settings != null)
                {
                    SetCached("printer_settings", res.settings, 900);
                    return res.settings;
                }
            }
            catch
            {
                // Fallback to null-safe dynamic parsing below
            }

            var rootDict = _json.DeserializeObject(raw) as IDictionary<string, object>;
            IDictionary<string, object> sDict = null;
            if (rootDict != null)
            {
                object sObj;
                if (rootDict.TryGetValue("settings", out sObj))
                {
                    sDict = sObj as IDictionary<string, object>;
                }
                else
                {
                    sDict = rootDict;
                }
            }
            var settings = new ServerPrinterSettings();
            if (sDict != null)
            {
                settings.node_id = GetInt(sDict, "node_id", 0);
                settings.paper_width = GetStr(sDict, "paper_width", "58mm") ?? "58mm";
                settings.header_title = GetStr(sDict, "header_title", "MHPLAY TAQUILLA");
                settings.header_subtitle = GetStr(sDict, "header_subtitle", "Taquilla Oficial de Animalitos");
                settings.footer_note = GetStr(sDict, "footer_note", "Conserve su ticket. Valido por 3 dias.");
                settings.auto_print = GetInt(sDict, "auto_print", 1);
                settings.show_qr = GetInt(sDict, "show_qr", 1);
                settings.copies = Math.Max(1, GetInt(sDict, "copies", 1));
            }
            SetCached("printer_settings", settings, 900);
            return settings;
        }

        public async Task<ServerPrinterSettings> SavePrinterSettingsAsync(ServerPrinterSettings s)
        {
            PrinterEnvelope res;
            if (IsSupabaseMode)
            {
                var payload = new Dictionary<string, object>();
                payload["p_paper_width"] = s.paper_width;
                payload["p_header_title"] = s.header_title;
                payload["p_header_subtitle"] = s.header_subtitle;
                payload["p_footer_note"] = s.footer_note;
                payload["p_auto_print"] = s.auto_print;
                payload["p_show_qr"] = s.show_qr;
                payload["p_copies"] = s.copies;
                res = await RpcAsync<PrinterEnvelope>("mhplay_save_printer_settings", payload);
            }
            else
            {
                var payload = new Dictionary<string, object>();
                payload["paper_width"] = s.paper_width;
                payload["header_title"] = s.header_title;
                payload["header_subtitle"] = s.header_subtitle;
                payload["footer_note"] = s.footer_note;
                payload["auto_print"] = s.auto_print;
                payload["show_qr"] = s.show_qr;
                payload["copies"] = s.copies;
                res = await SendAsync<PrinterEnvelope>("PUT", "/api/settings/printer", payload);
            }
            ServerPrinterSettings saved = (res != null && res.settings != null) ? res.settings : s;
            SetCached("printer_settings", saved, 900);
            return saved;
        }
    }
}
