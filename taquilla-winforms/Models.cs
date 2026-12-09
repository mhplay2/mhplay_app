using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32;

namespace MHplayTaquilla
{
    public class HierarchyNode
    {
        public int id { get; set; }
        public string code { get; set; }
        public string name { get; set; }
        public string role { get; set; }
        public int? parent_id { get; set; }
        public string parent_name { get; set; }
        public string username { get; set; }
        public double commission_pct { get; set; }
        public double max_bet_limit { get; set; }
        public double comision_animalitos { get; set; }
        public double cupo_animalitos { get; set; }
        public double comision_triples { get; set; }
        public double cupo_triples { get; set; }
        public double comision_tripletas { get; set; }
        public double cupo_tripletas { get; set; }
        public int active { get; set; }
        public string created_at { get; set; }
    }

    public class AnimalitoEntry
    {
        public string number { get; set; }
        public string name { get; set; }
        public double? multiplier { get; set; }
        public string image_url { get; set; }
        public bool has_image { get; set; }
    }

    public class LotteryProduct
    {
        public int id { get; set; }
        public string code { get; set; }
        public string name { get; set; }
        public double payout_multiplier { get; set; }
        public string animal_set { get; set; }
        public List<AnimalitoEntry> animals { get; set; }
        public List<string> draw_times { get; set; }
        public int close_minutes_before { get; set; }
        public double min_bet { get; set; }
        public double max_bet { get; set; }
        public string currency { get; set; }
        public int active { get; set; }
        public int is_default { get; set; }
        public int? tipo_juego_id { get; set; }
        public string game_type_code { get; set; }
        public string game_type_name { get; set; }
        public int selecciones_por_jugada { get; set; }
        public bool orden_importa { get; set; }
        public bool permite_repetidos { get; set; }
        public string formato_numero { get; set; }
        public string modo_evaluacion { get; set; }
        public double comision_base_pct { get; set; }
        public double cupo_base_max { get; set; }
        public int? producto_referencia_id { get; set; }
        public string producto_referencia_nombre { get; set; }

        public LotteryProduct()
        {
            animals = new List<AnimalitoEntry>();
            draw_times = new List<string>();
            currency = "Bs.";
            selecciones_por_jugada = 1;
        }
    }

    public class TicketItem
    {
        public int id { get; set; }
        public int ticket_id { get; set; }
        public int product_id { get; set; }
        public string product_name { get; set; }
        public string product_code { get; set; }
        public string game_type_code { get; set; }
        public string game_type_name { get; set; }
        public List<string> selections { get; set; }
        public string draw_date { get; set; }
        public string draw_time { get; set; }
        public string animal_number { get; set; }
        public string animal_name { get; set; }
        public double amount { get; set; }
        public double payout_multiplier { get; set; }
        public double potential_prize { get; set; }
        public int is_winner { get; set; }
        public double prize_amount { get; set; }
        public int evaluated { get; set; }
    }

    public class Ticket
    {
        public int id { get; set; }
        public string serial { get; set; }
        public string verification_code { get; set; }
        public int agency_id { get; set; }
        public string agency_name { get; set; }
        public string agency_code { get; set; }
        public int? listero_id { get; set; }
        public int? banca_id { get; set; }
        public int sold_by_user_id { get; set; }
        public string sold_by_name { get; set; }
        public string currency { get; set; }
        public double total_amount { get; set; }
        public double total_prize { get; set; }
        public string status { get; set; }
        public string paid_at { get; set; }
        public string paid_by_name { get; set; }
        public string voided_at { get; set; }
        public string void_reason { get; set; }
        public string created_at { get; set; }
        public List<TicketItem> items { get; set; }

        public Ticket()
        {
            items = new List<TicketItem>();
            currency = "Bs.";
        }
    }

    public class DrawResult
    {
        public int id { get; set; }
        public int product_id { get; set; }
        public string product_name { get; set; }
        public string product_code { get; set; }
        public string draw_date { get; set; }
        public string draw_time { get; set; }
        public string winning_number { get; set; }
        public string winning_animal { get; set; }
        public int winning_tickets_count { get; set; }
        public double total_payout { get; set; }
        public string published_by_name { get; set; }
        public string created_at { get; set; }
    }

    public class ServerPrinterSettings
    {
        public int node_id { get; set; }
        public string paper_width { get; set; }
        public string header_title { get; set; }
        public string header_subtitle { get; set; }
        public string footer_note { get; set; }
        public int auto_print { get; set; }
        public int show_qr { get; set; }
        public int copies { get; set; }

        public ServerPrinterSettings()
        {
            paper_width = "58mm";
            header_title = "MHPLAY TAQUILLA";
            header_subtitle = "Taquilla Oficial de Animalitos";
            footer_note = "Conserve su ticket. Valido por 3 dias.";
            auto_print = 1;
            show_qr = 1;
            copies = 1;
        }
    }

    public class ReportSummary
    {
        public int tickets_sold { get; set; }
        public int tickets_pending { get; set; }
        public int tickets_won { get; set; }
        public int tickets_paid { get; set; }
        public int tickets_voided { get; set; }
        public double gross_sales { get; set; }
        public double total_commission { get; set; }
        public double prizes_generated { get; set; }
        public double prizes_paid { get; set; }
        public double prizes_unpaid { get; set; }
        public double net_profit { get; set; }
    }

    public class SalesReportResponse
    {
        public string from { get; set; }
        public string to { get; set; }
        public ReportSummary summary { get; set; }
    }

    public class TopeJugada
    {
        public int id { get; set; }
        public int? nodo_id { get; set; }
        public string nodo_nombre { get; set; }
        public string nodo_rol { get; set; }
        public int? producto_id { get; set; }
        public string producto_nombre { get; set; }
        public string numero_animal { get; set; }
        public string moneda { get; set; }
        public double porcentaje { get; set; }
        public double participa { get; set; }
        public double limite_minimo { get; set; }
        public double venta_fraccion { get; set; }
        public double monto_maximo { get; set; }
        public double limite_tiempo { get; set; }
        public double limite_final { get; set; }
        public double limite_terminal { get; set; }
        public bool activo { get; set; }
    }

    public class DraftPlay
    {
        public string Key { get; set; }
        public int ProductId { get; set; }
        public string ProductName { get; set; }
        public string ProductCode { get; set; }
        public string GameTypeCode { get; set; }
        public string GameTypeName { get; set; }
        public List<string> Selections { get; set; }
        public string DrawDate { get; set; }
        public string DrawTime { get; set; }
        public string AnimalNumber { get; set; }
        public string AnimalName { get; set; }
        public double Amount { get; set; }
        public double PayoutMultiplier { get; set; }
        public string Currency { get; set; }
    }

    public class LocalConfig
    {
        public const string DefaultSupabaseUrl = "https://lvzbizypfunuluawljcv.supabase.co";
        public const string DefaultSupabaseKey = "sb_publishable_LyD5A3hRvRx5ePhVyXyjCA_7Fn7rpg4";

        public string ServerUrl { get; set; }
        public string SupabaseApiKey { get; set; }
        public string PrinterName { get; set; }
        public bool UseRawEscPos { get; set; }
        public string LastUsername { get; set; }
        public string DeviceId { get; set; }
        public string UpdateUrl { get; set; }

        public LocalConfig()
        {
            ServerUrl = DefaultSupabaseUrl;
            SupabaseApiKey = DefaultSupabaseKey;
            PrinterName = "";
            UseRawEscPos = true;
            LastUsername = "";
            DeviceId = "";
            UpdateUrl = "";
        }

        private static string ConfigPath
        {
            get { return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "mhplay-config.ini"); }
        }

        public static string PersistentAppDir
        {
            get
            {
                string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                if (string.IsNullOrWhiteSpace(localAppData))
                {
                    localAppData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
                }
                if (string.IsNullOrWhiteSpace(localAppData))
                {
                    localAppData = AppDomain.CurrentDomain.BaseDirectory;
                }
                return Path.Combine(localAppData, "MHplay");
            }
        }

        public static string StationIdPath
        {
            get { return Path.Combine(PersistentAppDir, "station.id"); }
        }

        private const string RegistrySubKeyPath = "Software\\MHplay";
        private const string RegistryValueName = "StationId";

        private static string ReadRegistryStationId()
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(RegistrySubKeyPath))
                {
                    if (key != null)
                    {
                        object val = key.GetValue(RegistryValueName);
                        if (val != null)
                        {
                            string s = val.ToString().Trim();
                            if (!string.IsNullOrEmpty(s)) return s;
                        }
                    }
                }
            }
            catch
            {
                // Ignore registry read errors
            }
            return null;
        }

        private static void WriteRegistryStationId(string stationId)
        {
            if (string.IsNullOrWhiteSpace(stationId)) return;
            try
            {
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(RegistrySubKeyPath))
                {
                    if (key != null)
                    {
                        key.SetValue(RegistryValueName, stationId.Trim(), RegistryValueKind.String);
                    }
                }
            }
            catch
            {
                // Ignore registry write errors
            }
        }

        private static string GetWindowsMachineGuid()
        {
            RegistryView[] views = new[] { RegistryView.Registry64, RegistryView.Registry32 };
            foreach (RegistryView view in views)
            {
                try
                {
                    using (RegistryKey baseKey = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, view))
                    using (RegistryKey subKey = baseKey.OpenSubKey("SOFTWARE\\Microsoft\\Cryptography"))
                    {
                        if (subKey != null)
                        {
                            object val = subKey.GetValue("MachineGuid");
                            if (val != null)
                            {
                                string s = val.ToString().Trim();
                                if (!string.IsNullOrEmpty(s)) return s;
                            }
                        }
                    }
                }
                catch
                {
                    // Try next registry view
                }
            }
            return null;
        }

        private static string GenerateDeterministicMachineStationId()
        {
            string machineGuid = GetWindowsMachineGuid();
            string machineName = "";
            try { machineName = Environment.MachineName ?? ""; } catch { }

            if (string.IsNullOrEmpty(machineGuid) && string.IsNullOrEmpty(machineName))
            {
                return Guid.NewGuid().ToString();
            }

            string seed = !string.IsNullOrEmpty(machineGuid)
                ? ("MHPLAY-STATION-V1|" + machineGuid.ToUpperInvariant())
                : ("MHPLAY-STATION-V1|" + machineName.ToUpperInvariant() + "|" + (Environment.UserName ?? "").ToUpperInvariant());

            using (SHA256 sha = SHA256.Create())
            {
                byte[] hash = sha.ComputeHash(Encoding.UTF8.GetBytes(seed));
                byte[] guidBytes = new byte[16];
                Array.Copy(hash, 0, guidBytes, 0, 16);
                guidBytes[7] = (byte)((guidBytes[7] & 0x0F) | 0x50);
                guidBytes[8] = (byte)((guidBytes[8] & 0x3F) | 0x80);
                return new Guid(guidBytes).ToString();
            }
        }

        private static string ReadPersistentStationId()
        {
            try
            {
                if (File.Exists(StationIdPath))
                {
                    string raw = File.ReadAllText(StationIdPath, Encoding.UTF8);
                    if (!string.IsNullOrWhiteSpace(raw))
                    {
                        string id = raw.Trim();
                        WriteRegistryStationId(id);
                        return id;
                    }
                }
            }
            catch
            {
                // Ignore read errors
            }

            string regId = ReadRegistryStationId();
            if (!string.IsNullOrWhiteSpace(regId))
            {
                WritePersistentStationId(regId);
                return regId;
            }
            return null;
        }

        private static void WritePersistentStationId(string stationId)
        {
            if (string.IsNullOrWhiteSpace(stationId)) return;
            string cleanId = stationId.Trim();
            WriteRegistryStationId(cleanId);
            try
            {
                string dir = PersistentAppDir;
                if (!Directory.Exists(dir))
                {
                    Directory.CreateDirectory(dir);
                }
                File.WriteAllText(StationIdPath, cleanId, new UTF8Encoding(false));
            }
            catch
            {
                // Ignore write errors
            }
        }

        public static LocalConfig Load()
        {
            var cfg = new LocalConfig();
            try
            {
                if (File.Exists(ConfigPath))
                {
                    foreach (var rawLine in File.ReadAllLines(ConfigPath))
                    {
                        var line = rawLine.Trim();
                        if (string.IsNullOrEmpty(line) || line.StartsWith("#") || line.StartsWith(";"))
                            continue;
                        int eq = line.IndexOf('=');
                        if (eq <= 0) continue;
                        string key = line.Substring(0, eq).Trim();
                        string val = line.Substring(eq + 1).Trim();
                        if (key.Equals("ServerUrl", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(val))
                            cfg.ServerUrl = val.TrimEnd('/');
                        else if (key.Equals("SupabaseApiKey", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(val))
                            cfg.SupabaseApiKey = val;
                        else if (key.Equals("PrinterName", StringComparison.OrdinalIgnoreCase))
                            cfg.PrinterName = val;
                        else if (key.Equals("UseRawEscPos", StringComparison.OrdinalIgnoreCase))
                            cfg.UseRawEscPos = !val.Equals("false", StringComparison.OrdinalIgnoreCase) && val != "0";
                        else if (key.Equals("LastUsername", StringComparison.OrdinalIgnoreCase))
                            cfg.LastUsername = val;
                        else if (key.Equals("DeviceId", StringComparison.OrdinalIgnoreCase))
                            cfg.DeviceId = val;
                        else if (key.Equals("UpdateUrl", StringComparison.OrdinalIgnoreCase))
                            cfg.UpdateUrl = val;
                    }
                }
            }
            catch
            {
                // Ignore read errors, use defaults
            }

            bool needsMigrationSave = false;
            if (!string.IsNullOrWhiteSpace(cfg.ServerUrl) &&
                cfg.ServerUrl.IndexOf("gfyklenmryccqyfgxqxq", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                cfg.ServerUrl = DefaultSupabaseUrl;
                cfg.SupabaseApiKey = DefaultSupabaseKey;
                needsMigrationSave = true;
            }
            if (string.Equals(cfg.ServerUrl, DefaultSupabaseUrl, StringComparison.OrdinalIgnoreCase) &&
                !string.Equals(cfg.SupabaseApiKey, DefaultSupabaseKey, StringComparison.Ordinal))
            {
                cfg.SupabaseApiKey = DefaultSupabaseKey;
                needsMigrationSave = true;
            }
            if (!string.IsNullOrWhiteSpace(cfg.UpdateUrl) &&
                cfg.UpdateUrl.IndexOf("harlenk44", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                cfg.UpdateUrl = "";
                needsMigrationSave = true;
            }

            // Priorizar siempre el UUID persistente guardado en %LocalAppData%\MHplay\station.id
            string persistentId = ReadPersistentStationId();
            if (!string.IsNullOrWhiteSpace(persistentId))
            {
                cfg.DeviceId = persistentId;
            }
            else if (!string.IsNullOrWhiteSpace(cfg.DeviceId))
            {
                // Migrar un DeviceId existente en mhplay-config.ini hacia station.id
                WritePersistentStationId(cfg.DeviceId);
            }

            if (needsMigrationSave)
            {
                try
                {
                    string cacheDir = Path.Combine(PersistentAppDir, "cache");
                    if (Directory.Exists(cacheDir)) Directory.Delete(cacheDir, true);
                }
                catch { }
                try
                {
                    string throttlePath = Path.Combine(PersistentAppDir, "last_update_check.txt");
                    if (File.Exists(throttlePath)) File.Delete(throttlePath);
                }
                catch { }
                cfg.Save();
            }

            return cfg;
        }

        public string EnsureDeviceId()
        {
            // 1. Verificar siempre si existe el archivo persistente %LocalAppData%\MHplay\station.id
            string persistentId = ReadPersistentStationId();
            if (!string.IsNullOrWhiteSpace(persistentId))
            {
                DeviceId = persistentId;
                return DeviceId;
            }

            // 2. Si existia un identificador heredado en memoria/ini, migrarlo sin cambiarlo
            if (!string.IsNullOrWhiteSpace(DeviceId))
            {
                DeviceId = DeviceId.Trim();
                WritePersistentStationId(DeviceId);
                return DeviceId;
            }

            // 3. Primera instalacion limpia: generar UUID deterministico basado en el hardware/Windows de esta PC
            DeviceId = GenerateDeterministicMachineStationId();
            WritePersistentStationId(DeviceId);
            Save();
            return DeviceId;
        }

        public void Save()
        {
            WritePersistentStationId(DeviceId);
            try
            {
                var lines = new[]
                {
                    "# Configuracion local de MHplay Taquilla (.NET Framework 4.x - Conexion Directa Supabase)",
                    "ServerUrl=" + (ServerUrl ?? DefaultSupabaseUrl).Trim().TrimEnd('/'),
                    "SupabaseApiKey=" + (string.IsNullOrEmpty(SupabaseApiKey) ? DefaultSupabaseKey : SupabaseApiKey),
                    "PrinterName=" + (PrinterName ?? ""),
                    "UseRawEscPos=" + (UseRawEscPos ? "true" : "false"),
                    "LastUsername=" + (LastUsername ?? ""),
                    "DeviceId=" + (DeviceId ?? ""),
                    "UpdateUrl=" + (UpdateUrl ?? "")
                };
                File.WriteAllLines(ConfigPath, lines);
            }
            catch
            {
                // Ignore write errors in read-only directories
            }
        }
    }

    public static class FormatHelpers
    {
        private static readonly CultureInfo EsCulture = CultureInfo.GetCultureInfo("es-VE");

        public static string FormatMoney(double amount, string currency)
        {
            string curr = string.IsNullOrWhiteSpace(currency) ? "Bs." : currency;
            return curr + " " + amount.ToString("N2", EsCulture);
        }

        public const int TripletaDrawWindow = 11;

        public static string FormatDrawTime12h(string time24)
        {
            if (string.IsNullOrWhiteSpace(time24)) return "";
            var parts = time24.Split(':');
            if (parts.Length != 2) return time24;
            int h;
            if (!int.TryParse(parts[0], out h)) return time24;
            string suffix = h >= 12 ? "PM" : "AM";
            int h12 = h % 12 == 0 ? 12 : h % 12;
            return string.Format("{0}:{1} {2}", h12, parts[1], suffix);
        }

        public static string GetTripletaWindowSummary(List<string> drawTimes, string startDateIso, string startTime, int count)
        {
            if (drawTimes == null || drawTimes.Count == 0 || string.IsNullOrWhiteSpace(startTime))
                return "";

            var unique = new List<string>();
            foreach (string raw in drawTimes)
            {
                if (string.IsNullOrWhiteSpace(raw)) continue;
                string t = raw.Trim();
                if (!unique.Contains(t)) unique.Add(t);
            }
            if (unique.Count == 0) return "";
            unique.Sort(StringComparer.Ordinal);

            int limit = count < 1 ? 1 : count;
            int startIdx = -1;
            for (int i = 0; i < unique.Count; i++)
            {
                if (string.CompareOrdinal(unique[i], startTime.Trim()) >= 0)
                {
                    startIdx = i;
                    break;
                }
            }
            int startDayOffset = 0;
            if (startIdx < 0)
            {
                startIdx = 0;
                startDayOffset = 1;
            }

            int endAbs = startIdx + limit - 1;
            int endDayOffset = startDayOffset + (endAbs / unique.Count);
            string endTime = unique[endAbs % unique.Count];
            int extraDays = endDayOffset - startDayOffset;

            string startLabel = FormatDrawTime12h(unique[startIdx]);
            string endLabel = FormatDrawTime12h(endTime);

            if (extraDays > 0)
            {
                DateTime parsedDate;
                string endDateShort = "+1 dia";
                if (DateTime.TryParseExact(startDateIso ?? "", "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out parsedDate))
                {
                    endDateShort = parsedDate.AddDays(endDayOffset).ToString("dd/MM");
                }
                return limit + " sort. (" + startLabel + " -> " + endLabel + " del " + endDateShort + ")";
            }
            return limit + " sort. (" + startLabel + " -> " + endLabel + ")";
        }

        public static bool IsTripleSet(string animalSet)
        {
            return string.Equals(animalSet, "triple_1000", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsTerminalSet(string animalSet)
        {
            return string.Equals(animalSet, "terminal_100", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsTripleProduct(LotteryProduct prod)
        {
            if (prod == null) return false;
            return IsTripleSet(prod.animal_set) ||
                   string.Equals(prod.game_type_code, "TRIPLES", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(prod.formato_numero, "triple_3d", StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsTerminalProduct(LotteryProduct prod)
        {
            if (prod == null) return false;
            return IsTerminalSet(prod.animal_set) ||
                   string.Equals(prod.game_type_code, "TERMINALES", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(prod.formato_numero, "dos_digitos", StringComparison.OrdinalIgnoreCase);
        }

        public static int GetRequiredSelections(LotteryProduct prod)
        {
            if (prod == null) return 1;
            if (prod.selecciones_por_jugada > 0) return prod.selecciones_por_jugada;
            return string.Equals(prod.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase) ? 3 : 1;
        }

        public static bool IsTripletaProduct(LotteryProduct prod)
        {
            if (prod == null) return false;
            return GetRequiredSelections(prod) > 1 ||
                   string.Equals(prod.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(prod.modo_evaluacion, "conjunto_sorteos_dia", StringComparison.OrdinalIgnoreCase);
        }

        public static string GetProductGameTypeCode(LotteryProduct prod)
        {
            if (prod == null) return "ANIMALITOS";
            if (!string.IsNullOrWhiteSpace(prod.game_type_code)) return prod.game_type_code;
            if (IsTripletaProduct(prod)) return "TRIPLETAS";
            if (IsTripleProduct(prod)) return "TRIPLES";
            if (IsTerminalProduct(prod)) return "TERMINALES";
            return "ANIMALITOS";
        }

        public static string GetProductGameTypeLabel(LotteryProduct prod)
        {
            if (prod == null) return "Animalitos";
            if (!string.IsNullOrWhiteSpace(prod.game_type_name)) return prod.game_type_name;
            if (IsTripletaProduct(prod)) return "Tripletas";
            if (IsTripleProduct(prod)) return "Triples";
            if (IsTerminalProduct(prod)) return "Terminales";
            return "Animalitos";
        }

        public static bool IsValidTriple3Digits(string value)
        {
            if (string.IsNullOrEmpty(value) || value.Length != 3) return false;
            for (int i = 0; i < 3; i++)
            {
                if (value[i] < '0' || value[i] > '9') return false;
            }
            return true;
        }

        public static bool IsValidTerminal2Digits(string value)
        {
            if (string.IsNullOrEmpty(value) || value.Length != 2) return false;
            for (int i = 0; i < 2; i++)
            {
                if (value[i] < '0' || value[i] > '9') return false;
            }
            return true;
        }

        public static string NormalizeAnimalNumber(string raw)
        {
            if (raw == null) return "";
            string trimmed = raw.Trim();
            if (trimmed == "0" || trimmed == "00") return trimmed;
            int parsed;
            if (!int.TryParse(trimmed, out parsed) || parsed < 0) return trimmed;
            if (parsed == 0) return "0";
            return parsed < 10 ? "0" + parsed.ToString() : parsed.ToString();
        }

        public static string NormalizeTripleNumber(string raw)
        {
            if (raw == null) return "";
            string trimmed = raw.Trim();
            if (trimmed.Length == 0 || trimmed.Length > 3) return trimmed;
            for (int i = 0; i < trimmed.Length; i++)
            {
                if (trimmed[i] < '0' || trimmed[i] > '9') return trimmed;
            }
            int parsed;
            if (!int.TryParse(trimmed, out parsed) || parsed < 0 || parsed > 999) return trimmed;
            return parsed.ToString("000");
        }

        public static string NormalizeTerminalNumber(string raw)
        {
            if (raw == null) return "";
            string trimmed = raw.Trim();
            if (trimmed.Length == 0 || trimmed.Length > 2) return trimmed;
            for (int i = 0; i < trimmed.Length; i++)
            {
                if (trimmed[i] < '0' || trimmed[i] > '9') return trimmed;
            }
            int parsed;
            if (!int.TryParse(trimmed, out parsed) || parsed < 0 || parsed > 99) return trimmed;
            return parsed.ToString("00");
        }

        public static string NormalizeTokenByFormat(string raw, string formatoNumero, string animalSet)
        {
            if (string.Equals(formatoNumero, "triple_3d", StringComparison.OrdinalIgnoreCase) || IsTripleSet(animalSet))
            {
                return NormalizeTripleNumber(raw);
            }
            if (string.Equals(formatoNumero, "dos_digitos", StringComparison.OrdinalIgnoreCase) || IsTerminalSet(animalSet))
            {
                return NormalizeTerminalNumber(raw);
            }
            if (string.Equals(formatoNumero, "libre", StringComparison.OrdinalIgnoreCase))
            {
                return (raw ?? "").Trim();
            }
            return NormalizeAnimalNumber(raw);
        }

        public static string NormalizePlayNumber(string raw, string animalSet)
        {
            if (IsTripleSet(animalSet)) return NormalizeTripleNumber(raw);
            if (IsTerminalSet(animalSet)) return NormalizeTerminalNumber(raw);
            return NormalizeAnimalNumber(raw);
        }

        private static bool IsAllDigits(string val)
        {
            if (string.IsNullOrEmpty(val)) return false;
            for (int i = 0; i < val.Length; i++)
            {
                if (val[i] < '0' || val[i] > '9') return false;
            }
            return true;
        }

        public static List<string> SortCombinationTokens(List<string> tokens)
        {
            var sorted = new List<string>(tokens);
            sorted.Sort(delegate(string a, string b)
            {
                if (a == b) return 0;
                if (a == "0") return -1;
                if (b == "0") return 1;
                if (a == "00") return -1;
                if (b == "00") return 1;
                int na = IsAllDigits(a) ? int.Parse(a) : int.MaxValue;
                int nb = IsAllDigits(b) ? int.Parse(b) : int.MaxValue;
                if (na != nb) return na.CompareTo(nb);
                return string.Compare(a, b, StringComparison.OrdinalIgnoreCase);
            });
            return sorted;
        }

        public static string FormatPlayCombination(List<string> tokens)
        {
            if (tokens == null || tokens.Count == 0) return "";
            return string.Join("-", tokens.ToArray());
        }

        public static string StatusLabel(string status)
        {
            switch (status)
            {
                case "pendiente": return "Pendiente";
                case "premiado": return "Premiado";
                case "pagado": return "Pagado";
                case "no_premiado": return "No premiado";
                case "anulado": return "Anulado";
                default: return status ?? "";
            }
        }
    }
}
