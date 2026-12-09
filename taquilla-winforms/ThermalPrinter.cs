using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Printing;
using System.Runtime.InteropServices;
using System.Text;

namespace MHplayTaquilla
{
    public static class ThermalPrinter
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
        private class DOCINFOA
        {
            [MarshalAs(UnmanagedType.LPStr)] public string pDocName;
            [MarshalAs(UnmanagedType.LPStr)] public string pOutputFile;
            [MarshalAs(UnmanagedType.LPStr)] public string pDataType;
        }

        [DllImport("winspool.Drv", EntryPoint = "OpenPrinterA", SetLastError = true, CharSet = CharSet.Ansi, ExactSpelling = true)]
        private static extern bool OpenPrinter([MarshalAs(UnmanagedType.LPStr)] string szPrinter, out IntPtr hPrinter, IntPtr pd);

        [DllImport("winspool.Drv", EntryPoint = "ClosePrinter", SetLastError = true, ExactSpelling = true)]
        private static extern bool ClosePrinter(IntPtr hPrinter);

        [DllImport("winspool.Drv", EntryPoint = "StartDocPrinterA", SetLastError = true, CharSet = CharSet.Ansi, ExactSpelling = true)]
        private static extern bool StartDocPrinter(IntPtr hPrinter, int level, [In, MarshalAs(UnmanagedType.LPStruct)] DOCINFOA di);

        [DllImport("winspool.Drv", EntryPoint = "EndDocPrinter", SetLastError = true, ExactSpelling = true)]
        private static extern bool EndDocPrinter(IntPtr hPrinter);

        [DllImport("winspool.Drv", EntryPoint = "StartPagePrinter", SetLastError = true, ExactSpelling = true)]
        private static extern bool StartPagePrinter(IntPtr hPrinter);

        [DllImport("winspool.Drv", EntryPoint = "EndPagePrinter", SetLastError = true, ExactSpelling = true)]
        private static extern bool EndPagePrinter(IntPtr hPrinter);

        [DllImport("winspool.Drv", EntryPoint = "WritePrinter", SetLastError = true, ExactSpelling = true)]
        private static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int dwCount, out int dwWritten);

        public static List<string> GetInstalledPrinters()
        {
            var list = new List<string>();
            foreach (string name in PrinterSettings.InstalledPrinters)
            {
                list.Add(name);
            }
            return list;
        }

        public static string ResolvePrinterName(string configuredName)
        {
            if (!string.IsNullOrWhiteSpace(configuredName))
            {
                foreach (string p in PrinterSettings.InstalledPrinters)
                {
                    if (string.Equals(p, configuredName, StringComparison.OrdinalIgnoreCase))
                    {
                        return p;
                    }
                }
            }

            var ps = new PrinterSettings();
            if (!string.IsNullOrWhiteSpace(ps.PrinterName))
            {
                return ps.PrinterName;
            }
            return null;
        }

        private static bool IsVirtualNonRawPrinter(string printerName)
        {
            if (string.IsNullOrWhiteSpace(printerName)) return false;
            string upper = printerName.ToUpperInvariant();
            return upper.Contains("PDF") ||
                   upper.Contains("XPS") ||
                   upper.Contains("ONENOTE") ||
                   upper.Contains("FAX");
        }

        public static void PrintTicket(Ticket ticket, ServerPrinterSettings settings, LocalConfig localCfg)
        {
            string printerName = ResolvePrinterName(localCfg != null ? localCfg.PrinterName : null);
            if (string.IsNullOrEmpty(printerName))
            {
                throw new Exception("No hay ninguna impresora instalada o seleccionada en Windows.");
            }

            int copies = (settings != null && settings.copies >= 1 && settings.copies <= 5) ? settings.copies : 1;
            bool rawEscPos = (localCfg == null || localCfg.UseRawEscPos) && !IsVirtualNonRawPrinter(printerName);

            for (int c = 0; c < copies; c++)
            {
                if (rawEscPos)
                {
                    byte[] payload = BuildEscPosBytes(ticket, settings);
                    SendRawBytesToPrinter(printerName, payload, "MHplay Ticket " + ticket.serial);
                }
                else
                {
                    PrintSilentGdi(printerName, ticket, settings);
                }
            }
        }

        private static string RemoveAccents(string text)
        {
            if (string.IsNullOrEmpty(text)) return "";
            string normalized = text.Normalize(NormalizationForm.FormD);
            var sb = new StringBuilder();
            foreach (char ch in normalized)
            {
                if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(ch) !=
                    System.Globalization.UnicodeCategory.NonSpacingMark)
                {
                    if (ch >= 32 && ch <= 126) sb.Append(ch);
                    else if (ch == '\n' || ch == '\r') sb.Append(ch);
                }
            }
            return sb.ToString();
        }

        private static string GetShortAnimalName(string name)
        {
            string clean = RemoveAccents(name ?? "").Trim().ToUpperInvariant();
            if (clean.Length <= 3) return clean;
            return clean.Substring(0, 3);
        }

        private static string FormatCompactCell(TicketItem item, int colWidth)
        {
            string shortName = GetShortAnimalName(item.animal_name);
            string left = RemoveAccents("#" + (item.animal_number ?? "") + " " + shortName);
            string right = item.amount.ToString("0.00", System.Globalization.CultureInfo.InvariantCulture);
            if (left.Length + 1 + right.Length > colWidth && Math.Abs(item.amount - Math.Round(item.amount)) < 0.001)
            {
                right = Math.Round(item.amount).ToString("0", System.Globalization.CultureInfo.InvariantCulture);
            }
            int space = colWidth - left.Length - right.Length;
            if (space < 1)
            {
                int maxLeft = Math.Max(1, colWidth - right.Length - 1);
                if (left.Length > maxLeft) left = left.Substring(0, maxLeft);
                space = Math.Max(1, colWidth - left.Length - right.Length);
            }
            return left + new string(' ', space) + right;
        }

        private static string FormatCompactRow(List<TicketItem> rowItems, int numCols, int colWidth, int totalWidth)
        {
            const string sep = " | ";
            int cellWidth = (totalWidth - (numCols - 1) * sep.Length) / numCols;
            if (cellWidth < 10) cellWidth = colWidth;
            var parts = new List<string>();
            for (int i = 0; i < rowItems.Count; i++)
            {
                parts.Add(FormatCompactCell(rowItems[i], cellWidth));
            }
            return string.Join(sep, parts.ToArray());
        }

        private static string PadLine(string left, string right, int width)
        {
            string l = RemoveAccents(left);
            string r = RemoveAccents(right);
            int space = width - l.Length - r.Length;
            if (space < 1)
            {
                int maxLeft = Math.Max(4, width - r.Length - 1);
                if (l.Length > maxLeft) l = l.Substring(0, maxLeft);
                space = Math.Max(1, width - l.Length - r.Length);
            }
            return l + new string(' ', space) + r;
        }

        private static List<string> WrapLine(string text, int maxWidth)
        {
            var result = new List<string>();
            string clean = RemoveAccents(text ?? "").Trim();
            if (clean.Length == 0) return result;
            if (maxWidth < 8) maxWidth = 8;
            while (clean.Length > maxWidth)
            {
                int split = clean.LastIndexOf(' ', maxWidth);
                if (split <= 0) split = maxWidth;
                result.Add(clean.Substring(0, split).TrimEnd());
                clean = clean.Substring(split).TrimStart();
            }
            if (clean.Length > 0) result.Add(clean);
            return result;
        }

        public static byte[] BuildEscPosBytes(Ticket ticket, ServerPrinterSettings settings)
        {
            int width = (settings != null && settings.paper_width == "80mm") ? 48 : 32;
            string divider = new string('-', width);
            string title = (settings != null && !string.IsNullOrWhiteSpace(settings.header_title))
                ? settings.header_title : "MHPLAY TAQUILLA";
            string footer = (settings != null && !string.IsNullOrWhiteSpace(settings.footer_note))
                ? settings.footer_note : "Conserve su ticket. Valido por 3 dias.";

            var bytes = new List<byte>();
            Action<byte[]> addBytes = delegate(byte[] b) { bytes.AddRange(b); };
            Action<string> addLine = delegate(string s)
            {
                bytes.AddRange(Encoding.ASCII.GetBytes(RemoveAccents(s) + "\n"));
            };

            // ESC @ (Init)
            addBytes(new byte[] { 0x1B, 0x40 });
            // Center + Bold + Double Height for header
            addBytes(new byte[] { 0x1B, 0x61, 0x01 });
            addBytes(new byte[] { 0x1B, 0x45, 0x01 });
            addBytes(new byte[] { 0x1D, 0x21, 0x01 });
            addLine(title.ToUpperInvariant());
            addBytes(new byte[] { 0x1D, 0x21, 0x00 });
            addBytes(new byte[] { 0x1B, 0x45, 0x00 });
            addLine(divider);

            // Left align ticket metadata
            addBytes(new byte[] { 0x1B, 0x61, 0x00 });
            addLine(PadLine("SERIAL:", ticket.serial ?? "", width));
            addLine(PadLine("PIN:", ticket.verification_code ?? "", width));
            addLine(PadLine("AGENCIA:", (ticket.agency_name ?? "") + " (" + (ticket.agency_code ?? "") + ")", width));
            string created = ticket.created_at ?? "";
            if (created.Length > 19) created = created.Substring(0, 19);
            addLine(PadLine("FECHA:", created, width));
            addLine(divider);

            // Group by product + draw_time
            var groups = new Dictionary<string, List<TicketItem>>();
            var order = new List<string>();
            if (ticket.items != null)
            {
                foreach (TicketItem item in ticket.items)
                {
                    string gKey = (item.product_name ?? "") + " | " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                    if (!groups.ContainsKey(gKey))
                    {
                        groups[gKey] = new List<TicketItem>();
                        order.Add(gKey);
                    }
                    groups[gKey].Add(item);
                }
            }

            bool isCompact = ticket.items != null && ticket.items.Count >= 3;
            int numCols = width >= 48 ? 3 : 2;
            int colWidth = width / numCols;

            foreach (string gKey in order)
            {
                addBytes(new byte[] { 0x1B, 0x45, 0x01 });
                foreach (string hLine in WrapLine(gKey, width))
                {
                    addLine(hLine);
                }
                addBytes(new byte[] { 0x1B, 0x45, 0x00 });

                if (isCompact)
                {
                    var rowItems = new List<TicketItem>();
                    foreach (TicketItem item in groups[gKey])
                    {
                        bool isMulti = (item.selections != null && item.selections.Count > 1) ||
                                       string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase);
                        if (isMulti)
                        {
                            if (rowItems.Count > 0)
                            {
                                addLine(FormatCompactRow(rowItems, numCols, colWidth, width));
                                rowItems.Clear();
                            }
                            string headline = "[TRIPLETA] #" + (item.animal_number ?? "") + (item.is_winner == 1 ? " *GANO*" : "");
                            addLine(PadLine(headline, FormatHelpers.FormatMoney(item.amount, ticket.currency), width));
                            if (!string.IsNullOrWhiteSpace(item.animal_name))
                            {
                                string detail = "  " + item.animal_name + " (" + item.payout_multiplier.ToString("0.##") + "x)";
                                foreach (string wLine in WrapLine(detail, width)) addLine(wLine);
                            }
                            string valLine = "  Vigencia: 11 sorteos desde " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                            foreach (string wLine in WrapLine(valLine, width)) addLine(wLine);
                        }
                        else
                        {
                            rowItems.Add(item);
                            if (rowItems.Count == numCols)
                            {
                                addLine(FormatCompactRow(rowItems, numCols, colWidth, width));
                                rowItems.Clear();
                            }
                        }
                    }
                    if (rowItems.Count > 0)
                    {
                        addLine(FormatCompactRow(rowItems, numCols, colWidth, width));
                    }
                }
                else
                {
                    foreach (TicketItem item in groups[gKey])
                    {
                        bool isMulti = (item.selections != null && item.selections.Count > 1) ||
                                       string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase);
                        bool showTag = !string.IsNullOrWhiteSpace(item.game_type_code) &&
                                       !string.Equals(item.game_type_code, "ANIMALITOS", StringComparison.OrdinalIgnoreCase);
                        string tag = string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase)
                            ? "TRIPLETA"
                            : (item.game_type_code ?? "");
                        string prefix = showTag ? ("[" + tag + "] ") : "";
                        string right = FormatHelpers.FormatMoney(item.amount, ticket.currency);
                        string winnerSuffix = item.is_winner == 1 ? " *GANO*" : "";

                        if (isMulti)
                        {
                            string headline = prefix + "#" + (item.animal_number ?? "") + winnerSuffix;
                            addLine(PadLine(headline, right, width));
                            if (!string.IsNullOrWhiteSpace(item.animal_name))
                            {
                                string detail = "  " + item.animal_name + " (" + item.payout_multiplier.ToString("0.##") + "x)";
                                foreach (string wLine in WrapLine(detail, width))
                                {
                                    addLine(wLine);
                                }
                            }
                            string valLine = "  Vigencia: 11 sorteos desde " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                            foreach (string wLine in WrapLine(valLine, width))
                            {
                                addLine(wLine);
                            }
                        }
                        else
                        {
                            string left = prefix + "#" + (item.animal_number ?? "") + " " + (item.animal_name ?? "") + winnerSuffix;
                            addLine(PadLine(left, right, width));
                        }
                    }
                }
            }

            addLine(divider);
            addBytes(new byte[] { 0x1B, 0x45, 0x01 });
            addLine(PadLine("TOTAL:", FormatHelpers.FormatMoney(ticket.total_amount, ticket.currency), width));
            if (ticket.total_prize > 0)
            {
                addLine(PadLine("PREMIO:", FormatHelpers.FormatMoney(ticket.total_prize, ticket.currency), width));
            }
            addBytes(new byte[] { 0x1B, 0x45, 0x00 });
            addLine(divider);

            // Footer centered
            addBytes(new byte[] { 0x1B, 0x61, 0x01 });
            addLine(footer);
            addLine("");
            addLine("");
            addLine("");

            // Partial paper cut (GS V 66 0)
            addBytes(new byte[] { 0x1D, 0x56, 0x42, 0x00 });
            return bytes.ToArray();
        }

        private static void SendRawBytesToPrinter(string printerName, byte[] bytes, string docTitle)
        {
            IntPtr hPrinter = IntPtr.Zero;
            var di = new DOCINFOA
            {
                pDocName = docTitle,
                pDataType = "RAW"
            };

            if (!OpenPrinter(printerName, out hPrinter, IntPtr.Zero))
            {
                throw new Exception("No se pudo abrir la impresora '" + printerName + "'. Verifica que este conectada.");
            }

            try
            {
                if (!StartDocPrinter(hPrinter, 1, di))
                {
                    throw new Exception("No se pudo iniciar trabajo de impresion RAW en '" + printerName + "'.");
                }
                try
                {
                    if (!StartPagePrinter(hPrinter))
                    {
                        throw new Exception("No se pudo iniciar pagina termica.");
                    }
                    try
                    {
                        IntPtr pUnmanaged = Marshal.AllocCoTaskMem(bytes.Length);
                        try
                        {
                            Marshal.Copy(bytes, 0, pUnmanaged, bytes.Length);
                            int written = 0;
                            if (!WritePrinter(hPrinter, pUnmanaged, bytes.Length, out written))
                            {
                                throw new Exception("Error al escribir bytes ESC/POS a la impresora.");
                            }
                        }
                        finally
                        {
                            Marshal.FreeCoTaskMem(pUnmanaged);
                        }
                    }
                    finally
                    {
                        EndPagePrinter(hPrinter);
                    }
                }
                finally
                {
                    EndDocPrinter(hPrinter);
                }
            }
            finally
            {
                ClosePrinter(hPrinter);
            }
        }

        private static void PrintSilentGdi(string printerName, Ticket ticket, ServerPrinterSettings settings)
        {
            int cols = (settings != null && settings.paper_width == "80mm") ? 46 : 32;
            string divider = new string('-', cols);
            var lines = new List<string>();

            string title = (settings != null && !string.IsNullOrWhiteSpace(settings.header_title))
                ? settings.header_title : "MHPLAY TAQUILLA";
            string footer = (settings != null && !string.IsNullOrWhiteSpace(settings.footer_note))
                ? settings.footer_note : "Conserve su ticket. Valido por 3 dias.";

            lines.Add(title.ToUpperInvariant());
            lines.Add(divider);
            lines.Add(PadLine("SERIAL:", ticket.serial ?? "", cols));
            lines.Add(PadLine("PIN:", ticket.verification_code ?? "", cols));
            lines.Add(PadLine("AGENCIA:", ticket.agency_name ?? "", cols));
            string created = ticket.created_at ?? "";
            if (created.Length > 19) created = created.Substring(0, 19);
            lines.Add(PadLine("FECHA:", created, cols));
            lines.Add(divider);

            var groups = new Dictionary<string, List<TicketItem>>();
            var order = new List<string>();
            if (ticket.items != null)
            {
                foreach (TicketItem item in ticket.items)
                {
                    string gKey = (item.product_name ?? "") + " | " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                    if (!groups.ContainsKey(gKey))
                    {
                        groups[gKey] = new List<TicketItem>();
                        order.Add(gKey);
                    }
                    groups[gKey].Add(item);
                }
            }

            bool isCompact = ticket.items != null && ticket.items.Count >= 3;
            int numCols = cols >= 46 ? 3 : 2;
            int colWidth = cols / numCols;

            foreach (string gKey in order)
            {
                foreach (string hLine in WrapLine(gKey, cols))
                {
                    lines.Add(hLine);
                }

                if (isCompact)
                {
                    var rowItems = new List<TicketItem>();
                    foreach (TicketItem item in groups[gKey])
                    {
                        bool isMulti = (item.selections != null && item.selections.Count > 1) ||
                                       string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase);
                        if (isMulti)
                        {
                            if (rowItems.Count > 0)
                            {
                                lines.Add(FormatCompactRow(rowItems, numCols, colWidth, cols));
                                rowItems.Clear();
                            }
                            string headline = "[TRIPLETA] #" + (item.animal_number ?? "") + (item.is_winner == 1 ? " *GANO*" : "");
                            lines.Add(PadLine(headline, FormatHelpers.FormatMoney(item.amount, ticket.currency), cols));
                            if (!string.IsNullOrWhiteSpace(item.animal_name))
                            {
                                foreach (string wLine in WrapLine("  " + item.animal_name + " (" + item.payout_multiplier.ToString("0.##") + "x)", cols))
                                {
                                    lines.Add(wLine);
                                }
                            }
                            string valLine = "  Vigencia: 11 sorteos desde " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                            foreach (string wLine in WrapLine(valLine, cols))
                            {
                                lines.Add(wLine);
                            }
                        }
                        else
                        {
                            rowItems.Add(item);
                            if (rowItems.Count == numCols)
                            {
                                lines.Add(FormatCompactRow(rowItems, numCols, colWidth, cols));
                                rowItems.Clear();
                            }
                        }
                    }
                    if (rowItems.Count > 0)
                    {
                        lines.Add(FormatCompactRow(rowItems, numCols, colWidth, cols));
                    }
                }
                else
                {
                    foreach (TicketItem item in groups[gKey])
                    {
                        bool isMulti = (item.selections != null && item.selections.Count > 1) ||
                                       string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase);
                        bool showTag = !string.IsNullOrWhiteSpace(item.game_type_code) &&
                                       !string.Equals(item.game_type_code, "ANIMALITOS", StringComparison.OrdinalIgnoreCase);
                        string tag = string.Equals(item.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase)
                            ? "TRIPLETA"
                            : (item.game_type_code ?? "");
                        string prefix = showTag ? ("[" + tag + "] ") : "";
                        string right = FormatHelpers.FormatMoney(item.amount, ticket.currency);
                        string winnerSuffix = item.is_winner == 1 ? " *GANO*" : "";

                        if (isMulti)
                        {
                            lines.Add(PadLine(prefix + "#" + (item.animal_number ?? "") + winnerSuffix, right, cols));
                            if (!string.IsNullOrWhiteSpace(item.animal_name))
                            {
                                foreach (string wLine in WrapLine("  " + item.animal_name + " (" + item.payout_multiplier.ToString("0.##") + "x)", cols))
                                {
                                    lines.Add(wLine);
                                }
                            }
                            string valLine = "  Vigencia: 11 sorteos desde " + FormatHelpers.FormatDrawTime12h(item.draw_time);
                            foreach (string wLine in WrapLine(valLine, cols))
                            {
                                lines.Add(wLine);
                            }
                        }
                        else
                        {
                            lines.Add(PadLine(prefix + "#" + (item.animal_number ?? "") + " " + (item.animal_name ?? "") + winnerSuffix, right, cols));
                        }
                    }
                }
            }

            lines.Add(divider);
            lines.Add(PadLine("TOTAL:", FormatHelpers.FormatMoney(ticket.total_amount, ticket.currency), cols));
            if (ticket.total_prize > 0)
            {
                lines.Add(PadLine("PREMIO:", FormatHelpers.FormatMoney(ticket.total_prize, ticket.currency), cols));
            }
            lines.Add(divider);
            lines.Add(footer);

            PrintDocument pd = new PrintDocument();
            pd.PrinterSettings.PrinterName = printerName;
            pd.PrintController = new StandardPrintController(); // 100% silencioso, sin cuadro de dialogo
            pd.DocumentName = "MHplay-" + (ticket.serial ?? "ticket");

            float fontSize = (settings != null && settings.paper_width == "80mm") ? 9f : 7.5f;
            pd.PrintPage += delegate(object sender, PrintPageEventArgs e)
            {
                using (Font f = new Font("Consolas", fontSize, FontStyle.Regular))
                {
                    float y = 4f;
                    float lineHeight = f.GetHeight(e.Graphics) + 1.5f;
                    foreach (string line in lines)
                    {
                        e.Graphics.DrawString(line, f, Brushes.Black, 4f, y);
                        y += lineHeight;
                    }
                }
                e.HasMorePages = false;
            };
            pd.Print();
        }

        public static void PrintReport(SalesReportResponse report, ServerPrinterSettings settings, LocalConfig localCfg)
        {
            string printerName = ResolvePrinterName(localCfg != null ? localCfg.PrinterName : null);
            if (string.IsNullOrEmpty(printerName))
            {
                throw new Exception("No hay ninguna impresora instalada o seleccionada en Windows.");
            }
            int width = (settings != null && settings.paper_width == "80mm") ? 48 : 32;
            string divider = new string('-', width);
            var bytes = new List<byte>();
            Action<byte[]> addBytes = delegate(byte[] b) { bytes.AddRange(b); };
            Action<string> addLine = delegate(string s)
            {
                bytes.AddRange(Encoding.ASCII.GetBytes(RemoveAccents(s) + "\n"));
            };

            addBytes(new byte[] { 0x1B, 0x40 }); // Init
            addBytes(new byte[] { 0x1B, 0x61, 0x01 }); // Center
            addBytes(Encoding.ASCII.GetBytes((settings != null && !string.IsNullOrWhiteSpace(settings.header_title) ? settings.header_title : "MHPLAY") + "\n"));
            addLine("REPORTE DE VENTAS Y CUADRE");
            addLine("Periodo: " + (report != null ? report.@from + " al " + report.to : ""));
            addLine(divider);
            addBytes(new byte[] { 0x1B, 0x61, 0x00 }); // Left
            if (report != null && report.summary != null)
            {
                addLine(PadLine("Tickets Vendidos:", report.summary.tickets_sold.ToString(), width));
                addLine(PadLine("Tickets Pendientes:", report.summary.tickets_pending.ToString(), width));
                addLine(PadLine("Tickets Premiados:", report.summary.tickets_won.ToString(), width));
                addLine(PadLine("Tickets Pagados:", report.summary.tickets_paid.ToString(), width));
                addLine(PadLine("Tickets Anulados:", report.summary.tickets_voided.ToString(), width));
                addLine(divider);
                addLine(PadLine("Ventas Brutas:", FormatHelpers.FormatMoney(report.summary.gross_sales, "Bs."), width));
                addLine(PadLine("Comisiones:", FormatHelpers.FormatMoney(report.summary.total_commission, "Bs."), width));
                addLine(PadLine("Premios Generados:", FormatHelpers.FormatMoney(report.summary.prizes_generated, "Bs."), width));
                addLine(PadLine("Premios Pagados:", FormatHelpers.FormatMoney(report.summary.prizes_paid, "Bs."), width));
                addLine(PadLine("Balance Neto:", FormatHelpers.FormatMoney(report.summary.net_profit, "Bs."), width));
            }
            addLine(divider);
            addBytes(new byte[] { 0x1B, 0x61, 0x01 }); // Center
            addLine("Fecha de impresion: " + DateTime.Now.ToString("yyyy-MM-dd HH:mm"));
            addBytes(new byte[] { 0x1D, 0x56, 0x41, 0x03 }); // Cut

            bool rawEscPos = (localCfg == null || localCfg.UseRawEscPos) && !IsVirtualNonRawPrinter(printerName);
            if (rawEscPos)
            {
                SendRawBytesToPrinter(printerName, bytes.ToArray(), "MHplay Reporte de Venta");
            }
            else
            {
                // Fallback GDI print
                PrintDocument pd = new PrintDocument();
                pd.PrinterSettings.PrinterName = printerName;
                pd.PrintController = new StandardPrintController();
                pd.DocumentName = "MHplay-Reporte";
                var lines = new List<string>();
                lines.Add("REPORTE DE VENTAS Y CUADRE");
                if (report != null && report.summary != null)
                {
                    lines.Add("Brutas: " + FormatHelpers.FormatMoney(report.summary.gross_sales, "Bs."));
                    lines.Add("Neto: " + FormatHelpers.FormatMoney(report.summary.net_profit, "Bs."));
                }
                pd.PrintPage += delegate(object sender, PrintPageEventArgs e)
                {
                    using (Font f = new Font("Consolas", 8f))
                    {
                        float y = 4f;
                        foreach (string l in lines)
                        {
                            e.Graphics.DrawString(l, f, Brushes.Black, 4f, y);
                            y += 12f;
                        }
                    }
                    e.HasMorePages = false;
                };
                pd.Print();
            }
        }
    }
}
