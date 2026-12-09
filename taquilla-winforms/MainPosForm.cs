using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace MHplayTaquilla
{
    public class MainPosForm : Form
    {
        private class DrawOption
        {
            public string Key { get; set; }
            public LotteryProduct Product { get; set; }
            public string DrawTime { get; set; }
            public string Period { get; set; } // M, T, N
            public bool Closed { get; set; }
        }

        private class ProductFilterItem
        {
            public int Id { get; set; }
            public string Name { get; set; }
            public override string ToString()
            {
                return Name ?? "";
            }
        }

        private class TimeFilterItem
        {
            public string Value { get; set; }
            public string Label { get; set; }
            public override string ToString()
            {
                return Label ?? "";
            }
        }

        private class ResultGroup
        {
            public string ProductName { get; set; }
            public string ProductCode { get; set; }
            public List<DrawResult> Draws { get; set; }
        }

        private class DoubleBufferedPanel : Panel
        {
            public DoubleBufferedPanel()
            {
                DoubleBuffered = true;
                ResizeRedraw = true;
            }
        }

        private class AnimalTileButton : Button
        {
            public AnimalTileButton()
            {
                DoubleBuffered = true;
                ResizeRedraw = true;
            }
        }

        private class TripleHotkeyButton : Button
        {
            public string HotkeyText { get; set; }
            public string SubtitleText { get; set; }
            public string IconSymbol { get; set; }
            public bool IsActiveMode { get; set; }

            public TripleHotkeyButton()
            {
                DoubleBuffered = true;
                ResizeRedraw = true;
                FlatStyle = FlatStyle.Flat;
                FlatAppearance.BorderSize = 0;
                BackColor = Color.FromArgb(24, 27, 46);
                ForeColor = Color.White;
                Cursor = Cursors.Hand;
                Height = 50;
                Margin = new Padding(0, 0, 0, 8);
            }

            protected override void OnPaint(PaintEventArgs pe)
            {
                Graphics g = pe.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;

                int w = ClientSize.Width;
                int h = ClientSize.Height;
                if (w <= 4 || h <= 4) return;

                Color bg = IsActiveMode ? Color.FromArgb(46, 41, 84) : Color.FromArgb(24, 27, 46);
                Color borderColor = IsActiveMode ? Color.FromArgb(129, 140, 248) : Color.FromArgb(74, 66, 120);
                float borderWidth = IsActiveMode ? 2f : 1.5f;

                using (GraphicsPath path = CreateRoundedPath(new Rectangle(1, 1, w - 2, h - 2), 8))
                {
                    using (SolidBrush brush = new SolidBrush(bg))
                    {
                        g.FillPath(brush, path);
                    }
                    using (Pen pen = new Pen(borderColor, borderWidth))
                    {
                        g.DrawPath(pen, path);
                    }
                }

                int iconX = 14;
                if (!string.IsNullOrEmpty(IconSymbol))
                {
                    using (Font iconFont = new Font("Segoe UI", 12f, FontStyle.Bold))
                    using (SolidBrush iconBrush = new SolidBrush(IsActiveMode ? Color.FromArgb(199, 210, 254) : Color.FromArgb(148, 163, 184)))
                    {
                        g.DrawString(IconSymbol, iconFont, iconBrush, iconX, 13);
                    }
                }

                int titleX = 46;
                int titleY = string.IsNullOrEmpty(SubtitleText) ? 14 : 9;
                using (Font titleFont = new Font("Segoe UI", 10.5f, FontStyle.Bold))
                using (SolidBrush titleBrush = new SolidBrush(Color.White))
                {
                    g.DrawString(Text, titleFont, titleBrush, titleX, titleY);
                }

                if (!string.IsNullOrEmpty(SubtitleText))
                {
                    Color subColor = string.Equals(SubtitleText, "Activo", StringComparison.OrdinalIgnoreCase)
                        ? Color.FromArgb(52, 211, 153)
                        : Color.FromArgb(148, 163, 184);
                    using (Font subFont = new Font("Segoe UI", 8f, FontStyle.Regular))
                    using (SolidBrush subBrush = new SolidBrush(subColor))
                    {
                        g.DrawString(SubtitleText, subFont, subBrush, titleX, 29);
                    }
                }

                if (!string.IsNullOrEmpty(HotkeyText))
                {
                    int badgeW = 40;
                    int badgeH = 22;
                    int badgeX = w - badgeW - 14;
                    int badgeY = (h - badgeH) / 2;
                    Rectangle badgeRect = new Rectangle(badgeX, badgeY, badgeW, badgeH);

                    using (Font badgeFont = new Font("Segoe UI", 9.5f, FontStyle.Bold))
                    {
                        TextRenderer.DrawText(g, HotkeyText, badgeFont, badgeRect,
                            IsActiveMode ? Color.FromArgb(165, 180, 252) : Color.FromArgb(129, 140, 248),
                            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                    }
                }
            }

            private static GraphicsPath CreateRoundedPath(Rectangle rect, int radius)
            {
                GraphicsPath path = new GraphicsPath();
                int d = radius * 2;
                path.AddArc(rect.X, rect.Y, d, d, 180, 90);
                path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
                path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
                path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
                path.CloseFigure();
                return path;
            }
        }

        private class GroupUiRef
        {
            public int ProductId;
            public CheckBox HeaderChk;
            public Label CountLbl;
            public Button TodoBtn;
            public List<string> OpenKeys;
            public List<CheckBox> RowChecks;
        }

        private readonly ApiClient _api;
        private HierarchyNode _user;
        private readonly LocalConfig _config;

        private List<LotteryProduct> _products = new List<LotteryProduct>();
        private List<DrawResult> _todayDraws = new List<DrawResult>();
        private List<TopeJugada> _topes = new List<TopeJugada>();
        private List<DrawOption> _allDrawOptions = new List<DrawOption>();
        private readonly HashSet<string> _selectedDrawKeys = new HashSet<string>();
        private readonly Dictionary<int, bool> _collapsedProductIds = new Dictionary<int, bool>();
        private readonly Dictionary<int, GroupUiRef> _groupRefs = new Dictionary<int, GroupUiRef>();
        private readonly List<string> _comboSlots = new List<string>();
        private ServerPrinterSettings _printerSettings = new ServerPrinterSettings();
        private readonly List<DraftPlay> _plays = new List<DraftPlay>();
        private Ticket _lastSoldTicket;
        private bool _canSellDollars = true;

        // Top nav
        private Label _lblAgency;
        private Button _btnTabVender;
        private Button _btnTabTickets;
        private Button _btnTabResultados;
        private Button _btnTabImpresora;
        private Button _btnSyncPos;
        private Panel _panelContent;

        // Views
        private Panel _viewVender;
        private Panel _viewTickets;
        private Panel _viewResultados;
        private Panel _viewImpresora;

        // 3-Column POS Controls
        private TableLayoutPanel _posGrid;
        private Panel _panelAnimalBoardHost;
        private Label _lblBoardProductInfo;
        private TableLayoutPanel _tblZeroRow;
        private Panel _boardScrollHost;
        private TableLayoutPanel _tblAnimals;
        private int _lastInteractedProductId;

        // Triples Special Modes Panel (matching image_b04dc702.png)
        private Panel _panelTriplesHotkeys;
        private TripleHotkeyButton _btnHotkeySerie;
        private TripleHotkeyButton _btnHotkeyPermuta;
        private TripleHotkeyButton _btnHotkeyPuntaCola;
        private TripleHotkeyButton _btnHotkeyBarrida;
        private TripleHotkeyButton _btnHotkeyTerminalAuto;
        private TripleHotkeyButton _btnHotkeyTerminales;
        private TripleHotkeyButton _btnHotkeyExtremo;
        private string _tripleSpecialMode = "";
        private bool _terminalAutoActive = false;
        private readonly Random _randomGen = new Random();

        private TextBox _txtQuickNumber;
        private TextBox _txtAmount;
        private CheckBox _chkAllDraws;
        private CheckBox _chkPeriodM;
        private CheckBox _chkPeriodT;
        private CheckBox _chkPeriodN;
        private Button _btnModeAnimalitos;
        private Button _btnModeTriples;
        private Button _btnModeTerminales;
        private Button _btnModeTripleta;
        private Button _btnModeOtros;
        private ComboBox _cmbFilterLottery;
        private DateTimePicker _dtpPosDate;
        private Panel _panelComboBuilder;
        private Label _lblComboTitle;
        private Button _btnComboClear;
        private TableLayoutPanel _tblComboSlots;
        private Label _lblComboStats;
        private Button _btnAddCombo;
        private Panel _drawsScrollHost;
        private readonly Dictionary<string, CheckBox> _drawCheckboxes = new Dictionary<string, CheckBox>();
        private bool _suppressDrawEvents;
        private string _centerMode = "animalitos";

        private ComboBox _cmbCurrency;
        private Button _btnReprintLast;
        private Panel _bannerTotal;
        private Label _lblTotalBanner;
        private Label _lblJugadasCount;
        private DataGridView _gridSlip;
        private Label _lblPosFeedback;
        private Button _btnSellPrint;

        // Tickets & Cuadre controls
        private DateTimePicker _dtpRepFrom;
        private DateTimePicker _dtpRepTo;
        private ComboBox _cmbStatus;
        private TextBox _txtTicketSearch;
        private Label _lblKpiVentas;
        private Label _lblKpiComision;
        private Label _lblKpiPremios;
        private Label _lblKpiPorPagar;
        private Label _lblKpiNeto;
        private DataGridView _gridTickets;
        private List<Ticket> _loadedTickets = new List<Ticket>();

        // Results controls
        private DateTimePicker _dtpResDate;
        private ComboBox _cmbResProduct;
        private ComboBox _cmbResTime;
        private TextBox _txtResSearch;
        private Label _lblResultsHeaderTitle;
        private Label _lblResultsTotalCount;
        private Panel _resultsScrollHost;
        private List<DrawResult> _loadedResults = new List<DrawResult>();
        private bool _suppressResultsEvents;
        private bool _resultsLoading;

        // Printer controls
        private ComboBox _cmbPrinter;
        private ComboBox _cmbPrintMode;
        private ComboBox _cmbPaperWidth;
        private ComboBox _cmbCopies;
        private TextBox _txtHeaderTitle;
        private TextBox _txtHeaderSubtitle;
        private TextBox _txtFooterNote;
        private CheckBox _chkAutoPrint;
        private CheckBox _chkShowQr;
        private Label _lblPrinterFeedback;
        private Button _btnCheckUpdate;
        private Label _lblUpdateStatus;
        private bool _updatePromptShown;
        private int _hydrateGeneration;
        private System.Windows.Forms.Timer _posDrawClockTimer;

        public bool LoggedOutToLogin { get; private set; }

        public MainPosForm(ApiClient api, HierarchyNode user, LocalConfig config)
        {
            _api = api;
            _user = user;
            _config = config;

            BuildUi();
            KeyPreview = true;
            KeyDown += OnGlobalKeyDown;
            Load += async delegate
            {
                await LoadInitialDataAsync();
                await CheckForUpdatesAsync(true);
            };

            _posDrawClockTimer = new System.Windows.Forms.Timer { Interval = 20000 };
            _posDrawClockTimer.Tick += delegate { RefreshOpenDrawsOnClockTick(); };
            _posDrawClockTimer.Start();
            FormClosed += delegate
            {
                if (_posDrawClockTimer != null)
                {
                    _posDrawClockTimer.Stop();
                    _posDrawClockTimer.Dispose();
                    _posDrawClockTimer = null;
                }
            };
        }

        private void BuildUi()
        {
            Text = "MHplay Taquilla — " + _user.name + " (" + _user.code + ")";
            StartPosition = FormStartPosition.CenterScreen;
            WindowState = FormWindowState.Maximized;
            MinimumSize = new Size(1000, 680);
            BackColor = Color.FromArgb(20, 23, 36);
            ForeColor = Theme.TextPrimary;
            Font = Theme.FontBody;
            Icon appIcon = Theme.LoadAppIcon();
            if (appIcon != null) Icon = appIcon;

            // Top Bar
            Panel topBar = new Panel
            {
                Dock = DockStyle.Top,
                Height = 58,
                BackColor = Color.FromArgb(27, 31, 48),
                Padding = new Padding(14, 8, 14, 8)
            };
            Controls.Add(topBar);

            PictureBox picLogo = new PictureBox
            {
                Size = new Size(40, 40),
                Location = new Point(14, 9),
                SizeMode = PictureBoxSizeMode.Zoom,
                BackColor = Color.FromArgb(27, 31, 48)
            };
            Image logo = Theme.LoadLogo();
            if (logo != null) picLogo.Image = logo;
            topBar.Controls.Add(picLogo);

            Label lblBrand = new Label
            {
                Text = "MHplay",
                Location = new Point(62, 6),
                AutoSize = true,
                Font = Theme.FontTitle,
                ForeColor = Theme.TextPrimary
            };
            topBar.Controls.Add(lblBrand);

            _lblAgency = new Label
            {
                Text = _user.name,
                Location = new Point(62, 32),
                AutoSize = true,
                MaximumSize = new Size(198, 20),
                AutoEllipsis = true,
                Font = Theme.FontSmall,
                ForeColor = Theme.EmeraldText
            };
            topBar.Controls.Add(_lblAgency);

            // Navigation tabs: Ventas | Reportes | Resultados | Herramientas
            _btnTabVender = CreateNavButton("Ventas", 270);
            _btnTabTickets = CreateNavButton("Reportes", 374);
            _btnTabResultados = CreateNavButton("Resultados", 482);
            _btnTabImpresora = CreateNavButton("Herramientas", 602);

            _btnTabVender.Click += delegate { SwitchTab("vender"); };
            _btnTabTickets.Click += async delegate { SwitchTab("tickets"); await RefreshTicketsAndReportAsync(); };
            _btnTabResultados.Click += async delegate { SwitchTab("resultados"); await RefreshResultsAsync(); };
            _btnTabImpresora.Click += delegate { SwitchTab("impresora"); };

            topBar.Controls.Add(_btnTabVender);
            topBar.Controls.Add(_btnTabTickets);
            topBar.Controls.Add(_btnTabResultados);
            topBar.Controls.Add(_btnTabImpresora);

            _btnSyncPos = Theme.CreateSecondaryButton("Sincronizar", 34);
            _btnSyncPos.Width = 108;
            _btnSyncPos.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            _btnSyncPos.Location = new Point(topBar.Width - 228, 12);
            _btnSyncPos.Click += async delegate { await SyncPosDataAsync(); };
            topBar.Controls.Add(_btnSyncPos);

            Button btnLogout = Theme.CreateDangerButton("Salir", 34);
            btnLogout.Width = 96;
            btnLogout.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            btnLogout.Location = new Point(topBar.Width - 112, 12);
            btnLogout.Click += async delegate
            {
                await _api.LogoutAsync();
                LoggedOutToLogin = true;
                Close();
            };
            topBar.Controls.Add(btnLogout);

            // Content host
            _panelContent = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(20, 23, 36),
                Padding = new Padding(10)
            };
            Controls.Add(_panelContent);
            _panelContent.BringToFront();

            BuildVenderView();
            BuildTicketsView();
            BuildResultadosView();
            BuildImpresoraView();

            SwitchTab("vender");
        }

        private Button CreateNavButton(string text, int x)
        {
            Button btn = new Button
            {
                Text = text,
                Location = new Point(x, 11),
                Height = 36,
                AutoSize = true,
                MinimumSize = new Size(94, 36),
                Padding = new Padding(10, 0, 10, 0),
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(27, 31, 48),
                ForeColor = Theme.TextSecondary,
                Font = Theme.FontBodyBold,
                Cursor = Cursors.Hand
            };
            btn.FlatAppearance.BorderColor = Color.FromArgb(48, 56, 82);
            btn.FlatAppearance.BorderSize = 1;
            return btn;
        }

        private void SwitchTab(string tab)
        {
            _viewVender.Visible = (tab == "vender");
            _viewTickets.Visible = (tab == "tickets");
            _viewResultados.Visible = (tab == "resultados");
            _viewImpresora.Visible = (tab == "impresora");

            SetNavActive(_btnTabVender, tab == "vender");
            SetNavActive(_btnTabTickets, tab == "tickets");
            SetNavActive(_btnTabResultados, tab == "resultados");
            SetNavActive(_btnTabImpresora, tab == "impresora");

            if (tab == "vender" && _txtQuickNumber != null)
            {
                _txtQuickNumber.Focus();
            }
        }

        private void SetNavActive(Button btn, bool active)
        {
            if (active)
            {
                btn.BackColor = Color.FromArgb(42, 48, 71);
                btn.ForeColor = Color.White;
                btn.FlatAppearance.BorderColor = Theme.IndigoAccent;
            }
            else
            {
                btn.BackColor = Color.FromArgb(27, 31, 48);
                btn.ForeColor = Theme.TextSecondary;
                btn.FlatAppearance.BorderColor = Color.FromArgb(48, 56, 82);
            }
        }

        // =====================================================================
        // TAB 1: VENTAS (3 COLUMNAS IDENTICAS A LA ESTRUCTURA SOLICITADA)
        // =====================================================================
        private void BuildVenderView()
        {
            _viewVender = new Panel { Dock = DockStyle.Fill, BackColor = Color.FromArgb(20, 23, 36) };
            _panelContent.Controls.Add(_viewVender);

            _posGrid = new TableLayoutPanel
            {
                Dock = DockStyle.Fill,
                ColumnCount = 3,
                RowCount = 1,
                BackColor = Color.FromArgb(20, 23, 36)
            };
            _posGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 34f));
            _posGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 34f));
            _posGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 32f));
            _posGrid.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
            _viewVender.Controls.Add(_posGrid);

            BuildLeftBoardColumn();
            BuildCenterDrawsColumn();
            BuildRightTicketColumn();
        }

        private void BuildLeftBoardColumn()
        {
            // Clean neutral card for Animalitos 0, 00, 1..36 (+ extras) or Triples Modes
            Panel leftCard = new Panel
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(0, 0, 6, 0),
                BackColor = Color.FromArgb(17, 23, 36),
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(6)
            };
            _posGrid.Controls.Add(leftCard, 0, 0);

            _panelAnimalBoardHost = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(17, 23, 36),
                Padding = new Padding(0),
                Margin = new Padding(0),
                Visible = true
            };
            leftCard.Controls.Add(_panelAnimalBoardHost);

            Panel boardHeader = new Panel
            {
                Dock = DockStyle.Top,
                Height = 24,
                BackColor = Color.FromArgb(22, 29, 46),
                Padding = new Padding(4, 0, 4, 0),
                Margin = new Padding(0, 0, 0, 4)
            };
            _lblBoardProductInfo = new Label
            {
                Dock = DockStyle.Fill,
                Text = "Tablero · 38 figuras",
                ForeColor = Theme.EmeraldText,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleLeft,
                AutoEllipsis = true
            };
            boardHeader.Controls.Add(_lblBoardProductInfo);
            _panelAnimalBoardHost.Controls.Add(boardHeader);

            // Top 0 & 00 Row
            _tblZeroRow = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                Height = 50,
                ColumnCount = 2,
                RowCount = 1,
                BackColor = Color.FromArgb(17, 23, 36),
                Margin = new Padding(0)
            };
            _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            _tblZeroRow.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
            _panelAnimalBoardHost.Controls.Add(_tblZeroRow);

            // Scrollable 3-column Animalitos Grid (1..36 + extras)
            _boardScrollHost = new Panel
            {
                Dock = DockStyle.Fill,
                AutoScroll = true,
                BackColor = Color.FromArgb(17, 23, 36),
                Padding = new Padding(0, 4, 0, 0)
            };
            _panelAnimalBoardHost.Controls.Add(_boardScrollHost);
            _boardScrollHost.BringToFront();

            _tblAnimals = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                AutoSize = true,
                ColumnCount = 3,
                BackColor = Color.FromArgb(17, 23, 36)
            };
            _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
            _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
            _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.34f));
            _boardScrollHost.Controls.Add(_tblAnimals);

            BuildTriplesHotkeysPanel(leftCard);
        }

        private void BuildTriplesHotkeysPanel(Panel leftCard)
        {
            _panelTriplesHotkeys = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(22, 20, 38),
                Padding = new Padding(8),
                Visible = false,
                AutoScroll = true
            };
            leftCard.Controls.Add(_panelTriplesHotkeys);

            Panel innerCard = new Panel
            {
                Dock = DockStyle.Top,
                AutoSize = true,
                BackColor = Color.FromArgb(22, 20, 38),
                Padding = new Padding(6)
            };
            innerCard.Paint += delegate(object s, PaintEventArgs pe)
            {
                if (innerCard.ClientSize.Width <= 4 || innerCard.ClientSize.Height <= 4) return;
                pe.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (Pen borderPen = new Pen(Color.FromArgb(72, 63, 114), 1.5f))
                using (GraphicsPath path = CreateRoundedPathRect(new Rectangle(1, 1, innerCard.ClientSize.Width - 3, innerCard.ClientSize.Height - 3), 10))
                {
                    pe.Graphics.DrawPath(borderPen, path);
                }
            };
            _panelTriplesHotkeys.Controls.Add(innerCard);

            TableLayoutPanel buttonsTbl = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                AutoSize = true,
                ColumnCount = 1,
                RowCount = 8,
                BackColor = Color.Transparent,
                Margin = new Padding(0),
                Padding = new Padding(2)
            };
            buttonsTbl.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
            innerCard.Controls.Add(buttonsTbl);

            _btnHotkeySerie = CreateHotkeyButton("Serie", "F2", "〜", delegate { ToggleTripleSpecialMode("serie"); });
            _btnHotkeyPermuta = CreateHotkeyButton("Permuta", "F3", "⇄", delegate { ToggleTripleSpecialMode("permuta"); });
            _btnHotkeyPuntaCola = CreateHotkeyButton("Punta y Cola", "F4", "◫", delegate { ToggleTripleSpecialMode("punta_cola"); });
            _btnHotkeyBarrida = CreateHotkeyButton("Barrida", "F6", "⇉", delegate { ToggleTripleSpecialMode("barrida"); });
            _btnHotkeyTerminalAuto = CreateHotkeyButton("Serie Term. Auto", "F7", "T.", delegate { ToggleTripleSpecialMode("terminal_auto"); });
            _btnHotkeyTerminalAuto.SubtitleText = "Inactivo (0XX..9XX)";
            _btnHotkeyTerminales = CreateHotkeyButton("Terminales (00-99)", "F9", "◎", delegate { ToggleTripleSpecialMode("terminales"); });
            _btnHotkeyExtremo = CreateHotkeyButton("Extremo", "F11", "⟷", delegate { ToggleTripleSpecialMode("extremo"); });

            TripleHotkeyButton[] btns = new TripleHotkeyButton[]
            {
                _btnHotkeySerie,
                _btnHotkeyPermuta,
                _btnHotkeyPuntaCola,
                _btnHotkeyBarrida,
                _btnHotkeyTerminalAuto,
                _btnHotkeyTerminales,
                _btnHotkeyExtremo
            };

            for (int i = 0; i < btns.Length; i++)
            {
                buttonsTbl.RowStyles.Add(new RowStyle(SizeType.Absolute, 58f));
                TripleHotkeyButton b = btns[i];
                b.Dock = DockStyle.Fill;
                b.Margin = new Padding(2, 3, 2, 3);
                buttonsTbl.Controls.Add(b, 0, i);
            }

            buttonsTbl.RowStyles.Add(new RowStyle(SizeType.Absolute, 36f));
            Panel footerRow = new Panel { Dock = DockStyle.Fill, BackColor = Color.Transparent };
            Label lblHint = new Label
            {
                Dock = DockStyle.Fill,
                Font = new Font("Segoe UI", 7.8f, FontStyle.Regular),
                ForeColor = Color.FromArgb(148, 163, 184),
                TextAlign = ContentAlignment.MiddleLeft,
                Text = "Atajo [F2..F11] o clic para modalidad · [F12] Vender"
            };
            Button btnNormal = new Button
            {
                Text = "Normal",
                Dock = DockStyle.Right,
                Width = 64,
                Margin = new Padding(0, 4, 0, 4),
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(30, 36, 56),
                ForeColor = Color.FromArgb(203, 213, 225),
                Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            btnNormal.FlatAppearance.BorderColor = Color.FromArgb(74, 66, 120);
            btnNormal.Click += delegate
            {
                _tripleSpecialMode = "";
                UpdateTripleHotkeysVisuals();
                UpdateQuickNumberPlaceholder();
                if (_txtQuickNumber != null) _txtQuickNumber.Focus();
            };
            footerRow.Controls.Add(lblHint);
            footerRow.Controls.Add(btnNormal);
            buttonsTbl.Controls.Add(footerRow, 0, 7);
        }

        private static GraphicsPath CreateRoundedPathRect(Rectangle rect, int radius)
        {
            GraphicsPath path = new GraphicsPath();
            int d = radius * 2;
            path.AddArc(rect.X, rect.Y, d, d, 180, 90);
            path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
            path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
            path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        private TripleHotkeyButton CreateHotkeyButton(string text, string hotkey, string icon, EventHandler onClick)
        {
            var btn = new TripleHotkeyButton
            {
                Text = text,
                HotkeyText = hotkey,
                IconSymbol = icon,
                Height = 50
            };
            if (onClick != null) btn.Click += onClick;
            return btn;
        }

        private List<string> ExtractTerminalsFromTriplesInPlay()
        {
            var result = new List<string>();
            var seen = new HashSet<string>();

            if (_plays != null)
            {
                foreach (DraftPlay p in _plays)
                {
                    if (p == null) continue;
                    bool isTriple = string.Equals(p.GameTypeCode, "TRIPLES", StringComparison.OrdinalIgnoreCase);
                    if (!isTriple)
                    {
                        LotteryProduct prod = _products.Find(delegate(LotteryProduct pr) { return pr.id == p.ProductId; });
                        if (prod != null && FormatHelpers.IsTripleProduct(prod) && !FormatHelpers.IsTripletaProduct(prod))
                        {
                            isTriple = true;
                        }
                    }
                    if (!isTriple) continue;

                    string num = (p.AnimalNumber ?? "").Trim();
                    if (num.Length == 3 && char.IsDigit(num[0]) && char.IsDigit(num[1]) && char.IsDigit(num[2]))
                    {
                        string term = num.Substring(1, 2);
                        if (seen.Add(term))
                        {
                            result.Add(term);
                        }
                    }
                }
            }

            if (result.Count == 0 && _txtQuickNumber != null && !string.IsNullOrWhiteSpace(_txtQuickNumber.Text))
            {
                string[] typedTokens = _txtQuickNumber.Text.Split(new char[] { ',', ' ', ';', '\t', '-' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (string rawTok in typedTokens)
                {
                    string num = rawTok.Trim();
                    if (num.Length == 3 && char.IsDigit(num[0]) && char.IsDigit(num[1]) && char.IsDigit(num[2]))
                    {
                        string term = num.Substring(1, 2);
                        if (seen.Add(term))
                        {
                            result.Add(term);
                        }
                    }
                }
            }

            return result;
        }

        private void ToggleTripleSpecialMode(string mode)
        {
            if (mode == "terminal_auto")
            {
                _terminalAutoActive = !_terminalAutoActive;
                if (_btnHotkeyTerminalAuto != null)
                {
                    _btnHotkeyTerminalAuto.SubtitleText = _terminalAutoActive ? "Activo (10 triples 0XX..9XX)" : "Inactivo (0XX..9XX)";
                    _btnHotkeyTerminalAuto.IsActiveMode = _terminalAutoActive;
                    _btnHotkeyTerminalAuto.Invalidate();
                }
                if (_terminalAutoActive)
                {
                    GenerateRandomTerminalAuto();
                }
                UpdateQuickNumberPlaceholder();
                if (_txtQuickNumber != null) _txtQuickNumber.Focus();
                return;
            }

            if (_tripleSpecialMode == mode)
            {
                _tripleSpecialMode = "";
            }
            else
            {
                _tripleSpecialMode = mode;
            }

            if (_tripleSpecialMode == "terminales" && _terminalAutoActive)
            {
                _terminalAutoActive = false;
            }

            UpdateTripleHotkeysVisuals();
            UpdateQuickNumberPlaceholder();

            if (_tripleSpecialMode == "terminales")
            {
                List<string> extracted = ExtractTerminalsFromTriplesInPlay();
                if (extracted.Count > 0)
                {
                    string joined = string.Join(",", extracted.ToArray());
                    if (_txtQuickNumber != null)
                    {
                        _txtQuickNumber.Text = joined;
                        _txtQuickNumber.SelectionStart = joined.Length;
                        _txtQuickNumber.SelectionLength = 0;
                    }
                    if (_lblPosFeedback != null)
                    {
                        _lblPosFeedback.ForeColor = Theme.EmeraldText;
                        _lblPosFeedback.Text = "[F9 Terminales] Terminales de tus triples en juego: " + joined + " · Presiona Enter o [+] para jugar como Terminal (60x).";
                    }
                }
                else
                {
                    if (_lblPosFeedback != null)
                    {
                        _lblPosFeedback.ForeColor = Theme.AmberText;
                        _lblPosFeedback.Text = "[F9 Terminales] Ingresa terminales de 2 digitos (ej: 34 o 25,35) o juega un triple primero.";
                    }
                }
            }

            if (_txtQuickNumber != null) _txtQuickNumber.Focus();
        }

        private void GenerateRandomTerminalAuto()
        {
            if (_txtQuickNumber == null) return;
            int r = _randomGen.Next(0, 100);
            _txtQuickNumber.Text = r.ToString("D2");
            _txtQuickNumber.SelectAll();
        }

        private void UpdateTripleHotkeysVisuals()
        {
            if (_btnHotkeySerie != null)
            {
                _btnHotkeySerie.IsActiveMode = (_tripleSpecialMode == "serie");
                _btnHotkeySerie.Invalidate();
            }
            if (_btnHotkeyPermuta != null)
            {
                _btnHotkeyPermuta.IsActiveMode = (_tripleSpecialMode == "permuta");
                _btnHotkeyPermuta.Invalidate();
            }
            if (_btnHotkeyPuntaCola != null)
            {
                _btnHotkeyPuntaCola.IsActiveMode = (_tripleSpecialMode == "punta_cola");
                _btnHotkeyPuntaCola.Invalidate();
            }
            if (_btnHotkeyBarrida != null)
            {
                _btnHotkeyBarrida.IsActiveMode = (_tripleSpecialMode == "barrida");
                _btnHotkeyBarrida.Invalidate();
            }
            if (_btnHotkeyTerminalAuto != null)
            {
                _btnHotkeyTerminalAuto.IsActiveMode = _terminalAutoActive;
                _btnHotkeyTerminalAuto.SubtitleText = _terminalAutoActive ? "Activo (10 triples 0XX..9XX)" : "Inactivo (0XX..9XX)";
                _btnHotkeyTerminalAuto.Invalidate();
            }
            if (_btnHotkeyTerminales != null)
            {
                _btnHotkeyTerminales.IsActiveMode = (_tripleSpecialMode == "terminales");
                _btnHotkeyTerminales.Invalidate();
            }
            if (_btnHotkeyExtremo != null)
            {
                _btnHotkeyExtremo.IsActiveMode = (_tripleSpecialMode == "extremo");
                _btnHotkeyExtremo.Invalidate();
            }
        }

        private void UpdateQuickNumberPlaceholder()
        {
            if (_lblPosFeedback == null) return;
            if (_centerMode == "terminales")
            {
                _lblPosFeedback.ForeColor = Theme.EmeraldText;
                _lblPosFeedback.Text = "Modalidad Terminales (00-99): Toca o escribe 2 digitos (ej: 34) para apostar al Terminal (60x).";
                return;
            }
            if (_centerMode != "triples")
            {
                _lblPosFeedback.ForeColor = Theme.EmeraldText;
                return;
            }

            if (_tripleSpecialMode == "permuta")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F3 Permuta] Ingresa 3 digitos (ej: 123) para generar todas sus combinaciones.";
            }
            else if (_tripleSpecialMode == "serie")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F2 Serie] Ingresa terminal 2 digitos (ej: 25 -> 025..925) o con comodin (ej: 1X4).";
            }
            else if (_tripleSpecialMode == "punta_cola")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F4 Punta y Cola] Ingresa 3 digitos (ej: 456) -> Punta (450..459) y Cola (056..956).";
            }
            else if (_tripleSpecialMode == "barrida")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F6 Barrida] Ingresa rango (ej: 100-110) o decena (ej: 12 -> 120..129).";
            }
            else if (_tripleSpecialMode == "terminales")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F9 Terminales] Apuesta 2 digitos al Terminal (60x) para el sorteo seleccionado (ej: 34 o 25,35).";
            }
            else if (_tripleSpecialMode == "extremo")
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(165, 180, 252);
                _lblPosFeedback.Text = "[F11 Extremo] Ingresa extremos (ej: 1 3 -> 103..193 o 1X3).";
            }
            else if (_terminalAutoActive)
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(52, 211, 153);
                _lblPosFeedback.Text = "[F7 Serie Term. Auto Activo] Genera 10 triples 0XX..9XX con el terminal aleatorio.";
            }
            else
            {
                _lblPosFeedback.ForeColor = Color.FromArgb(148, 163, 184);
                _lblPosFeedback.Text = "Triples: 3 digitos (234) = Triple · 2 digitos (34) = Terminal (60x). Vender con [F12].";
            }
        }

        private void UpdateSellButtonText()
        {
            if (_btnSellPrint == null) return;
            if (_centerMode == "triples")
            {
                _btnSellPrint.Text = (_printerSettings != null && _printerSettings.auto_print == 1)
                    ? "Vender e Imprimir (F12)"
                    : "Vender Ticket (F12)";
            }
            else
            {
                _btnSellPrint.Text = (_printerSettings != null && _printerSettings.auto_print == 1)
                    ? "Vender e Imprimir (F2 / F12)"
                    : "Vender Ticket (F2 / F12)";
            }
        }

        private void SubmitTripleSpecialEntry(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw))
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ingresa el numero para la modalidad seleccionada.";
                return;
            }

            var generatedTriples = new List<string>();
            string clean = raw.Trim().ToUpperInvariant();

            if (_tripleSpecialMode == "permuta")
            {
                string norm = clean;
                if (norm.Length == 1 || norm.Length == 2) norm = norm.PadLeft(3, '0');
                if (norm.Length != 3 || !char.IsDigit(norm[0]) || !char.IsDigit(norm[1]) || !char.IsDigit(norm[2]))
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Permuta requiere un numero de 3 digitos (ej: 123).";
                    return;
                }

                char[] arr = new char[] { norm[0], norm[1], norm[2] };
                var perms = new HashSet<string>();
                int[][] orders = new int[][]
                {
                    new int[] { 0, 1, 2 },
                    new int[] { 0, 2, 1 },
                    new int[] { 1, 0, 2 },
                    new int[] { 1, 2, 0 },
                    new int[] { 2, 0, 1 },
                    new int[] { 2, 1, 0 }
                };
                for (int i = 0; i < orders.Length; i++)
                {
                    string p = new string(new char[] { arr[orders[i][0]], arr[orders[i][1]], arr[orders[i][2]] });
                    perms.Add(p);
                }

                foreach (string p in perms)
                {
                    generatedTriples.Add(p);
                }
                generatedTriples.Sort(StringComparer.Ordinal);
            }
            else if (_tripleSpecialMode == "serie")
            {
                if (clean.Length == 3 && (clean[1] == 'X' || clean[1] == '-' || clean[1] == '*' || clean[1] == '?'))
                {
                    char c1 = clean[0];
                    char c3 = clean[2];
                    if (char.IsDigit(c1) && char.IsDigit(c3))
                    {
                        for (int d = 0; d <= 9; d++)
                        {
                            generatedTriples.Add(new string(new char[] { c1, (char)('0' + d), c3 }));
                        }
                    }
                }
                else if (clean.Length == 3 && (clean[0] == 'X' || clean[0] == '-' || clean[0] == '*' || clean[0] == '?'))
                {
                    char c2 = clean[1];
                    char c3 = clean[2];
                    if (char.IsDigit(c2) && char.IsDigit(c3))
                    {
                        for (int d = 0; d <= 9; d++)
                        {
                            generatedTriples.Add(new string(new char[] { (char)('0' + d), c2, c3 }));
                        }
                    }
                }
                else
                {
                    string terminal = clean;
                    if (terminal.Length == 3) terminal = terminal.Substring(1, 2);
                    else if (terminal.Length == 1) terminal = "0" + terminal;

                    if (terminal.Length == 2 && char.IsDigit(terminal[0]) && char.IsDigit(terminal[1]))
                    {
                        for (int d = 0; d <= 9; d++)
                        {
                            generatedTriples.Add(d.ToString() + terminal);
                        }
                    }
                    else
                    {
                        _lblPosFeedback.ForeColor = Theme.RoseText;
                        _lblPosFeedback.Text = "Serie requiere un terminal de 2 digitos (ej: 25 -> 025..925).";
                        return;
                    }
                }
            }
            else if (_tripleSpecialMode == "punta_cola")
            {
                string norm = clean;
                if (norm.Length == 1 || norm.Length == 2) norm = norm.PadLeft(3, '0');
                if (norm.Length != 3 || !char.IsDigit(norm[0]) || !char.IsDigit(norm[1]) || !char.IsDigit(norm[2]))
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Punta y Cola requiere un numero de 3 digitos (ej: 456).";
                    return;
                }

                string puntaPrefix = norm.Substring(0, 2);
                string colaSuffix = norm.Substring(1, 2);

                var unique = new HashSet<string>();
                for (int d = 0; d <= 9; d++)
                {
                    unique.Add(puntaPrefix + d.ToString());
                    unique.Add(d.ToString() + colaSuffix);
                }

                foreach (string t in unique)
                {
                    generatedTriples.Add(t);
                }
                generatedTriples.Sort(StringComparer.Ordinal);
            }
            else if (_tripleSpecialMode == "barrida")
            {
                if (clean.Contains("-") || clean.Contains(" ") || clean.Contains(".."))
                {
                    string[] parts = clean.Split(new char[] { '-', ' ', '.', '/' }, StringSplitOptions.RemoveEmptyEntries);
                    if (parts.Length >= 2)
                    {
                        int start, end;
                        if (int.TryParse(parts[0], out start) && int.TryParse(parts[1], out end))
                        {
                            if (start > end) { int tmp = start; start = end; end = tmp; }
                            if (end - start > 100)
                            {
                                _lblPosFeedback.ForeColor = Theme.RoseText;
                                _lblPosFeedback.Text = "El rango de la barrida no puede superar 100 triples.";
                                return;
                            }
                            for (int i = start; i <= end; i++)
                            {
                                if (i >= 0 && i <= 999)
                                {
                                    generatedTriples.Add(i.ToString("D3"));
                                }
                            }
                        }
                    }
                }
                else if (clean.Length == 2 && char.IsDigit(clean[0]) && char.IsDigit(clean[1]))
                {
                    for (int d = 0; d <= 9; d++)
                    {
                        generatedTriples.Add(clean + d.ToString());
                    }
                }
                else if (clean.Length == 1 && char.IsDigit(clean[0]))
                {
                    for (int d = 0; d <= 9; d++)
                    {
                        generatedTriples.Add(clean + "0" + d.ToString());
                    }
                }
                else
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Barrida requiere un rango (ej: 100-110) o decena (ej: 12).";
                    return;
                }
            }
            else if (_tripleSpecialMode == "terminales")
            {
                string[] termTokens = clean.Split(new char[] { ',', ' ', ';', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                if (termTokens.Length == 0)
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Terminales requiere al menos un numero de 2 digitos (ej: 25,35,98).";
                    return;
                }

                var uniqueTerms = new HashSet<string>();
                foreach (string rawTok in termTokens)
                {
                    string term = rawTok.Trim();
                    if (term.Length == 1 && char.IsDigit(term[0])) term = "0" + term;
                    else if (term.Length == 3 && char.IsDigit(term[0]) && char.IsDigit(term[1]) && char.IsDigit(term[2])) term = term.Substring(1, 2);

                    if (term.Length == 2 && char.IsDigit(term[0]) && char.IsDigit(term[1]))
                    {
                        if (uniqueTerms.Add(term))
                        {
                            generatedTriples.Add(term);
                        }
                    }
                    else
                    {
                        _lblPosFeedback.ForeColor = Theme.RoseText;
                        _lblPosFeedback.Text = "Terminal invalido (" + rawTok + "). Usa terminales de 2 digitos (ej: 25,35,98).";
                        return;
                    }
                }
            }
            else if (_tripleSpecialMode == "extremo")
            {
                char first = ' ';
                char last = ' ';
                if (clean.Length == 3 && (clean[1] == 'X' || clean[1] == '-' || clean[1] == '*' || clean[1] == ' ' || clean[1] == '?'))
                {
                    first = clean[0];
                    last = clean[2];
                }
                else if (clean.Length == 2 && char.IsDigit(clean[0]) && char.IsDigit(clean[1]))
                {
                    first = clean[0];
                    last = clean[1];
                }
                else if (clean.Contains(" "))
                {
                    string[] p = clean.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                    if (p.Length >= 2 && p[0].Length > 0 && p[1].Length > 0)
                    {
                        first = p[0][0];
                        last = p[1][0];
                    }
                }

                if (char.IsDigit(first) && char.IsDigit(last))
                {
                    for (int d = 0; d <= 9; d++)
                    {
                        generatedTriples.Add(new string(new char[] { first, (char)('0' + d), last }));
                    }
                }
                else
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Extremo requiere 2 digitos extremos (ej: 1 3 -> 103..193 o 1X3).";
                    return;
                }
            }

            if (generatedTriples.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "No se generaron combinaciones validas para " + raw;
                return;
            }

            if (_tripleSpecialMode == "terminales")
            {
                if (AddTerminalPlays(generatedTriples))
                {
                    _txtQuickNumber.Text = "";
                }
            }
            else
            {
                AddAnimalPlays(generatedTriples);
                _txtQuickNumber.Text = "";
            }

            if (_terminalAutoActive)
            {
                GenerateRandomTerminalAuto();
            }
            else
            {
                _txtQuickNumber.Focus();
            }
        }

        private void BuildCenterDrawsColumn()
        {
            Panel centerCard = new Panel
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(3, 0, 3, 0),
                BackColor = Color.FromArgb(30, 34, 53),
                BorderStyle = BorderStyle.FixedSingle
            };
            _posGrid.Controls.Add(centerCard, 1, 0);

            // Top Entry Strip (No. / Monto / +) using TableLayoutPanel so nothing clips
            Panel entryHeader = new Panel
            {
                Dock = DockStyle.Top,
                Height = 62,
                BackColor = Color.FromArgb(28, 92, 88),
                Padding = new Padding(8, 12, 8, 12)
            };
            entryHeader.Paint += delegate(object s, PaintEventArgs pe)
            {
                if (entryHeader.ClientRectangle.Width <= 0 || entryHeader.ClientRectangle.Height <= 0) return;
                using (LinearGradientBrush br = new LinearGradientBrush(
                    entryHeader.ClientRectangle,
                    Color.FromArgb(35, 50, 77),
                    Color.FromArgb(29, 142, 93),
                    LinearGradientMode.Horizontal))
                {
                    pe.Graphics.FillRectangle(br, entryHeader.ClientRectangle);
                }
            };
            centerCard.Controls.Add(entryHeader);

            TableLayoutPanel entryTbl = new TableLayoutPanel
            {
                Dock = DockStyle.Fill,
                ColumnCount = 5,
                RowCount = 1,
                BackColor = Color.Transparent
            };
            entryTbl.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            entryTbl.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            entryTbl.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            entryTbl.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
            entryTbl.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 48f));
            entryTbl.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
            entryHeader.Controls.Add(entryTbl);

            Label lblNo = new Label
            {
                Text = "No.:",
                AutoSize = true,
                Anchor = AnchorStyles.Left,
                Margin = new Padding(0, 0, 4, 0),
                Font = Theme.FontBodyBold,
                ForeColor = Color.White,
                BackColor = Color.Transparent
            };
            entryTbl.Controls.Add(lblNo, 0, 0);

            _txtQuickNumber = new TextBox
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(0, 3, 8, 3),
                BackColor = Color.FromArgb(37, 42, 66),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Consolas", 13f, FontStyle.Bold)
            };
            _txtQuickNumber.KeyDown += delegate(object s, KeyEventArgs ke)
            {
                if (ke.KeyCode == Keys.Enter)
                {
                    ke.SuppressKeyPress = true;
                    SubmitQuickEntry();
                }
            };
            entryTbl.Controls.Add(_txtQuickNumber, 1, 0);

            Label lblMonto = new Label
            {
                Text = "Monto:",
                AutoSize = true,
                Anchor = AnchorStyles.Left,
                Margin = new Padding(0, 0, 4, 0),
                Font = Theme.FontBodyBold,
                ForeColor = Color.White,
                BackColor = Color.Transparent
            };
            entryTbl.Controls.Add(lblMonto, 2, 0);

            _txtAmount = new TextBox
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(0, 3, 8, 3),
                Text = "20",
                BackColor = Color.FromArgb(37, 42, 66),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Consolas", 13f, FontStyle.Bold)
            };
            _txtAmount.TextChanged += delegate { UpdateComboBuilderUi(); };
            _txtAmount.KeyDown += delegate(object s, KeyEventArgs ke)
            {
                if (ke.KeyCode == Keys.Enter)
                {
                    ke.SuppressKeyPress = true;
                    SubmitQuickEntry();
                }
            };
            entryTbl.Controls.Add(_txtAmount, 3, 0);

            Button btnPlus = new Button
            {
                Text = "+",
                Dock = DockStyle.Fill,
                Margin = new Padding(0),
                FlatStyle = FlatStyle.Flat,
                BackColor = Theme.Emerald,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 16f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            btnPlus.FlatAppearance.BorderSize = 0;
            btnPlus.Click += delegate { SubmitQuickEntry(); };
            entryTbl.Controls.Add(btnPlus, 4, 0);

            // Filter Strip (Todos + Animalitos/Triples/Tripleta/Otros + M/T/N + Fecha + Loteria)
            Panel filterStrip = new Panel
            {
                Dock = DockStyle.Top,
                Height = 108,
                BackColor = Color.FromArgb(37, 41, 64),
                Padding = new Padding(8, 6, 8, 6)
            };
            centerCard.Controls.Add(filterStrip);
            filterStrip.BringToFront();

            Panel filterRow1 = new Panel { Dock = DockStyle.Top, Height = 34, BackColor = Color.Transparent };
            filterStrip.Controls.Add(filterRow1);

            _chkAllDraws = new CheckBox
            {
                Text = "Todos",
                Location = new Point(0, 6),
                AutoSize = true,
                ForeColor = Color.White,
                Font = Theme.FontSmall
            };
            _chkAllDraws.CheckedChanged += delegate { if (!_suppressDrawEvents) ToggleAllDrawsFromCheckbox(); };
            filterRow1.Controls.Add(_chkAllDraws);

            FlowLayoutPanel modeFlow = new FlowLayoutPanel
            {
                Location = new Point(58, 2),
                Height = 30,
                Width = 306,
                Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                FlowDirection = FlowDirection.LeftToRight,
                WrapContents = false,
                BackColor = Color.Transparent,
                Margin = new Padding(0),
                Padding = new Padding(0)
            };
            filterRow1.Controls.Add(modeFlow);

            _btnModeAnimalitos = CreateModePill("Animalitos", 64, true);
            _btnModeTriples = CreateModePill("Triples", 48, false);
            _btnModeTerminales = CreateModePill("Terminales", 70, false);
            _btnModeTerminales.Visible = false;
            _btnModeTripleta = CreateModePill("Tripleta", 56, false);
            _btnModeOtros = CreateModePill("Otros", 44, false);
            _btnModeOtros.Visible = false;

            _btnModeAnimalitos.Click += delegate { SetCenterMode("animalitos"); };
            _btnModeTriples.Click += delegate { SetCenterMode("triples"); };
            _btnModeTerminales.Click += delegate { SetCenterMode("terminales"); };
            _btnModeTripleta.Click += delegate { SetCenterMode("tripleta"); };
            _btnModeOtros.Click += delegate { SetCenterMode("otros"); };

            modeFlow.Controls.Add(_btnModeAnimalitos);
            modeFlow.Controls.Add(_btnModeTriples);
            modeFlow.Controls.Add(_btnModeTerminales);
            modeFlow.Controls.Add(_btnModeTripleta);
            modeFlow.Controls.Add(_btnModeOtros);

            Panel filterRow2 = new Panel { Dock = DockStyle.Top, Height = 30, BackColor = Color.Transparent };
            filterStrip.Controls.Add(filterRow2);
            filterRow2.BringToFront();

            _chkPeriodM = new CheckBox { Text = "M", Location = new Point(2, 6), AutoSize = true, ForeColor = Color.White, Font = Theme.FontSmall };
            _chkPeriodT = new CheckBox { Text = "T", Location = new Point(44, 6), AutoSize = true, ForeColor = Color.White, Font = Theme.FontSmall };
            _chkPeriodN = new CheckBox { Text = "N", Location = new Point(84, 6), AutoSize = true, ForeColor = Color.White, Font = Theme.FontSmall };

            _chkPeriodM.CheckedChanged += delegate { if (!_suppressDrawEvents) TogglePeriod("M", _chkPeriodM.Checked); };
            _chkPeriodT.CheckedChanged += delegate { if (!_suppressDrawEvents) TogglePeriod("T", _chkPeriodT.Checked); };
            _chkPeriodN.CheckedChanged += delegate { if (!_suppressDrawEvents) TogglePeriod("N", _chkPeriodN.Checked); };

            filterRow2.Controls.Add(_chkPeriodM);
            filterRow2.Controls.Add(_chkPeriodT);
            filterRow2.Controls.Add(_chkPeriodN);

            Button btnClearDraws = new Button
            {
                Text = "Limpiar",
                Location = new Point(122, 4),
                Height = 22,
                Width = 64,
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(70, 24, 38),
                ForeColor = Color.FromArgb(253, 164, 175),
                Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            btnClearDraws.FlatAppearance.BorderColor = Color.FromArgb(244, 63, 94);
            btnClearDraws.FlatAppearance.BorderSize = 1;
            btnClearDraws.Click += delegate
            {
                _suppressDrawEvents = true;
                _selectedDrawKeys.Clear();
                _chkPeriodM.Checked = false;
                _chkPeriodT.Checked = false;
                _chkPeriodN.Checked = false;
                if (_chkAllDraws != null) _chkAllDraws.Checked = false;
                foreach (CheckBox chk in _drawCheckboxes.Values)
                {
                    if (chk != null && chk.Enabled) chk.Checked = false;
                }
                foreach (GroupUiRef grp in _groupRefs.Values)
                {
                    SyncGroupHeaderVisuals(grp);
                }
                _suppressDrawEvents = false;
                SyncGlobalDrawCheckboxes();
                UpdateComboBuilderUi();
                RenderAnimalBoard();
            };
            filterRow2.Controls.Add(btnClearDraws);

            _dtpPosDate = new DateTimePicker
            {
                Dock = DockStyle.Right,
                Width = 112,
                Format = DateTimePickerFormat.Custom,
                CustomFormat = "yyyy-MM-dd",
                Font = new Font("Consolas", 9f),
                Value = GetCaracasNow().Date,
                Visible = false
            };
            _dtpPosDate.ValueChanged += async delegate { await ReloadPosDrawsAsync(); };
            filterRow2.Controls.Add(_dtpPosDate);

            Panel filterRow3 = new Panel { Dock = DockStyle.Top, Height = 32, BackColor = Color.Transparent, Padding = new Padding(0, 4, 0, 0) };
            filterStrip.Controls.Add(filterRow3);
            filterRow3.BringToFront();

            Label lblLotFilter = new Label
            {
                Text = "Lotería:",
                Dock = DockStyle.Left,
                Width = 58,
                TextAlign = ContentAlignment.MiddleLeft,
                ForeColor = Theme.TextSecondary,
                Font = Theme.FontSmall
            };
            filterRow3.Controls.Add(lblLotFilter);

            _cmbFilterLottery = new ComboBox
            {
                Dock = DockStyle.Fill,
                DropDownStyle = ComboBoxStyle.DropDownList,
                BackColor = Color.FromArgb(23, 26, 43),
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 9f)
            };
            _cmbFilterLottery.SelectedIndexChanged += delegate
            {
                if (!_suppressDrawEvents)
                {
                    ProductFilterItem sel = _cmbFilterLottery.SelectedItem as ProductFilterItem;
                    if (sel != null && sel.Id > 0)
                    {
                        _lastInteractedProductId = sel.Id;
                    }
                    RenderDrawChecklist();
                    RenderAnimalBoard();
                }
            };
            filterRow3.Controls.Add(_cmbFilterLottery);
            _cmbFilterLottery.BringToFront();

            // Tripleta / Multi-selection Builder Panel (docked below filterStrip)
            _panelComboBuilder = new Panel
            {
                Dock = DockStyle.Top,
                Height = 142,
                BackColor = Color.FromArgb(23, 28, 46),
                Padding = new Padding(8, 6, 8, 6),
                Visible = false
            };
            centerCard.Controls.Add(_panelComboBuilder);
            _panelComboBuilder.BringToFront();

            Panel comboTopRow = new Panel { Dock = DockStyle.Top, Height = 24, BackColor = Color.Transparent };
            _panelComboBuilder.Controls.Add(comboTopRow);

            _lblComboTitle = new Label
            {
                Text = "Armar Tripleta (0/3)",
                Location = new Point(0, 3),
                AutoSize = true,
                Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                ForeColor = Theme.AmberText
            };
            comboTopRow.Controls.Add(_lblComboTitle);

            _btnComboClear = new Button
            {
                Text = "Limpiar",
                Dock = DockStyle.Right,
                Width = 68,
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.Transparent,
                ForeColor = Theme.RoseText,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                Cursor = Cursors.Hand,
                Visible = false
            };
            _btnComboClear.FlatAppearance.BorderSize = 0;
            _btnComboClear.Click += delegate
            {
                _comboSlots.Clear();
                UpdateComboBuilderUi();
                RenderAnimalBoard();
            };
            comboTopRow.Controls.Add(_btnComboClear);

            _tblComboSlots = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                Height = 46,
                ColumnCount = 3,
                RowCount = 1,
                BackColor = Color.Transparent,
                Margin = new Padding(0, 4, 0, 4)
            };
            _tblComboSlots.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
            _panelComboBuilder.Controls.Add(_tblComboSlots);
            _tblComboSlots.BringToFront();

            _lblComboStats = new Label
            {
                Dock = DockStyle.Top,
                Height = 20,
                Font = new Font("Segoe UI", 8f),
                ForeColor = Theme.TextSecondary,
                TextAlign = ContentAlignment.MiddleLeft,
                Text = ""
            };
            _panelComboBuilder.Controls.Add(_lblComboStats);
            _lblComboStats.BringToFront();

            _btnAddCombo = Theme.CreatePrimaryButton("Agregar Tripleta al Ticket", 32);
            _btnAddCombo.Dock = DockStyle.Bottom;
            _btnAddCombo.Enabled = false;
            _btnAddCombo.Click += delegate
            {
                if (AddComboPlays(new List<string>(_comboSlots), null))
                {
                    _txtQuickNumber.Focus();
                }
            };
            _panelComboBuilder.Controls.Add(_btnAddCombo);

            // Bottom 4 Action Buttons: RESULTADOS | ANULA | PAGAR | TRAER
            TableLayoutPanel bottomBar = new TableLayoutPanel
            {
                Dock = DockStyle.Bottom,
                Height = 64,
                ColumnCount = 4,
                RowCount = 1,
                BackColor = Color.FromArgb(23, 26, 43),
                Padding = new Padding(6)
            };
            for (int i = 0; i < 4; i++) bottomBar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25f));
            centerCard.Controls.Add(bottomBar);

            AddCenterBottomBtn(bottomBar, 0, "RESULTADOS", Theme.BlueAction, async delegate
            {
                SwitchTab("resultados");
                await RefreshResultsAsync();
            });
            AddCenterBottomBtn(bottomBar, 1, "ANULA", Color.FromArgb(44, 51, 77), delegate { OpenVoidDialog(); });
            AddCenterBottomBtn(bottomBar, 2, "PAGAR", Color.FromArgb(44, 51, 77), delegate { OpenVerifyPayDialog(); });
            AddCenterBottomBtn(bottomBar, 3, "TRAER", Theme.BlueAction, delegate { OpenBringTicketDialog(); });

            // Scrollable Checklist of Draws (Grouped sequentially by Product)
            _drawsScrollHost = new Panel
            {
                Dock = DockStyle.Fill,
                AutoScroll = true,
                BackColor = Color.FromArgb(30, 34, 53),
                Padding = new Padding(8, 6, 8, 6)
            };
            centerCard.Controls.Add(_drawsScrollHost);
            _drawsScrollHost.BringToFront();
        }

        private Button CreateModePill(string text, int width, bool active)
        {
            Button b = new Button
            {
                Text = text,
                Margin = new Padding(0, 2, 3, 0),
                Height = 25,
                Width = width,
                FlatStyle = FlatStyle.Flat,
                BackColor = active ? Theme.IndigoAccent : Color.FromArgb(37, 41, 64),
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            b.FlatAppearance.BorderColor = Theme.IndigoAccent;
            b.FlatAppearance.BorderSize = 1;
            return b;
        }

        private void AddCenterBottomBtn(TableLayoutPanel parent, int col, string text, Color bg, EventHandler click)
        {
            Button b = new Button
            {
                Text = text,
                Dock = DockStyle.Fill,
                Margin = new Padding(2),
                FlatStyle = FlatStyle.Flat,
                BackColor = bg,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            b.FlatAppearance.BorderColor = Color.FromArgb(72, 82, 118);
            b.FlatAppearance.BorderSize = 1;
            b.Click += click;
            parent.Controls.Add(b, col, 0);
        }

        private void BuildRightTicketColumn()
        {
            Panel rightCard = new Panel
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(6, 0, 0, 0),
                BackColor = Color.FromArgb(24, 28, 44),
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(8)
            };
            _posGrid.Controls.Add(rightCard, 2, 0);

            // Top TICKET + Currency + F8 + Limpiar
            Panel head = new Panel { Dock = DockStyle.Top, Height = 34, BackColor = Color.FromArgb(24, 28, 44) };
            rightCard.Controls.Add(head);

            Label lblTicket = new Label
            {
                Text = "TICKET",
                Location = new Point(2, 6),
                AutoSize = true,
                Font = Theme.FontHeading,
                ForeColor = Color.FromArgb(129, 140, 248)
            };
            head.Controls.Add(lblTicket);

            _cmbCurrency = new ComboBox
            {
                Location = new Point(78, 5),
                Width = 62,
                DropDownStyle = ComboBoxStyle.DropDownList,
                BackColor = Color.FromArgb(18, 21, 33),
                ForeColor = Color.White,
                Font = Theme.FontSmall
            };
            _cmbCurrency.Items.AddRange(new object[] { "Bs.", "$" });
            _cmbCurrency.SelectedIndex = 0;
            _cmbCurrency.SelectedIndexChanged += delegate
            {
                RefreshSlipGrid();
            };
            head.Controls.Add(_cmbCurrency);

            _btnReprintLast = Theme.CreateSecondaryButton("F8", 26);
            _btnReprintLast.Width = 44;
            _btnReprintLast.Location = new Point(150, 3);
            _btnReprintLast.Enabled = false;
            _btnReprintLast.Click += delegate { ReprintLastTicket(); };
            head.Controls.Add(_btnReprintLast);

            Button btnClearSlip = Theme.CreateDangerButton("Limpiar", 26);
            btnClearSlip.Width = 72;
            btnClearSlip.Location = new Point(200, 3);
            btnClearSlip.Click += delegate
            {
                _plays.Clear();
                RefreshSlipGrid();
                RenderAnimalBoard();
            };
            head.Controls.Add(btnClearSlip);
            head.Resize += delegate
            {
                btnClearSlip.Left = Math.Max(150, head.ClientSize.Width - btnClearSlip.Width - 2);
                _btnReprintLast.Left = btnClearSlip.Left - _btnReprintLast.Width - 6;
            };

            // Gradient TOTAL / JUGADAS Banner
            _bannerTotal = new Panel
            {
                Dock = DockStyle.Top,
                Height = 52,
                Margin = new Padding(0, 4, 0, 6),
                BackColor = Color.FromArgb(14, 106, 211)
            };
            _bannerTotal.Paint += delegate(object s, PaintEventArgs pe)
            {
                if (_bannerTotal.ClientRectangle.Width <= 0 || _bannerTotal.ClientRectangle.Height <= 0) return;
                using (LinearGradientBrush br = new LinearGradientBrush(
                    _bannerTotal.ClientRectangle,
                    Color.FromArgb(14, 106, 211),
                    Color.FromArgb(18, 165, 113),
                    LinearGradientMode.Horizontal))
                {
                    pe.Graphics.FillRectangle(br, _bannerTotal.ClientRectangle);
                }
            };
            rightCard.Controls.Add(_bannerTotal);
            _bannerTotal.BringToFront();

            _lblTotalBanner = new Label
            {
                Text = "TOTAL: Bs. 0,00",
                Location = new Point(10, 14),
                AutoSize = true,
                BackColor = Color.Transparent,
                ForeColor = Color.White,
                Font = new Font("Consolas", 12.5f, FontStyle.Bold)
            };
            _bannerTotal.Controls.Add(_lblTotalBanner);

            _lblJugadasCount = new Label
            {
                Text = "JUGADAS: 0",
                Location = new Point(210, 16),
                AutoSize = true,
                BackColor = Color.Transparent,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 9f, FontStyle.Bold)
            };
            _bannerTotal.Controls.Add(_lblJugadasCount);
            _bannerTotal.Resize += delegate
            {
                _lblJugadasCount.Left = Math.Max(_lblTotalBanner.Right + 8, _bannerTotal.ClientSize.Width - _lblJugadasCount.Width - 10);
            };

            // Footer with feedback and Sell CTA
            Panel slipFooter = new Panel
            {
                Dock = DockStyle.Bottom,
                Height = 94,
                BackColor = Color.FromArgb(18, 21, 33),
                Padding = new Padding(6)
            };
            rightCard.Controls.Add(slipFooter);

            _lblPosFeedback = new Label
            {
                Location = new Point(6, 4),
                Size = new Size(slipFooter.ClientSize.Width - 12, 34),
                Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                Font = Theme.FontSmall,
                ForeColor = Theme.EmeraldText,
                Text = ""
            };
            slipFooter.Controls.Add(_lblPosFeedback);

            _btnSellPrint = Theme.CreatePrimaryButton("Vender e Imprimir (F2)", 44);
            _btnSellPrint.Dock = DockStyle.Bottom;
            _btnSellPrint.Font = Theme.FontHeading;
            _btnSellPrint.Click += async delegate { await SellTicketAsync(); };
            slipFooter.Controls.Add(_btnSellPrint);

            // Slip DataGridView
            _gridSlip = new DataGridView { Dock = DockStyle.Fill };
            Theme.StyleDataGrid(_gridSlip);
            _gridSlip.Columns.Add("colPlay", "Jugada");
            _gridSlip.Columns.Add("colDraw", "Sorteo");
            _gridSlip.Columns.Add("colAmt", "Apuesta");
            _gridSlip.Columns["colPlay"].FillWeight = 44;
            _gridSlip.Columns["colDraw"].FillWeight = 32;
            _gridSlip.Columns["colAmt"].FillWeight = 24;
            _gridSlip.Columns["colAmt"].DefaultCellStyle.Alignment = DataGridViewContentAlignment.MiddleRight;
            _gridSlip.CellDoubleClick += delegate(object s, DataGridViewCellEventArgs ce)
            {
                if (ce.RowIndex >= 0 && ce.RowIndex < _plays.Count)
                {
                    _plays.RemoveAt(ce.RowIndex);
                    RefreshSlipGrid();
                    RenderAnimalBoard();
                }
            };
            rightCard.Controls.Add(_gridSlip);
            _gridSlip.BringToFront();
        }

        // =====================================================================
        // TAB 2: MIS TICKETS Y CUADRE DE CAJA
        // =====================================================================
        private void BuildTicketsView()
        {
            _viewTickets = new Panel { Dock = DockStyle.Fill, BackColor = Theme.BgCanvas };
            _panelContent.Controls.Add(_viewTickets);

            Panel filterBar = new Panel { Dock = DockStyle.Top, Height = 54, BackColor = Theme.BgSurface, Padding = new Padding(10) };
            _viewTickets.Controls.Add(filterBar);

            filterBar.Controls.Add(new Label { Text = "Desde:", Location = new Point(10, 15), AutoSize = true, ForeColor = Theme.TextSecondary });
            _dtpRepFrom = new DateTimePicker { Location = new Point(66, 12), Width = 128, Format = DateTimePickerFormat.Custom, CustomFormat = "yyyy-MM-dd", Font = Theme.FontMono };
            filterBar.Controls.Add(_dtpRepFrom);

            filterBar.Controls.Add(new Label { Text = "Hasta:", Location = new Point(204, 15), AutoSize = true, ForeColor = Theme.TextSecondary });
            _dtpRepTo = new DateTimePicker { Location = new Point(256, 12), Width = 128, Format = DateTimePickerFormat.Custom, CustomFormat = "yyyy-MM-dd", Font = Theme.FontMono };
            filterBar.Controls.Add(_dtpRepTo);

            _cmbStatus = new ComboBox
            {
                Location = new Point(398, 12),
                Width = 175,
                DropDownStyle = ComboBoxStyle.DropDownList,
                BackColor = Theme.BgInput,
                ForeColor = Theme.TextPrimary,
                Font = Theme.FontSmall
            };
            _cmbStatus.Items.AddRange(new object[]
            {
                "vendidos|Todos Vendidos",
                "premiado|Premiados",
                "pendiente|Pendientes",
                "pagado|Pagados",
                "anulado|Anulados"
            });
            _cmbStatus.SelectedIndex = 0;
            filterBar.Controls.Add(_cmbStatus);

            _txtTicketSearch = Theme.CreateTextBox(true);
            _txtTicketSearch.Location = new Point(584, 12);
            _txtTicketSearch.Width = 180;
            filterBar.Controls.Add(_txtTicketSearch);

            Button btnBuscar = Theme.CreatePrimaryButton("Consultar", 32);
            btnBuscar.Width = 105;
            btnBuscar.Location = new Point(774, 11);
            btnBuscar.Click += async delegate { await RefreshTicketsAndReportAsync(); };
            filterBar.Controls.Add(btnBuscar);

            TableLayoutPanel kpiRow = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                Height = 82,
                ColumnCount = 5,
                RowCount = 1,
                BackColor = Theme.BgCanvas,
                Padding = new Padding(0, 8, 0, 8)
            };
            for (int i = 0; i < 5; i++)
            {
                kpiRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 20f));
            }
            _viewTickets.Controls.Add(kpiRow);
            kpiRow.BringToFront();

            _lblKpiVentas = AddKpiCard(kpiRow, 0, "Ventas Brutas", Theme.TextPrimary);
            _lblKpiComision = AddKpiCard(kpiRow, 1, "Comision", Theme.TextPrimary);
            _lblKpiPremios = AddKpiCard(kpiRow, 2, "Premios Generados", Theme.AmberText);
            _lblKpiPorPagar = AddKpiCard(kpiRow, 3, "Premios Por Pagar", Theme.RoseText);
            _lblKpiNeto = AddKpiCard(kpiRow, 4, "Balance Neto", Theme.EmeraldText);

            Panel bottomActions = new Panel { Dock = DockStyle.Bottom, Height = 50, BackColor = Theme.BgSurface, Padding = new Padding(10, 8, 10, 8) };
            _viewTickets.Controls.Add(bottomActions);

            Button btnReprint = Theme.CreateSecondaryButton("Reimprimir Seleccionado", 34);
            btnReprint.Width = 195;
            btnReprint.Location = new Point(10, 8);
            btnReprint.Click += delegate
            {
                Ticket t = GetSelectedTicketRow();
                if (t == null) return;
                TryPrintWithFeedback(t, true);
            };
            bottomActions.Controls.Add(btnReprint);

            Button btnPay = Theme.CreatePrimaryButton("Pagar Premio Seleccionado", 34);
            btnPay.Width = 215;
            btnPay.Location = new Point(216, 8);
            btnPay.Click += async delegate
            {
                Ticket t = GetSelectedTicketRow();
                if (t == null) return;
                if (t.status != "premiado")
                {
                    MessageBox.Show("Solo se pueden pagar tickets en estado Premiado.", "MHplay", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                try
                {
                    Ticket paid = await _api.PayTicketAsync(t.id);
                    MessageBox.Show("Premio pagado: " + FormatHelpers.FormatMoney(paid.total_prize, paid.currency), "Pago Confirmado", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    await RefreshTicketsAndReportAsync();
                }
                catch (Exception ex)
                {
                    MessageBox.Show(ex.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            };
            bottomActions.Controls.Add(btnPay);

            Button btnPrintReport = Theme.CreatePrimaryButton("Imprimir Reporte", 34);
            btnPrintReport.Width = 150;
            btnPrintReport.Location = new Point(438, 8);
            btnPrintReport.Click += delegate
            {
                try
                {
                    string fromDate = _dtpRepFrom.Value.ToString("yyyy-MM-dd");
                    string toDate = _dtpRepTo.Value.ToString("yyyy-MM-dd");
                    double gross = 0;
                    double net = 0;
                    int soldCount = 0;
                    foreach (Ticket tk in _loadedTickets)
                    {
                        if (tk.status != "anulado")
                        {
                            soldCount++;
                            gross += tk.total_amount;
                            net += tk.total_amount;
                        }
                    }
                    SalesReportResponse currentRep = new SalesReportResponse {
                        from = fromDate,
                        to = toDate,
                        summary = new ReportSummary {
                            tickets_sold = soldCount,
                            gross_sales = gross,
                            net_profit = net
                        }
                    };
                    ThermalPrinter.PrintReport(currentRep, _printerSettings, _config);
                    MessageBox.Show("Reporte enviado a la impresora térmica.", "MHplay", MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
                catch (Exception ex)
                {
                    MessageBox.Show(ex.Message, "Error de Impresión", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            };
            bottomActions.Controls.Add(btnPrintReport);

            Button btnVoid = Theme.CreateDangerButton("Anular Ticket Pendiente", 34);
            btnVoid.Width = 195;
            btnVoid.Location = new Point(442, 8);
            btnVoid.Click += async delegate
            {
                Ticket t = GetSelectedTicketRow();
                if (t == null) return;
                if (t.status != "pendiente")
                {
                    MessageBox.Show("Solo se pueden anular tickets en estado Pendiente.", "MHplay", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                if (MessageBox.Show("¿Seguro que deseas anular el ticket " + t.serial + "?", "Confirmar Anulacion", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes)
                {
                    return;
                }
                try
                {
                    await _api.VoidTicketAsync(t.id, "Anulado desde Taquilla Windows");
                    await RefreshTicketsAndReportAsync();
                }
                catch (Exception ex)
                {
                    MessageBox.Show(ex.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            };
            bottomActions.Controls.Add(btnVoid);

            _gridTickets = new DataGridView { Dock = DockStyle.Fill };
            Theme.StyleDataGrid(_gridTickets);
            _gridTickets.Columns.Add("colSerial", "Serial");
            _gridTickets.Columns.Add("colPin", "PIN");
            _gridTickets.Columns.Add("colDate", "Fecha");
            _gridTickets.Columns.Add("colSummary", "Jugadas");
            _gridTickets.Columns.Add("colBet", "Apostado");
            _gridTickets.Columns.Add("colPrize", "Premio");
            _gridTickets.Columns.Add("colStatus", "Estado");
            _viewTickets.Controls.Add(_gridTickets);
            _gridTickets.BringToFront();
        }

        private Label AddKpiCard(TableLayoutPanel parent, int col, string title, Color valueColor)
        {
            Panel card = new Panel
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(4, 0, 4, 0),
                BackColor = Theme.BgCard,
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(10, 6, 10, 6)
            };
            Label lTitle = new Label { Text = title, Location = new Point(10, 8), AutoSize = true, Font = Theme.FontSmall, ForeColor = Theme.TextMuted };
            Label lVal = new Label { Text = "Bs. 0,00", Location = new Point(10, 30), AutoSize = true, Font = Theme.FontHeading, ForeColor = valueColor };
            card.Controls.Add(lTitle);
            card.Controls.Add(lVal);
            parent.Controls.Add(card, col, 0);
            return lVal;
        }

        // =====================================================================
        // TAB 3: RESULTADOS OFICIALES (MISMO FORMATO DE BANCA)
        // =====================================================================
        private static DateTime GetCaracasNow()
        {
            return DateTime.UtcNow.AddHours(-4);
        }

        private void BuildResultadosView()
        {
            _viewResultados = new Panel { Dock = DockStyle.Fill, BackColor = Theme.BgCanvas };
            _panelContent.Controls.Add(_viewResultados);

            Panel bar = new Panel
            {
                Dock = DockStyle.Top,
                Height = 56,
                BackColor = Theme.BgSurface,
                Padding = new Padding(12, 10, 12, 10)
            };
            bar.Paint += delegate(object sender, PaintEventArgs e)
            {
                using (Pen pen = new Pen(Theme.BorderSubtle))
                {
                    e.Graphics.DrawLine(pen, 0, bar.Height - 1, bar.Width, bar.Height - 1);
                }
            };
            _viewResultados.Controls.Add(bar);

            _dtpResDate = new DateTimePicker
            {
                Location = new Point(12, 13),
                Width = 128,
                Format = DateTimePickerFormat.Custom,
                CustomFormat = "yyyy-MM-dd",
                Font = Theme.FontMono,
                Value = GetCaracasNow().Date
            };
            _dtpResDate.ValueChanged += async delegate
            {
                if (_suppressResultsEvents || !_viewResultados.Visible) return;
                await RefreshResultsAsync();
            };
            bar.Controls.Add(_dtpResDate);

            _cmbResProduct = new ComboBox
            {
                Location = new Point(148, 13),
                Width = 225,
                DropDownStyle = ComboBoxStyle.DropDownList,
                BackColor = Theme.BgInput,
                ForeColor = Theme.TextPrimary,
                Font = Theme.FontSmall
            };
            _cmbResProduct.Items.Add(new ProductFilterItem { Id = 0, Name = "Todos los Productos" });
            _cmbResProduct.SelectedIndex = 0;
            _cmbResProduct.SelectedIndexChanged += delegate
            {
                if (_suppressResultsEvents) return;
                PopulateResultsTimeFilter("");
                RenderResultsGrouped();
            };
            bar.Controls.Add(_cmbResProduct);

            _cmbResTime = new ComboBox
            {
                Location = new Point(382, 13),
                Width = 180,
                DropDownStyle = ComboBoxStyle.DropDownList,
                BackColor = Theme.BgInput,
                ForeColor = Theme.TextPrimary,
                Font = Theme.FontSmall
            };
            _cmbResTime.Items.Add(new TimeFilterItem { Value = "", Label = "Todos los Horarios" });
            _cmbResTime.SelectedIndex = 0;
            _cmbResTime.SelectedIndexChanged += delegate
            {
                if (_suppressResultsEvents) return;
                RenderResultsGrouped();
            };
            bar.Controls.Add(_cmbResTime);

            Button btnLoadRes = Theme.CreatePrimaryButton("Buscar", 32);
            btnLoadRes.Width = 105;
            btnLoadRes.Location = new Point(570, 12);
            btnLoadRes.Click += async delegate { await RefreshResultsAsync(); };
            bar.Controls.Add(btnLoadRes);

            Label lblResSearch = new Label
            {
                Text = "Buscar:",
                AutoSize = true,
                ForeColor = Theme.TextSecondary,
                Font = Theme.FontSmall
            };
            bar.Controls.Add(lblResSearch);

            _txtResSearch = Theme.CreateTextBox(false);
            _txtResSearch.Width = 200;
            _txtResSearch.Font = Theme.FontSmall;
            _txtResSearch.TextChanged += delegate
            {
                if (_suppressResultsEvents) return;
                RenderResultsGrouped();
            };
            bar.Controls.Add(_txtResSearch);

            bar.Resize += delegate
            {
                int rightX = Math.Max(736, bar.ClientSize.Width - _txtResSearch.Width - 14);
                _txtResSearch.Location = new Point(rightX, 14);
                lblResSearch.Location = new Point(rightX - 54, 17);
            };
            int initRightX = Math.Max(736, bar.ClientSize.Width - _txtResSearch.Width - 14);
            _txtResSearch.Location = new Point(initRightX, 14);
            lblResSearch.Location = new Point(initRightX - 54, 17);

            Panel resultsWrapper = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = Theme.BgCanvas,
                Padding = new Padding(14)
            };
            _viewResultados.Controls.Add(resultsWrapper);
            resultsWrapper.BringToFront();

            Panel resultsCard = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(8, 14, 20),
                BorderStyle = BorderStyle.FixedSingle
            };
            resultsWrapper.Controls.Add(resultsCard);

            Panel cardHeader = new Panel
            {
                Dock = DockStyle.Top,
                Height = 44,
                BackColor = Color.FromArgb(16, 24, 33)
            };
            cardHeader.Paint += delegate(object sender, PaintEventArgs e)
            {
                using (Pen pen = new Pen(Theme.BorderSubtle))
                {
                    e.Graphics.DrawLine(pen, 0, cardHeader.Height - 1, cardHeader.Width, cardHeader.Height - 1);
                }
            };
            resultsCard.Controls.Add(cardHeader);

            _lblResultsHeaderTitle = new Label
            {
                Text = "Resultados Ganadores para el " + GetCaracasNow().ToString("yyyy-MM-dd"),
                Location = new Point(16, 11),
                AutoSize = true,
                Font = Theme.FontHeading,
                ForeColor = Theme.TextPrimary
            };
            cardHeader.Controls.Add(_lblResultsHeaderTitle);

            _lblResultsTotalCount = new Label
            {
                Text = "0 sorteos",
                AutoSize = false,
                Width = 130,
                Height = 22,
                TextAlign = ContentAlignment.MiddleRight,
                Anchor = AnchorStyles.Top | AnchorStyles.Right,
                Location = new Point(cardHeader.Width - 146, 11),
                Font = Theme.FontSmall,
                ForeColor = Theme.TextMuted
            };
            cardHeader.Controls.Add(_lblResultsTotalCount);

            _resultsScrollHost = new DoubleBufferedPanel
            {
                Dock = DockStyle.Fill,
                AutoScroll = true,
                BackColor = Color.FromArgb(8, 14, 20)
            };
            _resultsScrollHost.SizeChanged += delegate
            {
                int targetW = Math.Max(320, _resultsScrollHost.ClientSize.Width);
                foreach (Control ctrl in _resultsScrollHost.Controls)
                {
                    if (ctrl.Width != targetW)
                    {
                        ctrl.Width = targetW;
                    }
                }
            };
            resultsCard.Controls.Add(_resultsScrollHost);
            _resultsScrollHost.BringToFront();
        }

        // =====================================================================
        // TAB 4: HERRAMIENTAS (IMPRESORA TERMICA)
        // =====================================================================
        private void BuildImpresoraView()
        {
            _viewImpresora = new Panel { Dock = DockStyle.Fill, BackColor = Theme.BgCanvas, AutoScroll = true };
            _panelContent.Controls.Add(_viewImpresora);

            Panel card = new Panel
            {
                Location = new Point(16, 16),
                Size = new Size(680, 520),
                BackColor = Theme.BgSurface,
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(20)
            };
            _viewImpresora.Controls.Add(card);

            Label lblH = new Label { Text = "Configuracion de Impresora Termica (58mm / 80mm)", Location = new Point(20, 16), AutoSize = true, Font = Theme.FontTitle, ForeColor = Theme.TextPrimary };
            card.Controls.Add(lblH);

            int y = 62;
            AddFieldLabel(card, "Impresora instalada en Windows:", 20, y);
            _cmbPrinter = new ComboBox { Location = new Point(260, y - 3), Width = 390, DropDownStyle = ComboBoxStyle.DropDownList, BackColor = Theme.BgInput, ForeColor = Theme.TextPrimary, Font = Theme.FontSmall };
            foreach (string p in ThermalPrinter.GetInstalledPrinters())
            {
                _cmbPrinter.Items.Add(p);
            }
            if (_cmbPrinter.Items.Count > 0)
            {
                int idx = _cmbPrinter.FindStringExact(_config.PrinterName ?? "");
                _cmbPrinter.SelectedIndex = idx >= 0 ? idx : 0;
            }
            card.Controls.Add(_cmbPrinter);

            y += 42;
            AddFieldLabel(card, "Motor de Impresion Silenciosa:", 20, y);
            _cmbPrintMode = new ComboBox { Location = new Point(260, y - 3), Width = 390, DropDownStyle = ComboBoxStyle.DropDownList, BackColor = Theme.BgInput, ForeColor = Theme.TextPrimary, Font = Theme.FontSmall };
            _cmbPrintMode.Items.Add("ESC/POS Directo RAW (Mas rapido, sin dialogo)");
            _cmbPrintMode.Items.Add("Windows GDI Silencioso (Compatible con cualquier impresora)");
            _cmbPrintMode.SelectedIndex = _config.UseRawEscPos ? 0 : 1;
            card.Controls.Add(_cmbPrintMode);

            y += 42;
            AddFieldLabel(card, "Ancho de Papel:", 20, y);
            _cmbPaperWidth = new ComboBox { Location = new Point(260, y - 3), Width = 170, DropDownStyle = ComboBoxStyle.DropDownList, BackColor = Theme.BgInput, ForeColor = Theme.TextPrimary, Font = Theme.FontSmall };
            _cmbPaperWidth.Items.AddRange(new object[] { "58mm", "80mm" });
            _cmbPaperWidth.SelectedIndex = 0;
            card.Controls.Add(_cmbPaperWidth);

            AddFieldLabel(card, "Copias:", 450, y);
            _cmbCopies = new ComboBox { Location = new Point(515, y - 3), Width = 135, DropDownStyle = ComboBoxStyle.DropDownList, BackColor = Theme.BgInput, ForeColor = Theme.TextPrimary, Font = Theme.FontSmall };
            _cmbCopies.Items.AddRange(new object[] { "1", "2", "3" });
            _cmbCopies.SelectedIndex = 0;
            card.Controls.Add(_cmbCopies);

            y += 42;
            AddFieldLabel(card, "Encabezado del Ticket:", 20, y);
            _txtHeaderTitle = Theme.CreateTextBox(false);
            _txtHeaderTitle.Location = new Point(260, y - 3);
            _txtHeaderTitle.Width = 390;
            card.Controls.Add(_txtHeaderTitle);

            y += 42;
            AddFieldLabel(card, "Subtitulo / Agencia:", 20, y);
            _txtHeaderSubtitle = Theme.CreateTextBox(false);
            _txtHeaderSubtitle.Location = new Point(260, y - 3);
            _txtHeaderSubtitle.Width = 390;
            card.Controls.Add(_txtHeaderSubtitle);

            y += 42;
            AddFieldLabel(card, "Nota al pie del Ticket:", 20, y);
            _txtFooterNote = Theme.CreateTextBox(false);
            _txtFooterNote.Location = new Point(260, y - 3);
            _txtFooterNote.Width = 390;
            card.Controls.Add(_txtFooterNote);

            y += 46;
            _chkAutoPrint = new CheckBox { Text = "Imprimir automaticamente al vender (F2)", Location = new Point(260, y), AutoSize = true, ForeColor = Theme.TextPrimary, Checked = true };
            card.Controls.Add(_chkAutoPrint);

            y += 30;
            _chkShowQr = new CheckBox { Text = "Incluir codigo de verificacion en el pie", Location = new Point(260, y), AutoSize = true, ForeColor = Theme.TextPrimary, Checked = true };
            card.Controls.Add(_chkShowQr);

            y += 46;
            Button btnSavePr = Theme.CreatePrimaryButton("Guardar Configuracion", 38);
            btnSavePr.Width = 210;
            btnSavePr.Location = new Point(20, y);
            btnSavePr.Click += async delegate { await SavePrinterSettingsAsync(); };
            card.Controls.Add(btnSavePr);

            Button btnTestPr = Theme.CreateSecondaryButton("Imprimir Ticket de Prueba", 38);
            btnTestPr.Width = 220;
            btnTestPr.Location = new Point(244, y);
            btnTestPr.Click += delegate { PrintTestTicket(); };
            card.Controls.Add(btnTestPr);

            _lblPrinterFeedback = new Label
            {
                Location = new Point(20, y + 48),
                Size = new Size(630, 34),
                Font = Theme.FontSmall,
                ForeColor = Theme.EmeraldText,
                Text = ""
            };
            card.Controls.Add(_lblPrinterFeedback);

            Panel updateCard = new Panel
            {
                Location = new Point(16, 550),
                Size = new Size(680, 142),
                BackColor = Theme.BgSurface,
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(20)
            };
            _viewImpresora.Controls.Add(updateCard);

            Label lblUpdH = new Label
            {
                Text = "Actualizaciones del Programa (Instalador)",
                Location = new Point(20, 14),
                AutoSize = true,
                Font = Theme.FontHeading,
                ForeColor = Theme.TextPrimary
            };
            updateCard.Controls.Add(lblUpdH);

            Label lblCurrVer = new Label
            {
                Text = "Version instalada: v" + BuildInfo.AppVersion + "  |  Estacion fija: " + (_config.DeviceId ?? ""),
                Location = new Point(20, 44),
                Size = new Size(640, 20),
                Font = Theme.FontSmall,
                ForeColor = Theme.TextSecondary
            };
            updateCard.Controls.Add(lblCurrVer);

            _btnCheckUpdate = Theme.CreateSecondaryButton("Buscar Actualizacion", 36);
            _btnCheckUpdate.Width = 210;
            _btnCheckUpdate.Location = new Point(20, 74);
            _btnCheckUpdate.Click += async delegate { await CheckForUpdatesAsync(false); };
            updateCard.Controls.Add(_btnCheckUpdate);

            _lblUpdateStatus = new Label
            {
                Location = new Point(244, 74),
                Size = new Size(416, 44),
                Font = Theme.FontSmall,
                ForeColor = Theme.TextMuted,
                Text = "Verifica si existe un instalador mas reciente en GitHub Releases."
            };
            updateCard.Controls.Add(_lblUpdateStatus);
        }

        private void AddFieldLabel(Control parent, string text, int x, int y)
        {
            parent.Controls.Add(new Label { Text = text, Location = new Point(x, y), AutoSize = true, Font = Theme.FontSmall, ForeColor = Theme.TextSecondary });
        }

        // =====================================================================
        // DATA LOADING & UNIFIED DRAWS LOGIC
        // =====================================================================
        private bool ProductMatchesMode(LotteryProduct p, string mode)
        {
            if (p == null) return false;
            if (mode == "tripleta") return FormatHelpers.IsTripletaProduct(p);
            if (mode == "triples") return FormatHelpers.IsTripleProduct(p) && !FormatHelpers.IsTripletaProduct(p);
            if (mode == "terminales") return FormatHelpers.IsTerminalProduct(p) && !FormatHelpers.IsTripletaProduct(p) && !FormatHelpers.IsTripleProduct(p);
            if (mode == "animalitos")
            {
                return !FormatHelpers.IsTripletaProduct(p) &&
                       !FormatHelpers.IsTripleProduct(p) &&
                       !FormatHelpers.IsTerminalProduct(p) &&
                       string.Equals(FormatHelpers.GetProductGameTypeCode(p), "ANIMALITOS", StringComparison.OrdinalIgnoreCase);
            }
            return !FormatHelpers.IsTripletaProduct(p) &&
                   !FormatHelpers.IsTripleProduct(p) &&
                   !FormatHelpers.IsTerminalProduct(p) &&
                   !string.Equals(FormatHelpers.GetProductGameTypeCode(p), "ANIMALITOS", StringComparison.OrdinalIgnoreCase);
        }

        private void PopulateProductFilterCombo()
        {
            _suppressDrawEvents = true;
            _cmbFilterLottery.Items.Clear();
            _cmbFilterLottery.Items.Add(new ProductFilterItem { Id = 0, Name = "Todas las loterías" });

            var modeProds = _products.FindAll(delegate(LotteryProduct p) { return ProductMatchesMode(p, _centerMode); });
            modeProds.Sort(delegate(LotteryProduct a, LotteryProduct b)
            {
                return string.Compare(a.name ?? "", b.name ?? "", CultureInfo.GetCultureInfo("es-ES"), CompareOptions.IgnoreCase);
            });
            foreach (LotteryProduct p in modeProds)
            {
                _cmbFilterLottery.Items.Add(new ProductFilterItem { Id = p.id, Name = p.name });
            }
            if (_cmbFilterLottery.Items.Count > 0)
            {
                _cmbFilterLottery.SelectedIndex = 0;
            }
            _suppressDrawEvents = false;
        }

        private async Task<HierarchyNode> SafeRefreshUserAsync(bool forceRefresh = false)
        {
            try { return await _api.RefreshCurrentUserAsync(_user.id, forceRefresh); }
            catch { return null; }
        }

        private async Task<List<TopeJugada>> SafeGetTopesAsync(bool forceRefresh = false)
        {
            try { return await _api.GetTopesAsync(forceRefresh); }
            catch { return new List<TopeJugada>(); }
        }

        private async Task<ServerPrinterSettings> SafeGetPrinterSettingsAsync(bool forceRefresh = false)
        {
            try { return await _api.GetPrinterSettingsAsync(forceRefresh); }
            catch { return new ServerPrinterSettings(); }
        }

        private async Task<Dictionary<string, bool>> SafeGetPermissionsAsync(bool forceRefresh = false)
        {
            try { return await _api.GetMyPermissionsAsync(forceRefresh); }
            catch { return null; }
        }

        private async Task<List<DrawResult>> SafeGetDrawsAsync(string dateIso, bool forceRefresh = false)
        {
            try { return await _api.GetDrawsAsync(dateIso, forceRefresh); }
            catch { return new List<DrawResult>(); }
        }

        private async Task HydrateProductAnimalsInBackgroundAsync(int generation)
        {
            if (_products == null || _products.Count == 0) return;

            LotteryProduct activeBoard = GetActiveBoardProduct();
            int activeId = activeBoard != null ? activeBoard.id : 0;

            var queue = new List<LotteryProduct>();
            foreach (LotteryProduct p in _products)
            {
                if (p == null || p.animals == null || p.animals.Count == 0) continue;
                bool needsHydration = false;
                foreach (AnimalitoEntry a in p.animals)
                {
                    if (a != null && a.has_image && string.IsNullOrWhiteSpace(a.image_url))
                    {
                        needsHydration = true;
                        break;
                    }
                }
                if (needsHydration)
                {
                    if (p.id == activeId) queue.Insert(0, p);
                    else queue.Add(p);
                }
            }

            foreach (LotteryProduct prod in queue)
            {
                if (IsDisposed || generation != _hydrateGeneration) return;
                try
                {
                    List<AnimalitoEntry> fullAnimals = await _api.GetProductAnimalsAsync(prod.id);
                    if (IsDisposed || generation != _hydrateGeneration) return;
                    if (fullAnimals != null && fullAnimals.Count > 0)
                    {
                        prod.animals = fullAnimals;
                        LotteryProduct currentBoard = GetActiveBoardProduct();
                        if (currentBoard != null && currentBoard.id == prod.id && _centerMode != "triples")
                        {
                            RenderAnimalBoard();
                        }
                    }
                }
                catch
                {
                    // Silent best-effort background hydration
                }
            }
        }

        private async Task LoadInitialDataAsync(bool forceRefresh = false)
        {
            try
            {
                _hydrateGeneration++;
                int myGen = _hydrateGeneration;
                if (_lblPosFeedback != null && string.IsNullOrWhiteSpace(_lblPosFeedback.Text))
                {
                    _lblPosFeedback.ForeColor = Theme.TextSecondary;
                    _lblPosFeedback.Text = "Cargando productos y sorteos...";
                }

                string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");

                Task<HierarchyNode> userTask = SafeRefreshUserAsync(forceRefresh);
                Task<List<LotteryProduct>> prodsTask = _api.GetProductsLiteAsync(forceRefresh);
                Task<List<TopeJugada>> topesTask = SafeGetTopesAsync(forceRefresh);
                Task<ServerPrinterSettings> printerTask = SafeGetPrinterSettingsAsync(forceRefresh);
                Task<Dictionary<string, bool>> permsTask = SafeGetPermissionsAsync(forceRefresh);
                Task<List<DrawResult>> drawsTask = SafeGetDrawsAsync(dateIso, forceRefresh);

                await Task.WhenAll(userTask, prodsTask, topesTask, printerTask, permsTask, drawsTask);
                if (IsDisposed) return;

                HierarchyNode refreshedUser = userTask.Result;
                if (refreshedUser != null)
                {
                    _user = refreshedUser;
                    Text = "MHplay Taquilla — " + _user.name + " (" + _user.code + ")";
                }

                List<LotteryProduct> allProds = prodsTask.Result ?? new List<LotteryProduct>();
                _products = allProds.FindAll(delegate(LotteryProduct p) { return p.active == 1; });
                _topes = topesTask.Result ?? new List<TopeJugada>();
                _printerSettings = printerTask.Result ?? new ServerPrinterSettings();

                Dictionary<string, bool> perms = permsTask.Result;
                bool allowUsd;
                _canSellDollars = !(perms != null && perms.TryGetValue("act_vender_dolares", out allowUsd) && !allowUsd);

                _todayDraws = drawsTask.Result ?? new List<DrawResult>();

                ApplyCurrencyPermission();
                ApplyPrinterSettingsToForm();

                bool hasTerminales = _products.Exists(delegate(LotteryProduct p) { return ProductMatchesMode(p, "terminales"); });
                bool hasOthers = _products.Exists(delegate(LotteryProduct p) { return ProductMatchesMode(p, "otros"); });
                if (_btnModeTerminales != null) _btnModeTerminales.Visible = hasTerminales;
                _btnModeOtros.Visible = hasOthers;

                PopulateProductFilterCombo();
                PopulateResultsFilters();
                RebuildDrawOptionsList();
                RenderDrawChecklist();
                UpdateComboBuilderUi();
                RenderAnimalBoard();
                RefreshSlipGrid();

                if (_lblPosFeedback != null && _lblPosFeedback.Text == "Cargando productos y sorteos...")
                {
                    _lblPosFeedback.Text = "";
                }

                Task bgHydrate = HydrateProductAnimalsInBackgroundAsync(myGen);
            }
            catch (Exception ex)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Error cargando datos: " + ex.Message;
            }
        }

        private async Task SyncPosDataAsync()
        {
            if (_btnSyncPos != null)
            {
                _btnSyncPos.Enabled = false;
                _btnSyncPos.Text = "Sincronizando...";
            }
            try
            {
                await LoadInitialDataAsync(true);
                if (_lblPosFeedback != null)
                {
                    _lblPosFeedback.ForeColor = Theme.EmeraldText;
                    _lblPosFeedback.Text = "Productos, cupos y horarios sincronizados correctamente.";
                }
            }
            finally
            {
                if (_btnSyncPos != null)
                {
                    _btnSyncPos.Enabled = true;
                    _btnSyncPos.Text = "Sincronizar";
                }
            }
        }

        private void ApplyCurrencyPermission()
        {
            if (_cmbCurrency == null) return;
            string current = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
            _cmbCurrency.Items.Clear();
            _cmbCurrency.Items.Add("Bs.");
            if (_canSellDollars)
            {
                _cmbCurrency.Items.Add("$");
                _cmbCurrency.Enabled = true;
                _cmbCurrency.SelectedIndex = (current == "$") ? 1 : 0;
            }
            else
            {
                _cmbCurrency.SelectedIndex = 0;
                _cmbCurrency.Enabled = false;
            }
        }

        private void ApplyPrinterSettingsToForm()
        {
            if (_printerSettings == null) return;
            _cmbPaperWidth.SelectedIndex = (_printerSettings.paper_width == "80mm") ? 1 : 0;
            int copyIdx = _cmbCopies.FindStringExact(_printerSettings.copies.ToString());
            _cmbCopies.SelectedIndex = copyIdx >= 0 ? copyIdx : 0;
            _txtHeaderTitle.Text = _printerSettings.header_title ?? "MHPLAY TAQUILLA";
            _txtHeaderSubtitle.Text = _printerSettings.header_subtitle ?? "Taquilla Oficial de Animalitos";
            _txtFooterNote.Text = _printerSettings.footer_note ?? "Conserve su ticket. Valido por 3 dias.";
            _chkAutoPrint.Checked = _printerSettings.auto_print == 1;
            _chkShowQr.Checked = _printerSettings.show_qr == 1;
        }

        private async Task ReloadPosDrawsAsync()
        {
            try
            {
                string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
                _todayDraws = await _api.GetDrawsAsync(dateIso);
            }
            catch
            {
                _todayDraws = new List<DrawResult>();
            }
            RebuildDrawOptionsList();
            RenderDrawChecklist();
            UpdateComboBuilderUi();
        }

        private static bool IsDrawClosedByTime(string dateIso, string drawTime, int closeMinutesBefore)
        {
            DateTime caracasNow = GetCaracasNow();
            string todayCaracasIso = caracasNow.ToString("yyyy-MM-dd");
            int dateCmp = string.CompareOrdinal(dateIso ?? "", todayCaracasIso);
            if (dateCmp < 0) return true;
            if (dateCmp > 0) return false;

            if (string.IsNullOrWhiteSpace(drawTime)) return true;
            string[] parts = drawTime.Trim().Split(':');
            int h = 0;
            int m = 0;
            if (parts.Length < 2 || !int.TryParse(parts[0], out h) || !int.TryParse(parts[1], out m))
            {
                return false;
            }
            DateTime drawDt = caracasNow.Date.AddHours(h).AddMinutes(m);
            int closeMins = closeMinutesBefore > 0 ? closeMinutesBefore : 0;
            return caracasNow >= drawDt.AddMinutes(-closeMins);
        }

        private void RefreshOpenDrawsOnClockTick()
        {
            if (_viewVender == null || !_viewVender.Visible || _products.Count == 0) return;

            var prevOpen = new HashSet<string>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (!opt.Closed) prevOpen.Add(opt.Key);
            }

            RebuildDrawOptionsList();

            var nextOpen = new HashSet<string>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (!opt.Closed) nextOpen.Add(opt.Key);
            }

            if (!prevOpen.SetEquals(nextOpen))
            {
                RenderDrawChecklist();
                UpdateComboBuilderUi();
                RenderAnimalBoard();
            }
        }

        private void RebuildDrawOptionsList()
        {
            string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
            var closedKeys = new HashSet<string>();
            foreach (DrawResult d in _todayDraws)
            {
                if (d.draw_date == dateIso)
                {
                    closedKeys.Add(d.product_id + "__" + d.draw_time);
                }
            }

            _allDrawOptions = new List<DrawOption>();
            foreach (LotteryProduct prod in _products)
            {
                foreach (string t in prod.draw_times)
                {
                    string key = prod.id + "__" + t;
                    int h = 12;
                    string[] parts = t.Split(':');
                    if (parts.Length > 0) int.TryParse(parts[0], out h);
                    string period = h < 12 ? "M" : (h < 18 ? "T" : "N");
                    bool timeClosed = IsDrawClosedByTime(dateIso, t, prod.close_minutes_before);
                    bool refClosed = prod.producto_referencia_id.HasValue &&
                                     closedKeys.Contains(prod.producto_referencia_id.Value + "__" + t);

                    _allDrawOptions.Add(new DrawOption
                    {
                        Key = key,
                        Product = prod,
                        DrawTime = t,
                        Period = period,
                        Closed = closedKeys.Contains(key) || refClosed || timeClosed
                    });
                }
            }

            // Group sequentially by product name ASC, then draw time ASC
            CultureInfo esInfo = CultureInfo.GetCultureInfo("es-ES");
            _allDrawOptions.Sort(delegate(DrawOption a, DrawOption b)
            {
                int nameCmp = string.Compare(a.Product.name ?? "", b.Product.name ?? "", esInfo, CompareOptions.IgnoreCase);
                if (nameCmp != 0) return nameCmp;
                int idCmp = a.Product.id.CompareTo(b.Product.id);
                if (idCmp != 0) return idCmp;
                return string.CompareOrdinal(a.DrawTime, b.DrawTime);
            });

            // Mantener solo selecciones explícitas del usuario (vacío por defecto)
            var validSelected = new HashSet<string>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (!opt.Closed && _selectedDrawKeys.Contains(opt.Key) && ProductMatchesMode(opt.Product, _centerMode))
                {
                    validSelected.Add(opt.Key);
                }
            }
            _selectedDrawKeys.Clear();
            foreach (string k in validSelected) _selectedDrawKeys.Add(k);
        }

        private void SetCenterMode(string mode)
        {
            _centerMode = mode;
            _btnModeAnimalitos.BackColor = (mode == "animalitos") ? Theme.IndigoAccent : Color.FromArgb(37, 41, 64);
            _btnModeTriples.BackColor = (mode == "triples") ? Theme.IndigoAccent : Color.FromArgb(37, 41, 64);
            if (_btnModeTerminales != null)
            {
                _btnModeTerminales.BackColor = (mode == "terminales") ? Theme.IndigoAccent : Color.FromArgb(37, 41, 64);
            }
            _btnModeTripleta.BackColor = (mode == "tripleta") ? Color.FromArgb(217, 119, 6) : Color.FromArgb(37, 41, 64);
            _btnModeOtros.BackColor = (mode == "otros") ? Theme.IndigoAccent : Color.FromArgb(37, 41, 64);

            if (_panelAnimalBoardHost != null && _panelTriplesHotkeys != null)
            {
                if (mode == "triples")
                {
                    _panelAnimalBoardHost.Visible = false;
                    _panelTriplesHotkeys.Visible = true;
                    _panelTriplesHotkeys.BringToFront();
                    _panelTriplesHotkeys.PerformLayout();
                    UpdateTripleHotkeysVisuals();
                }
                else
                {
                    _panelTriplesHotkeys.Visible = false;
                    _panelAnimalBoardHost.Visible = true;
                    _panelAnimalBoardHost.BringToFront();
                    _panelAnimalBoardHost.PerformLayout();
                    _tripleSpecialMode = "";
                }
            }

            if (mode != "tripleta")
            {
                _comboSlots.Clear();
            }

            _suppressDrawEvents = true;
            _chkPeriodM.Checked = false;
            _chkPeriodT.Checked = false;
            _chkPeriodN.Checked = false;
            _suppressDrawEvents = false;

            PopulateProductFilterCombo();

            // Mantener solo selecciones que el usuario haya hecho explícitamente (sin forzar sorteo)
            var kept = new HashSet<string>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (!opt.Closed && ProductMatchesMode(opt.Product, mode) && _selectedDrawKeys.Contains(opt.Key))
                {
                    kept.Add(opt.Key);
                }
            }
            _selectedDrawKeys.Clear();
            foreach (string k in kept) _selectedDrawKeys.Add(k);

            RenderDrawChecklist();
            UpdateComboBuilderUi();
            RenderAnimalBoard();
            UpdateSellButtonText();
            UpdateQuickNumberPlaceholder();
        }

        private List<DrawOption> GetVisibleDrawOptions()
        {
            int filterProdId = 0;
            ProductFilterItem filterItem = _cmbFilterLottery.SelectedItem as ProductFilterItem;
            if (filterItem != null)
            {
                filterProdId = filterItem.Id;
            }

            var visible = new List<DrawOption>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (opt.Closed) continue;
                if (!ProductMatchesMode(opt.Product, _centerMode)) continue;
                if (filterProdId > 0 && opt.Product.id != filterProdId) continue;
                visible.Add(opt);
            }
            return visible;
        }

        private void SyncGroupHeaderVisuals(GroupUiRef grp)
        {
            if (grp == null) return;
            int selCount = 0;
            foreach (string k in grp.OpenKeys)
            {
                if (_selectedDrawKeys.Contains(k)) selCount++;
            }
            bool allSelected = grp.OpenKeys.Count > 0 && selCount == grp.OpenKeys.Count;
            _suppressDrawEvents = true;
            grp.HeaderChk.Checked = allSelected;
            _suppressDrawEvents = false;
            grp.CountLbl.Text = "· " + selCount + "/" + grp.OpenKeys.Count;
            grp.TodoBtn.Text = allSelected ? "Quitar todo" : "Todo";
        }

        private void SyncGlobalDrawCheckboxes()
        {
            List<DrawOption> visible = GetVisibleDrawOptions();
            int openTotal = 0;
            int openSelected = 0;
            foreach (DrawOption opt in visible)
            {
                if (opt.Closed) continue;
                openTotal++;
                if (_selectedDrawKeys.Contains(opt.Key)) openSelected++;
            }
            _suppressDrawEvents = true;
            _chkAllDraws.Checked = openTotal > 0 && openSelected == openTotal;
            _suppressDrawEvents = false;
        }

        private void RenderDrawChecklist()
        {
            _drawsScrollHost.SuspendLayout();
            _drawsScrollHost.Controls.Clear();
            _drawCheckboxes.Clear();
            _groupRefs.Clear();

            List<DrawOption> visible = GetVisibleDrawOptions();

            if (visible.Count == 0)
            {
                Label emptyLbl = new Label
                {
                    Location = new Point(8, 12),
                    Size = new Size(Math.Max(220, _drawsScrollHost.ClientSize.Width - 28), 54),
                    Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                    ForeColor = Theme.TextSecondary,
                    Font = Theme.FontSmall,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Text = (_centerMode == "tripleta")
                        ? "No hay loterías de Tripleta activas disponibles para la venta."
                        : ((_centerMode == "terminales")
                            ? "No hay loterías de Terminales activas. Puedes jugar 2 dígitos en Triples o ejecutar el SQL 033."
                            : "No hay sorteos activos disponibles para la venta.")
                };
                _drawsScrollHost.Controls.Add(emptyLbl);
                SyncGlobalDrawCheckboxes();
                _drawsScrollHost.ResumeLayout();
                return;
            }

            // Build sequential product groups (already sorted by Product.name ASC, DrawTime ASC)
            var groupOrder = new List<int>();
            var groupsMap = new Dictionary<int, List<DrawOption>>();
            foreach (DrawOption opt in visible)
            {
                if (!groupsMap.ContainsKey(opt.Product.id))
                {
                    groupsMap[opt.Product.id] = new List<DrawOption>();
                    groupOrder.Add(opt.Product.id);
                }
                groupsMap[opt.Product.id].Add(opt);
            }

            int y = 4;
            int cardWidth = Math.Max(220, _drawsScrollHost.ClientSize.Width - 24);

            foreach (int prodId in groupOrder)
            {
                List<DrawOption> prodOpts = groupsMap[prodId];
                LotteryProduct prod = prodOpts[0].Product;
                bool isCollapsed = _collapsedProductIds.ContainsKey(prodId) && _collapsedProductIds[prodId];

                var openKeys = new List<string>();
                int selectedCount = 0;
                foreach (DrawOption opt in prodOpts)
                {
                    if (!opt.Closed)
                    {
                        openKeys.Add(opt.Key);
                        if (_selectedDrawKeys.Contains(opt.Key)) selectedCount++;
                    }
                }
                bool allGroupChecked = openKeys.Count > 0 && selectedCount == openKeys.Count;

                int rowsHeight = isCollapsed ? 0 : (prodOpts.Count * 26 + 6);
                Panel groupCard = new Panel
                {
                    Location = new Point(4, y),
                    Size = new Size(cardWidth, 32 + rowsHeight),
                    Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                    BackColor = Color.FromArgb(23, 27, 45),
                    BorderStyle = BorderStyle.FixedSingle
                };

                Panel headerPanel = new Panel
                {
                    Dock = DockStyle.Top,
                    Height = 32,
                    BackColor = Color.FromArgb(19, 23, 38),
                    Padding = new Padding(6, 0, 4, 0)
                };
                groupCard.Controls.Add(headerPanel);

                Button btnCollapse = new Button
                {
                    Text = isCollapsed ? "►" : "▼",
                    Dock = DockStyle.Right,
                    Width = 26,
                    FlatStyle = FlatStyle.Flat,
                    BackColor = Color.Transparent,
                    ForeColor = Theme.TextSecondary,
                    Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                    Cursor = Cursors.Hand
                };
                btnCollapse.FlatAppearance.BorderSize = 0;
                int capturedProdId = prodId;
                btnCollapse.Click += delegate
                {
                    bool cur = _collapsedProductIds.ContainsKey(capturedProdId) && _collapsedProductIds[capturedProdId];
                    _collapsedProductIds[capturedProdId] = !cur;
                    RenderDrawChecklist();
                };
                headerPanel.Controls.Add(btnCollapse);

                Button btnTodo = new Button
                {
                    Text = allGroupChecked ? "Quitar todo" : "Todo",
                    Dock = DockStyle.Right,
                    Width = 76,
                    Enabled = openKeys.Count > 0,
                    FlatStyle = FlatStyle.Flat,
                    BackColor = Color.Transparent,
                    ForeColor = Theme.EmeraldText,
                    Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                    Cursor = openKeys.Count > 0 ? Cursors.Hand : Cursors.Default
                };
                btnTodo.FlatAppearance.BorderSize = 0;
                headerPanel.Controls.Add(btnTodo);

                Label lblCount = new Label
                {
                    Text = "· " + selectedCount + "/" + openKeys.Count,
                    Dock = DockStyle.Right,
                    Width = 48,
                    TextAlign = ContentAlignment.MiddleRight,
                    ForeColor = Theme.TextMuted,
                    Font = new Font("Consolas", 8f, FontStyle.Regular)
                };
                headerPanel.Controls.Add(lblCount);

                CheckBox chkGroup = new CheckBox
                {
                    Dock = DockStyle.Fill,
                    Enabled = openKeys.Count > 0,
                    Checked = allGroupChecked,
                    Text = prod.name,
                    ForeColor = Color.White,
                    Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                    Cursor = openKeys.Count > 0 ? Cursors.Hand : Cursors.Default
                };
                headerPanel.Controls.Add(chkGroup);
                chkGroup.BringToFront();

                var grpRef = new GroupUiRef
                {
                    ProductId = prodId,
                    HeaderChk = chkGroup,
                    CountLbl = lblCount,
                    TodoBtn = btnTodo,
                    OpenKeys = openKeys,
                    RowChecks = new List<CheckBox>()
                };
                _groupRefs[prodId] = grpRef;

                EventHandler toggleGroupHandler = delegate
                {
                    if (_suppressDrawEvents || grpRef.OpenKeys.Count == 0) return;
                    bool everyChecked = true;
                    foreach (string k in grpRef.OpenKeys)
                    {
                        if (!_selectedDrawKeys.Contains(k)) { everyChecked = false; break; }
                    }
                    _suppressDrawEvents = true;
                    foreach (string k in grpRef.OpenKeys)
                    {
                        if (everyChecked) _selectedDrawKeys.Remove(k);
                        else _selectedDrawKeys.Add(k);
                        if (_drawCheckboxes.ContainsKey(k))
                        {
                            _drawCheckboxes[k].Checked = !everyChecked;
                        }
                    }
                    _suppressDrawEvents = false;
                    if (!everyChecked)
                    {
                        _lastInteractedProductId = grpRef.ProductId;
                    }
                    SyncGroupHeaderVisuals(grpRef);
                    SyncGlobalDrawCheckboxes();
                    UpdateComboBuilderUi();
                    RenderAnimalBoard();
                };
                chkGroup.CheckedChanged += toggleGroupHandler;
                btnTodo.Click += toggleGroupHandler;

                if (!isCollapsed)
                {
                    int ry = 35;
                    foreach (DrawOption opt in prodOpts)
                    {
                        DrawOption captured = opt;
                        bool isChecked = !captured.Closed && _selectedDrawKeys.Contains(captured.Key);

                        CheckBox chk = new CheckBox
                        {
                            Location = new Point(12, ry),
                            Width = cardWidth - 20,
                            Height = 24,
                            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                            Enabled = !captured.Closed,
                            Checked = isChecked,
                            Text = captured.Product.name + " · " + FormatHelpers.FormatDrawTime12h(captured.DrawTime) +
                                   (captured.Closed ? " (Cerrado)" : ""),
                            ForeColor = captured.Closed ? Theme.TextMuted : Color.White,
                            Font = captured.Closed ? new Font(Theme.FontSmall, FontStyle.Strikeout) : new Font("Segoe UI", 9f, FontStyle.Bold),
                            Cursor = captured.Closed ? Cursors.Default : Cursors.Hand
                        };
                        chk.CheckedChanged += delegate
                        {
                            if (_suppressDrawEvents || captured.Closed) return;
                            if (chk.Checked)
                            {
                                _selectedDrawKeys.Add(captured.Key);
                                _lastInteractedProductId = captured.Product.id;
                            }
                            else
                            {
                                _selectedDrawKeys.Remove(captured.Key);
                            }
                            SyncGroupHeaderVisuals(grpRef);
                            SyncGlobalDrawCheckboxes();
                            UpdateComboBuilderUi();
                            RenderAnimalBoard();
                        };
                        groupCard.Controls.Add(chk);
                        _drawCheckboxes[captured.Key] = chk;
                        grpRef.RowChecks.Add(chk);
                        ry += 26;
                    }
                }

                _drawsScrollHost.Controls.Add(groupCard);
                y += groupCard.Height + 6;
            }

            SyncGlobalDrawCheckboxes();
            _drawsScrollHost.ResumeLayout();
        }

        private void ToggleAllDrawsFromCheckbox()
        {
            _suppressDrawEvents = true;
            bool checkAll = _chkAllDraws.Checked;
            List<DrawOption> visible = GetVisibleDrawOptions();
            foreach (DrawOption opt in visible)
            {
                if (opt.Closed) continue;
                if (checkAll) _selectedDrawKeys.Add(opt.Key);
                else _selectedDrawKeys.Remove(opt.Key);
                if (_drawCheckboxes.ContainsKey(opt.Key))
                {
                    _drawCheckboxes[opt.Key].Checked = checkAll;
                }
            }
            _chkPeriodM.Checked = checkAll;
            _chkPeriodT.Checked = checkAll;
            _chkPeriodN.Checked = checkAll;
            _suppressDrawEvents = false;
            foreach (GroupUiRef grp in _groupRefs.Values)
            {
                SyncGroupHeaderVisuals(grp);
            }
            UpdateComboBuilderUi();
            RenderAnimalBoard();
        }

        private void TogglePeriod(string period, bool check)
        {
            _suppressDrawEvents = true;
            List<DrawOption> visible = GetVisibleDrawOptions();
            foreach (DrawOption opt in visible)
            {
                if (opt.Closed || opt.Period != period) continue;
                if (check) _selectedDrawKeys.Add(opt.Key);
                else _selectedDrawKeys.Remove(opt.Key);

                if (_drawCheckboxes.ContainsKey(opt.Key))
                {
                    _drawCheckboxes[opt.Key].Checked = check;
                }
            }
            _suppressDrawEvents = false;
            foreach (GroupUiRef grp in _groupRefs.Values)
            {
                SyncGroupHeaderVisuals(grp);
            }
            SyncGlobalDrawCheckboxes();
            UpdateComboBuilderUi();
            RenderAnimalBoard();
        }

        private LotteryProduct GetActiveBoardProduct()
        {
            int filterProdId = 0;
            if (_cmbFilterLottery != null)
            {
                ProductFilterItem filterItem = _cmbFilterLottery.SelectedItem as ProductFilterItem;
                if (filterItem != null) filterProdId = filterItem.Id;
            }

            if (filterProdId > 0)
            {
                foreach (LotteryProduct p in _products)
                {
                    if (p.id == filterProdId && ((p.animals != null && p.animals.Count > 0) || FormatHelpers.IsTerminalProduct(p)))
                    {
                        return p;
                    }
                }
            }

            if (_lastInteractedProductId > 0)
            {
                foreach (DrawOption opt in _allDrawOptions)
                {
                    if (opt.Product.id == _lastInteractedProductId &&
                        _selectedDrawKeys.Contains(opt.Key) &&
                        ((opt.Product.animals != null && opt.Product.animals.Count > 0) || FormatHelpers.IsTerminalProduct(opt.Product)))
                    {
                        return opt.Product;
                    }
                }
            }

            foreach (DrawOption opt in _allDrawOptions)
            {
                if (_selectedDrawKeys.Contains(opt.Key) &&
                    ((opt.Product.animals != null && opt.Product.animals.Count > 0) || FormatHelpers.IsTerminalProduct(opt.Product)))
                {
                    return opt.Product;
                }
            }

            foreach (LotteryProduct p in _products)
            {
                if (ProductMatchesMode(p, _centerMode) &&
                    ((p.animals != null && p.animals.Count > 0) || FormatHelpers.IsTerminalProduct(p)))
                {
                    return p;
                }
            }

            foreach (LotteryProduct p in _products)
            {
                if (p.animals != null && p.animals.Count > 0)
                {
                    return p;
                }
            }

            return null;
        }

        private List<AnimalitoEntry> BuildFallback38Animals()
        {
            var fallback = new List<AnimalitoEntry>();
            fallback.Add(new AnimalitoEntry { number = "0", name = "Delfin" });
            fallback.Add(new AnimalitoEntry { number = "00", name = "Ballena" });
            for (int i = 1; i <= 36; i++)
            {
                string key = i < 10 ? "0" + i.ToString() : i.ToString();
                string nm = FallbackAnimalNames.ContainsKey(key) ? FallbackAnimalNames[key] : "";
                fallback.Add(new AnimalitoEntry { number = key, name = nm });
            }
            return fallback;
        }

        private List<AnimalitoEntry> BuildTerminal100Entries()
        {
            var entries = new List<AnimalitoEntry>(100);
            for (int i = 0; i <= 99; i++)
            {
                string num = i.ToString("00");
                entries.Add(new AnimalitoEntry { number = num, name = "Terminal " + num });
            }
            return entries;
        }

        private bool IsTerminalBoardActive(LotteryProduct activeProd)
        {
            if (_centerMode == "terminales") return true;
            return activeProd != null &&
                   FormatHelpers.IsTerminalProduct(activeProd) &&
                   (activeProd.animals == null || activeProd.animals.Count == 0);
        }

        private List<AnimalitoEntry> GetActiveBoardAnimals()
        {
            LotteryProduct refProd = GetActiveBoardProduct();
            if (IsTerminalBoardActive(refProd))
            {
                if (refProd != null && refProd.animals != null && refProd.animals.Count > 0)
                {
                    return refProd.animals;
                }
                return BuildTerminal100Entries();
            }
            if (refProd != null && refProd.animals != null && refProd.animals.Count > 0)
            {
                return refProd.animals;
            }
            return BuildFallback38Animals();
        }

        private void RenderAnimalBoard()
        {
            LotteryProduct activeProd = GetActiveBoardProduct();
            bool isTerminalBoard = IsTerminalBoardActive(activeProd);
            List<AnimalitoEntry> animals = isTerminalBoard
                ? ((activeProd != null && activeProd.animals != null && activeProd.animals.Count > 0)
                    ? activeProd.animals
                    : BuildTerminal100Entries())
                : ((activeProd != null && activeProd.animals != null && activeProd.animals.Count > 0)
                    ? activeProd.animals
                    : BuildFallback38Animals());

            bool hasAnyImage = false;
            if (!isTerminalBoard)
            {
                foreach (AnimalitoEntry a in animals)
                {
                    if (!string.IsNullOrWhiteSpace(a.image_url))
                    {
                        hasAnyImage = true;
                        break;
                    }
                }
            }

            if (_lblBoardProductInfo != null)
            {
                string prodLabel = activeProd != null
                    ? activeProd.name
                    : (isTerminalBoard ? "Terminales (00-99)" : "Tablero Estándar");
                _lblBoardProductInfo.Text = prodLabel + " · " + animals.Count + (isTerminalBoard ? " terminales" : " figuras");
            }

            _tblZeroRow.SuspendLayout();
            _tblZeroRow.Controls.Clear();
            _tblZeroRow.ColumnStyles.Clear();
            _tblAnimals.SuspendLayout();
            _tblAnimals.Controls.Clear();
            _tblAnimals.ColumnStyles.Clear();
            _tblAnimals.RowStyles.Clear();

            var zeroList = new List<AnimalitoEntry>();
            var mainList = new List<AnimalitoEntry>();

            foreach (AnimalitoEntry a in animals)
            {
                if (!isTerminalBoard && (a.number == "0" || a.number == "00"))
                {
                    if (zeroList.Count < 2)
                    {
                        zeroList.Add(a);
                    }
                    else
                    {
                        mainList.Add(a);
                    }
                }
                else
                {
                    mainList.Add(a);
                }
            }

            if (zeroList.Count == 0)
            {
                _tblZeroRow.ColumnCount = 1;
                _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
                _tblZeroRow.Visible = false;
                _tblZeroRow.Height = 0;
            }
            else if (zeroList.Count == 1)
            {
                _tblZeroRow.ColumnCount = 1;
                _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
                _tblZeroRow.Height = hasAnyImage ? 76 : 50;
                _tblZeroRow.Visible = true;
                _tblZeroRow.Controls.Add(CreateAnimalTileButton(zeroList[0], hasAnyImage, false), 0, 0);
            }
            else
            {
                _tblZeroRow.ColumnCount = 2;
                _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
                _tblZeroRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
                _tblZeroRow.Height = hasAnyImage ? 76 : 50;
                _tblZeroRow.Visible = true;
                _tblZeroRow.Controls.Add(CreateAnimalTileButton(zeroList[0], hasAnyImage, false), 0, 0);
                _tblZeroRow.Controls.Add(CreateAnimalTileButton(zeroList[1], hasAnyImage, false), 1, 0);
            }

            int cols = isTerminalBoard ? 10 : 3;
            _tblAnimals.ColumnCount = cols;
            if (isTerminalBoard)
            {
                for (int c = 0; c < 10; c++)
                {
                    _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 10f));
                }
            }
            else
            {
                _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
                _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
                _tblAnimals.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.34f));
            }

            int rows = (int)Math.Ceiling(mainList.Count / (double)cols);
            float rowHeight = isTerminalBoard ? 36f : (hasAnyImage ? 78f : 48f);
            _tblAnimals.RowCount = Math.Max(1, rows);
            for (int r = 0; r < rows; r++)
            {
                _tblAnimals.RowStyles.Add(new RowStyle(SizeType.Absolute, rowHeight));
            }

            for (int i = 0; i < mainList.Count; i++)
            {
                AnimalitoEntry a = mainList[i];
                Button b = CreateAnimalTileButton(a, hasAnyImage, isTerminalBoard);
                _tblAnimals.Controls.Add(b, i % cols, i / cols);
            }

            _tblZeroRow.ResumeLayout();
            _tblAnimals.ResumeLayout();
        }

        private static readonly Dictionary<string, string> FallbackAnimalNames = new Dictionary<string, string>
        {
            { "0", "Delfin" }, { "00", "Ballena" }, { "01", "Carnero" }, { "02", "Toro" }, { "03", "Ciempies" },
            { "04", "Alacran" }, { "05", "Leon" }, { "06", "Rana" }, { "07", "Perico" }, { "08", "Raton" },
            { "09", "Aguila" }, { "10", "Tigre" }, { "11", "Gato" }, { "12", "Caballo" }, { "13", "Mono" },
            { "14", "Paloma" }, { "15", "Zorro" }, { "16", "Oso" }, { "17", "Pavo" }, { "18", "Burro" },
            { "19", "Chivo" }, { "20", "Cochino" }, { "21", "Gallo" }, { "22", "Camello" }, { "23", "Cebra" },
            { "24", "Iguana" }, { "25", "Gallina" }, { "26", "Vaca" }, { "27", "Perro" }, { "28", "Zamuro" },
            { "29", "Elefante" }, { "30", "Caiman" }, { "31", "Lapa" }, { "32", "Ardilla" }, { "33", "Pescado" },
            { "34", "Venado" }, { "35", "Jirafa" }, { "36", "Culebra" }, { "37", "Hormiga" }, { "38", "Escorpion" },
            { "39", "Conejo" }, { "40", "Avispa" }, { "41", "Canguro" }, { "42", "Tucan" }, { "43", "Mariposa" },
            { "44", "Chiguire" }, { "45", "Garza" }, { "46", "Puma" }, { "47", "Pavo Real" }, { "48", "Puercoespin" },
            { "49", "Pereza" }, { "50", "Canario" }, { "51", "Pelicano" }, { "52", "Pulpo" }, { "53", "Caracol" },
            { "54", "Grillo" }, { "55", "Oso Horm." }, { "56", "Tiburon" }, { "57", "Pato" }, { "58", "Ciervo" },
            { "59", "Pantera" }, { "60", "Camaleon" }, { "61", "Panda" }, { "62", "Cachicamo" }, { "63", "Cangrejo" },
            { "64", "Gavilan" }, { "65", "Arana" }, { "66", "Lobo" }, { "67", "Avestruz" }, { "68", "Jaguar" },
            { "69", "Nutria" }, { "70", "Bisonte" }, { "71", "Guacamaya" }, { "72", "Gorila" }, { "73", "Hipopotamo" },
            { "74", "Turpial" }, { "75", "Guacharo" }
        };

        private List<DrawOption> GetSelectedOpenDraws()
        {
            var list = new List<DrawOption>();
            foreach (DrawOption opt in _allDrawOptions)
            {
                if (!opt.Closed && _selectedDrawKeys.Contains(opt.Key))
                {
                    list.Add(opt);
                }
            }
            return list;
        }

        private List<DrawOption> GetSelectedComboDraws()
        {
            var list = new List<DrawOption>();
            foreach (DrawOption opt in GetSelectedOpenDraws())
            {
                if (FormatHelpers.GetRequiredSelections(opt.Product) > 1)
                {
                    list.Add(opt);
                }
            }
            return list;
        }

        private LotteryProduct GetActiveComboProduct()
        {
            List<DrawOption> comboDraws = GetSelectedComboDraws();
            if (comboDraws.Count > 0) return comboDraws[0].Product;
            foreach (LotteryProduct p in _products)
            {
                if (FormatHelpers.IsTripletaProduct(p)) return p;
            }
            return null;
        }

        private bool IsComboModeActive()
        {
            return _centerMode == "tripleta" || GetSelectedComboDraws().Count > 0;
        }

        private int GetRequiredComboCount()
        {
            List<DrawOption> comboDraws = GetSelectedComboDraws();
            if (comboDraws.Count > 0)
            {
                int maxReq = 1;
                foreach (DrawOption d in comboDraws)
                {
                    int req = FormatHelpers.GetRequiredSelections(d.Product);
                    if (req > maxReq) maxReq = req;
                }
                return maxReq;
            }
            LotteryProduct p = GetActiveComboProduct();
            return p != null ? FormatHelpers.GetRequiredSelections(p) : 3;
        }

        private bool ResolveTokenLabel(LotteryProduct prod, string rawToken, out string normNum, out string dispName, out string errorMsg)
        {
            normNum = FormatHelpers.NormalizeTokenByFormat(rawToken, prod.formato_numero, prod.animal_set);
            dispName = "";
            errorMsg = null;

            if (FormatHelpers.IsTripleProduct(prod))
            {
                if (!FormatHelpers.IsValidTriple3Digits(normNum))
                {
                    errorMsg = "#" + rawToken + " invalido para " + prod.name + " (usa 000 a 999)";
                    return false;
                }
                dispName = "Triple " + normNum;
                return true;
            }
            if (FormatHelpers.IsTerminalProduct(prod))
            {
                if (!FormatHelpers.IsValidTerminal2Digits(normNum))
                {
                    errorMsg = "#" + rawToken + " invalido para " + prod.name + " (usa 00 a 99)";
                    return false;
                }
                dispName = "Terminal " + normNum;
                return true;
            }
            if (prod.animals != null && prod.animals.Count > 0)
            {
                string lookup = normNum;
                AnimalitoEntry found = prod.animals.Find(delegate(AnimalitoEntry a) { return a.number == lookup; });
                if (found == null)
                {
                    errorMsg = "#" + normNum + " no existe en " + prod.name;
                    return false;
                }
                normNum = found.number;
                dispName = found.name;
                return true;
            }
            if (string.IsNullOrWhiteSpace(normNum))
            {
                errorMsg = "Seleccion vacia para " + prod.name;
                return false;
            }
            dispName = "#" + normNum;
            return true;
        }

        private void UpdateComboBuilderUi()
        {
            if (_panelComboBuilder == null) return;
            bool active = IsComboModeActive();
            _panelComboBuilder.Visible = active;
            if (!active) return;

            LotteryProduct comboProd = GetActiveComboProduct();
            int req = Math.Max(2, GetRequiredComboCount());
            string label = comboProd != null ? FormatHelpers.GetProductGameTypeLabel(comboProd) : "Tripleta";

            _lblComboTitle.Text = "Armar " + label + " (" + _comboSlots.Count + "/" + req + ")";
            _btnComboClear.Visible = (_comboSlots.Count > 0);
            _btnAddCombo.Text = "Agregar " + label + " al Ticket";
            _btnAddCombo.Enabled = (_comboSlots.Count == req);

            _tblComboSlots.SuspendLayout();
            _tblComboSlots.Controls.Clear();
            _tblComboSlots.ColumnStyles.Clear();
            _tblComboSlots.ColumnCount = req;
            float pct = 100f / req;
            for (int i = 0; i < req; i++)
            {
                _tblComboSlots.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, pct));
                string tok = i < _comboSlots.Count ? _comboSlots[i] : null;
                string tokName = "Toca tablero";
                if (!string.IsNullOrEmpty(tok) && comboProd != null)
                {
                    string tmpN, tmpName, tmpErr;
                    if (ResolveTokenLabel(comboProd, tok, out tmpN, out tmpName, out tmpErr))
                    {
                        tokName = tmpName;
                    }
                    else if (FallbackAnimalNames.ContainsKey(tok))
                    {
                        tokName = FallbackAnimalNames[tok];
                    }
                    else
                    {
                        tokName = "#" + tok;
                    }
                }
                int slotIdx = i;
                Button slotBtn = new Button
                {
                    Dock = DockStyle.Fill,
                    Margin = new Padding(2, 0, 2, 0),
                    FlatStyle = FlatStyle.Flat,
                    UseCompatibleTextRendering = true,
                    TextAlign = ContentAlignment.MiddleLeft,
                    BackColor = tok != null ? Color.FromArgb(62, 46, 20) : Color.FromArgb(17, 21, 36),
                    ForeColor = tok != null ? Color.White : Theme.TextMuted,
                    Font = new Font("Segoe UI", 7.8f, FontStyle.Bold),
                    Enabled = (tok != null),
                    Cursor = (tok != null) ? Cursors.Hand : Cursors.Default,
                    Text = (tok != null ? "#" + tok : "Sel. " + (i + 1)) + Environment.NewLine + tokName
                };
                slotBtn.FlatAppearance.BorderColor = tok != null ? Theme.AmberText : Color.FromArgb(52, 62, 88);
                slotBtn.FlatAppearance.BorderSize = 1;
                slotBtn.Click += delegate
                {
                    if (slotIdx >= 0 && slotIdx < _comboSlots.Count)
                    {
                        _comboSlots.RemoveAt(slotIdx);
                        UpdateComboBuilderUi();
                        RenderAnimalBoard();
                    }
                };
                _tblComboSlots.Controls.Add(slotBtn, i, 0);
            }
            _tblComboSlots.ResumeLayout();

            if (comboProd != null)
            {
                string curr = (_cmbCurrency != null && _cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
                double amt;
                if (!double.TryParse((_txtAmount.Text ?? "").Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out amt) || amt <= 0)
                {
                    amt = 0;
                }
                string comboNum = _comboSlots.Count == req
                    ? FormatHelpers.FormatPlayCombination(FormatHelpers.SortCombinationTokens(_comboSlots))
                    : "";
                double maxBet = GetEffectiveMaxBet(comboProd, comboNum);
                double pot = amt * comboProd.payout_multiplier;

                string stats = "Cupo: " + FormatHelpers.FormatMoney(maxBet, curr) +
                               " · Premio (" + comboProd.payout_multiplier.ToString("0.##") + "x): " +
                               FormatHelpers.FormatMoney(pot, curr);

                List<DrawOption> selComboDraws = GetSelectedComboDraws();
                if (selComboDraws.Count > 0)
                {
                    int refProdId = comboProd.producto_referencia_id.HasValue ? comboProd.producto_referencia_id.Value : comboProd.id;
                    LotteryProduct refProd = _products.Find(delegate(LotteryProduct p) { return p.id == refProdId; });
                    if (refProd != null)
                    {
                        string firstTime = selComboDraws[0].DrawTime;
                        string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
                        string winSummary = FormatHelpers.GetTripletaWindowSummary(
                            refProd.draw_times,
                            dateIso,
                            firstTime,
                            FormatHelpers.TripletaDrawWindow
                        );
                        if (!string.IsNullOrEmpty(winSummary))
                        {
                            stats += " · Vig: " + winSummary;
                        }
                    }
                }
                _lblComboStats.Text = stats;
            }
            else
            {
                _lblComboStats.Text = "";
            }
        }

        private void ToggleComboBoardToken(string rawToken)
        {
            _lblPosFeedback.Text = "";
            LotteryProduct refProd = GetActiveComboProduct();
            string norm = refProd != null
                ? FormatHelpers.NormalizeTokenByFormat(rawToken, refProd.formato_numero, refProd.animal_set)
                : (rawToken ?? "").Trim();
            int req = GetRequiredComboCount();
            bool allowRepeat = refProd != null && refProd.permite_repetidos;

            if (!allowRepeat && _comboSlots.Contains(norm))
            {
                _comboSlots.Remove(norm);
                UpdateComboBuilderUi();
                RenderAnimalBoard();
                return;
            }
            if (_comboSlots.Count >= req)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ya seleccionaste " + req + " figuras. Pulsa 'Agregar' o quita una.";
                return;
            }
            _comboSlots.Add(norm);
            UpdateComboBuilderUi();
            RenderAnimalBoard();
        }

        private Button CreateAnimalTileButton(AnimalitoEntry a, bool boardHasImages, bool isTerminalBoard = false)
        {
            int countInSlip = 0;
            foreach (DraftPlay p in _plays)
            {
                if (isTerminalBoard && !string.Equals(p.GameTypeCode, "TERMINALES", StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }
                if (p.AnimalNumber == a.number || (p.Selections != null && p.Selections.Contains(a.number)))
                {
                    countInSlip++;
                }
            }

            int comboIdx = _comboSlots.IndexOf(a.number);
            AnimalitoEntry captured = a;
            string displayName = !string.IsNullOrWhiteSpace(captured.name)
                ? captured.name
                : (FallbackAnimalNames.ContainsKey(captured.number ?? "") ? FallbackAnimalNames[captured.number] : "");

            string badgeText = comboIdx >= 0
                ? ("  #" + (comboIdx + 1))
                : (countInSlip > 0 ? ("  x" + countInSlip) : "");

            Color bg = comboIdx >= 0
                ? Color.FromArgb(72, 52, 18)
                : (countInSlip > 0 ? Theme.EmeraldBg : Color.FromArgb(24, 32, 50));
            Color border = comboIdx >= 0
                ? Theme.AmberText
                : (countInSlip > 0 ? Theme.Emerald : Color.FromArgb(46, 56, 80));

            bool hasImage = !isTerminalBoard && !string.IsNullOrWhiteSpace(captured.image_url);

            string btnText;
            if (isTerminalBoard)
            {
                btnText = comboIdx >= 0
                    ? (captured.number + Environment.NewLine + "#" + (comboIdx + 1))
                    : (countInSlip > 0 ? (captured.number + Environment.NewLine + "x" + countInSlip) : captured.number);
            }
            else
            {
                btnText = hasImage ? "" : (captured.number + badgeText + Environment.NewLine + displayName);
            }

            Button btn = new AnimalTileButton
            {
                Dock = DockStyle.Fill,
                Margin = new Padding(1),
                Padding = (hasImage || isTerminalBoard) ? new Padding(0) : new Padding(4, 2, 4, 2),
                FlatStyle = FlatStyle.Flat,
                UseCompatibleTextRendering = true,
                TextAlign = isTerminalBoard ? ContentAlignment.MiddleCenter : ContentAlignment.MiddleLeft,
                BackColor = bg,
                ForeColor = Color.White,
                Font = isTerminalBoard
                    ? new Font("Consolas", (countInSlip > 0 || comboIdx >= 0) ? 7.8f : 9f, FontStyle.Bold)
                    : new Font("Segoe UI", 8f, FontStyle.Bold),
                Cursor = Cursors.Hand,
                Text = btnText
            };
            btn.FlatAppearance.BorderColor = border;
            btn.FlatAppearance.BorderSize = 1;

            if (hasImage)
            {
                Theme.RequestAnimalImageAsync(captured.image_url, btn);
                btn.Paint += delegate(object sender, PaintEventArgs pe)
                {
                    Graphics g = pe.Graphics;
                    int w = btn.ClientSize.Width;
                    int h = btn.ClientSize.Height;
                    if (w <= 4 || h <= 4) return;

                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;

                    Color cardBg = comboIdx >= 0
                        ? Color.FromArgb(72, 52, 18)
                        : (countInSlip > 0 ? Theme.EmeraldBg : Color.FromArgb(27, 29, 54));
                    using (var bgBrush = new SolidBrush(cardBg))
                    {
                        g.FillRectangle(bgBrush, 0, 0, w, h);
                    }

                    using (var borderPen = new Pen(border, (comboIdx >= 0 || countInSlip > 0) ? 2f : 1f))
                    {
                        g.DrawRectangle(borderPen, 0, 0, w - 1, h - 1);
                    }

                    string topName = (displayName ?? "").ToUpperInvariant();
                    using (var nameFont = new Font("Segoe UI", 6.8f, FontStyle.Bold))
                    {
                        TextRenderer.DrawText(
                            g,
                            topName,
                            nameFont,
                            new Rectangle(2, 2, w - 4, 13),
                            Color.FromArgb(226, 232, 240),
                            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix
                        );
                    }

                    int diameter = Math.Max(26, Math.Min(42, Math.Min(w - 14, h - 32)));
                    int cx = (w - diameter) / 2;
                    int cy = Math.Max(15, (h - diameter) / 2 - 1);
                    Rectangle circleRect = new Rectangle(cx, cy, diameter, diameter);

                    using (var discBrush = new SolidBrush(Color.FromArgb(14, 18, 34)))
                    {
                        g.FillEllipse(discBrush, circleRect);
                    }

                    Image img = Theme.GetCachedAnimalImage(captured.image_url);
                    if (img != null)
                    {
                        GraphicsState saved = g.Save();
                        using (var gp = new GraphicsPath())
                        {
                            gp.AddEllipse(circleRect);
                            g.SetClip(gp);
                            g.DrawImage(img, circleRect);
                        }
                        g.Restore(saved);
                    }
                    else
                    {
                        Theme.RequestAnimalImageAsync(captured.image_url, btn);
                        using (var fallbackFont = new Font("Segoe UI", 8.5f, FontStyle.Bold))
                        {
                            TextRenderer.DrawText(
                                g,
                                captured.number ?? "",
                                fallbackFont,
                                circleRect,
                                Color.FromArgb(148, 163, 184),
                                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix
                            );
                        }
                    }

                    Color ringColor = comboIdx >= 0
                        ? Theme.AmberText
                        : (countInSlip > 0 ? Theme.Emerald : Color.FromArgb(139, 92, 246));
                    using (var ringPen = new Pen(ringColor, (comboIdx >= 0 || countInSlip > 0) ? 2f : 1.5f))
                    {
                        g.DrawEllipse(ringPen, circleRect);
                    }

                    using (var numFont = new Font("Consolas", 8.5f, FontStyle.Bold))
                    {
                        TextRenderer.DrawText(
                            g,
                            captured.number ?? "",
                            numFont,
                            new Rectangle(2, h - 16, w - 4, 15),
                            comboIdx >= 0 ? Theme.AmberText : Color.White,
                            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix
                        );
                    }

                    if (comboIdx >= 0 || countInSlip > 0)
                    {
                        string tag = comboIdx >= 0 ? ("#" + (comboIdx + 1)) : ("x" + countInSlip);
                        Color tagBg = comboIdx >= 0 ? Color.FromArgb(217, 119, 6) : Theme.EmeraldDark;
                        int pillW = Math.Max(22, tag.Length * 7 + 8);
                        Rectangle pillRect = new Rectangle(w - pillW - 3, 3, pillW, 14);
                        using (var pillBrush = new SolidBrush(tagBg))
                        {
                            g.FillRectangle(pillBrush, pillRect);
                        }
                        using (var tagFont = new Font("Segoe UI", 6.8f, FontStyle.Bold))
                        {
                            TextRenderer.DrawText(
                                g,
                                tag,
                                tagFont,
                                pillRect,
                                Color.White,
                                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix
                            );
                        }
                    }
                };
            }

            btn.Click += delegate
            {
                if (IsComboModeActive())
                {
                    ToggleComboBoardToken(captured.number);
                }
                else if (isTerminalBoard)
                {
                    AddTerminalPlays(new List<string> { captured.number });
                }
                else
                {
                    AddAnimalPlays(new List<string> { captured.number });
                }
                _txtQuickNumber.Focus();
            };
            return btn;
        }

        private void SubmitQuickEntry()
        {
            string raw = (_txtQuickNumber.Text ?? "").Trim();
            if (string.IsNullOrEmpty(raw))
            {
                if (IsComboModeActive() && _comboSlots.Count == GetRequiredComboCount())
                {
                    AddComboPlays(new List<string>(_comboSlots), null);
                }
                return;
            }

            if (_centerMode == "triples" && !string.IsNullOrEmpty(_tripleSpecialMode))
            {
                SubmitTripleSpecialEntry(raw);
                return;
            }

            string[] tokens = raw.Split(new char[] { ' ', ',', ';', '\t', '-' }, StringSplitOptions.RemoveEmptyEntries);
            if (IsComboModeActive())
            {
                int req = GetRequiredComboCount();
                if (tokens.Length == req)
                {
                    if (AddComboPlays(new List<string>(tokens), null))
                    {
                        _txtQuickNumber.Text = "";
                    }
                }
                else if (tokens.Length == 1)
                {
                    LotteryProduct refProd = GetActiveComboProduct();
                    string norm = refProd != null
                        ? FormatHelpers.NormalizeTokenByFormat(tokens[0], refProd.formato_numero, refProd.animal_set)
                        : tokens[0].Trim();
                    bool allowRepeat = refProd != null && refProd.permite_repetidos;
                    if (!allowRepeat && _comboSlots.Contains(norm))
                    {
                        _comboSlots.Remove(norm);
                        UpdateComboBuilderUi();
                        RenderAnimalBoard();
                        _txtQuickNumber.Text = "";
                    }
                    else if (_comboSlots.Count + 1 == req)
                    {
                        var combined = new List<string>(_comboSlots);
                        combined.Add(tokens[0]);
                        if (AddComboPlays(combined, null))
                        {
                            _txtQuickNumber.Text = "";
                        }
                    }
                    else
                    {
                        ToggleComboBoardToken(tokens[0]);
                        _txtQuickNumber.Text = "";
                    }
                }
                else
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Ingresa " + req + " numeros separados por espacio (ej. 05 12 24).";
                }
                _txtQuickNumber.Focus();
                return;
            }

            if (_centerMode == "triples" && _terminalAutoActive)
            {
                var expanded = new List<string>();
                foreach (string tok in tokens)
                {
                    string cleanTok = tok.Trim();
                    if (cleanTok.Length == 2 && char.IsDigit(cleanTok[0]) && char.IsDigit(cleanTok[1]))
                    {
                        for (int d = 0; d <= 9; d++)
                        {
                            expanded.Add(d.ToString() + cleanTok);
                        }
                    }
                    else
                    {
                        expanded.Add(cleanTok);
                    }
                }
                AddAnimalPlays(expanded);
                _txtQuickNumber.Text = "";
            }
            else if (_centerMode == "triples")
            {
                var tripleTokens = new List<string>();
                var terminalTokens = new List<string>();
                foreach (string tok in tokens)
                {
                    string cleanTok = tok.Trim();
                    if (cleanTok.Length == 3 && char.IsDigit(cleanTok[0]) && char.IsDigit(cleanTok[1]) && char.IsDigit(cleanTok[2]))
                    {
                        tripleTokens.Add(cleanTok);
                    }
                    else if (cleanTok.Length == 2 && char.IsDigit(cleanTok[0]) && char.IsDigit(cleanTok[1]))
                    {
                        terminalTokens.Add(cleanTok);
                    }
                    else
                    {
                        _lblPosFeedback.ForeColor = Theme.RoseText;
                        _lblPosFeedback.Text = "En Triples usa 3 digitos para Triple (ej: 234, 001) o 2 digitos para Terminal (ej: 34).";
                        _txtQuickNumber.Focus();
                        return;
                    }
                }

                if (tripleTokens.Count > 0)
                {
                    AddAnimalPlays(tripleTokens);
                }
                bool termAdded = true;
                if (terminalTokens.Count > 0)
                {
                    termAdded = AddTerminalPlays(terminalTokens);
                }
                if (tripleTokens.Count > 0 || termAdded)
                {
                    _txtQuickNumber.Text = "";
                }
            }
            else if (_centerMode == "terminales")
            {
                if (AddTerminalPlays(new List<string>(tokens)))
                {
                    _txtQuickNumber.Text = "";
                }
            }
            else
            {
                AddAnimalPlays(new List<string>(tokens));
                _txtQuickNumber.Text = "";
            }

            if (_terminalAutoActive && _centerMode == "triples")
            {
                GenerateRandomTerminalAuto();
            }
            else
            {
                _txtQuickNumber.Focus();
            }
        }

        private double GetEffectiveMaxBet(LotteryProduct product, string animalNumber)
        {
            string targetMoneda = (_cmbCurrency != null && _cmbCurrency.SelectedItem != null && _cmbCurrency.SelectedItem.ToString() == "$")
                ? "DOLARES"
                : "BOLIVARES";

            double typeDefaultCap;
            if (FormatHelpers.IsTripleProduct(product))
            {
                typeDefaultCap = _user.cupo_triples > 0 ? _user.cupo_triples : _user.max_bet_limit;
            }
            else if (FormatHelpers.IsTripletaProduct(product))
            {
                typeDefaultCap = _user.cupo_tripletas > 0
                    ? _user.cupo_tripletas
                    : (_user.cupo_animalitos > 0 ? _user.cupo_animalitos : _user.max_bet_limit);
            }
            else
            {
                typeDefaultCap = _user.cupo_animalitos > 0 ? _user.cupo_animalitos : _user.max_bet_limit;
            }

            double prodBaseCap = product.cupo_base_max > 0
                ? Math.Min(product.max_bet, product.cupo_base_max)
                : product.max_bet;

            var bestByNode = new Dictionary<int, TopeJugada>();
            var bestSpecByNode = new Dictionary<int, int>();

            foreach (TopeJugada tj in _topes)
            {
                if (!tj.activo) continue;
                string tjMoneda = string.IsNullOrWhiteSpace(tj.moneda)
                    ? "BOLIVARES"
                    : tj.moneda.Trim().ToUpperInvariant();
                if (tjMoneda != targetMoneda) continue;
                if (tj.producto_id.HasValue && tj.producto_id.Value != product.id) continue;
                if (!string.IsNullOrEmpty(tj.numero_animal) && tj.numero_animal != animalNumber) continue;

                int nodeKey = tj.nodo_id.HasValue ? tj.nodo_id.Value : -1;
                int spec = (tj.producto_id.HasValue ? 2 : 0) + (!string.IsNullOrEmpty(tj.numero_animal) ? 1 : 0);

                if (!bestByNode.ContainsKey(nodeKey) || spec > bestSpecByNode[nodeKey] || (spec == bestSpecByNode[nodeKey] && tj.id > bestByNode[nodeKey].id))
                {
                    bestByNode[nodeKey] = tj;
                    bestSpecByNode[nodeKey] = spec;
                }
            }

            double effectiveMax;
            if (bestByNode.ContainsKey(_user.id))
            {
                effectiveMax = bestByNode[_user.id].monto_maximo;
            }
            else if (targetMoneda == "BOLIVARES" && typeDefaultCap > 0)
            {
                effectiveMax = typeDefaultCap;
            }
            else
            {
                effectiveMax = prodBaseCap;
            }

            foreach (KeyValuePair<int, TopeJugada> kv in bestByNode)
            {
                if (kv.Key != _user.id && kv.Value.monto_maximo < effectiveMax)
                {
                    effectiveMax = kv.Value.monto_maximo;
                }
            }
            return effectiveMax;
        }

        private bool AddComboPlays(List<string> rawTokens, List<DrawOption> explicitDraws)
        {
            _lblPosFeedback.Text = "";
            List<DrawOption> targetDraws = explicitDraws ?? GetSelectedComboDraws();
            if (targetDraws.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = GetActiveComboProduct() == null
                    ? "No hay productos de Tripletas activos."
                    : "Marca al menos un sorteo de Tripleta disponible en la lista.";
                return false;
            }

            double amt;
            if (!double.TryParse((_txtAmount.Text ?? "").Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out amt) || amt <= 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ingresa un monto valido mayor a 0.";
                return false;
            }

            var cleaned = new List<string>();
            foreach (string t in rawTokens)
            {
                string ct = (t ?? "").Trim();
                if (ct.Length > 0) cleaned.Add(ct);
            }

            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
            string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
            string firstError = null;
            int added = 0;

            foreach (DrawOption opt in targetDraws)
            {
                LotteryProduct prod = opt.Product;
                int reqCount = FormatHelpers.GetRequiredSelections(prod);
                if (cleaned.Count != reqCount)
                {
                    if (firstError == null) firstError = prod.name + " requiere exactamente " + reqCount + " selecciones.";
                    continue;
                }

                var resolvedTokens = new List<string>();
                var resolvedNames = new List<string>();
                string invalidReason = null;

                foreach (string rawTok in cleaned)
                {
                    string tokNum, tokName, tokErr;
                    if (!ResolveTokenLabel(prod, rawTok, out tokNum, out tokName, out tokErr))
                    {
                        invalidReason = tokErr ?? "Seleccion invalida.";
                        break;
                    }
                    if (!prod.permite_repetidos && resolvedTokens.Contains(tokNum))
                    {
                        invalidReason = "No se permiten numeros repetidos en " + prod.name + " (#" + tokNum + ").";
                        break;
                    }
                    resolvedTokens.Add(tokNum);
                    resolvedNames.Add(tokName);
                }

                if (invalidReason != null)
                {
                    if (firstError == null) firstError = invalidReason;
                    continue;
                }

                List<string> orderedTokens = resolvedTokens;
                List<string> orderedNames = resolvedNames;
                if (!prod.orden_importa)
                {
                    var nameMap = new Dictionary<string, string>();
                    for (int idx = 0; idx < resolvedTokens.Count; idx++)
                    {
                        if (!nameMap.ContainsKey(resolvedTokens[idx])) nameMap[resolvedTokens[idx]] = resolvedNames[idx];
                    }
                    orderedTokens = FormatHelpers.SortCombinationTokens(resolvedTokens);
                    orderedNames = new List<string>();
                    foreach (string n in orderedTokens)
                    {
                        orderedNames.Add(nameMap.ContainsKey(n) ? nameMap[n] : n);
                    }
                }

                string comboCode = FormatHelpers.FormatPlayCombination(orderedTokens);
                string gameCode = FormatHelpers.GetProductGameTypeCode(prod);
                string gameLabel = FormatHelpers.GetProductGameTypeLabel(prod);
                string comboDisplayName = gameCode + ": " + string.Join(" · ", orderedNames.ToArray());
                string playKey = prod.id + "-" + dateIso + "-" + opt.DrawTime + "-" + comboCode;
                DraftPlay existing = _plays.Find(delegate(DraftPlay p) { return p.Key == playKey; });
                double alreadyInSlip = existing != null ? existing.Amount : 0;
                double effectiveMax = GetEffectiveMaxBet(prod, comboCode);

                if (amt < prod.min_bet || (alreadyInSlip + amt) > effectiveMax)
                {
                    if (firstError == null) firstError = prod.code + " #" + comboCode + ": tope " + prod.min_bet + " a " + effectiveMax;
                    continue;
                }

                if (existing != null)
                {
                    existing.Amount = Math.Round(existing.Amount + amt, 2);
                }
                else
                {
                    _plays.Add(new DraftPlay
                    {
                        Key = playKey,
                        ProductId = prod.id,
                        ProductName = prod.name,
                        ProductCode = prod.code,
                        GameTypeCode = gameCode,
                        GameTypeName = gameLabel,
                        Selections = orderedTokens,
                        DrawDate = dateIso,
                        DrawTime = opt.DrawTime,
                        AnimalNumber = comboCode,
                        AnimalName = comboDisplayName,
                        Amount = Math.Round(amt, 2),
                        PayoutMultiplier = prod.payout_multiplier,
                        Currency = curr
                    });
                }
                added++;
            }

            if (added > 0)
            {
                _comboSlots.Clear();
            }
            if (firstError != null && added == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = firstError;
            }
            else if (firstError != null)
            {
                _lblPosFeedback.ForeColor = Theme.AmberText;
                _lblPosFeedback.Text = firstError;
            }

            RefreshSlipGrid();
            UpdateComboBuilderUi();
            RenderAnimalBoard();
            return added > 0 && firstError == null;
        }

        private List<DrawOption> ResolveLinkedTerminalDraws(List<DrawOption> sourceDraws, out List<string> missingNames)
        {
            var resolved = new List<DrawOption>();
            var addedKeys = new HashSet<string>();
            missingNames = new List<string>();
            var missingSeen = new HashSet<string>();

            foreach (DrawOption opt in sourceDraws)
            {
                if (opt == null || opt.Product == null) continue;
                if (FormatHelpers.IsTerminalProduct(opt.Product))
                {
                    if (addedKeys.Add(opt.Key)) resolved.Add(opt);
                    continue;
                }

                if (FormatHelpers.IsTripleProduct(opt.Product) && !FormatHelpers.IsTripletaProduct(opt.Product))
                {
                    DrawOption match = null;
                    string fallbackCode = "T" + (opt.Product.code ?? "");
                    foreach (DrawOption cand in _allDrawOptions)
                    {
                        if (cand.Closed || cand.Product == null) continue;
                        if (!FormatHelpers.IsTerminalProduct(cand.Product)) continue;
                        if (!string.Equals(cand.DrawTime, opt.DrawTime, StringComparison.Ordinal)) continue;
                        if ((cand.Product.producto_referencia_id.HasValue && cand.Product.producto_referencia_id.Value == opt.Product.id) ||
                            string.Equals(cand.Product.code, fallbackCode, StringComparison.OrdinalIgnoreCase))
                        {
                            match = cand;
                            break;
                        }
                    }

                    if (match != null)
                    {
                        if (addedKeys.Add(match.Key)) resolved.Add(match);
                    }
                    else
                    {
                        string missLabel = opt.Product.name + " (" + FormatHelpers.FormatDrawTime12h(opt.DrawTime) + ")";
                        if (missingSeen.Add(missLabel)) missingNames.Add(missLabel);
                    }
                }
            }
            return resolved;
        }

        private bool AddTerminalPlays(List<string> rawTerminals)
        {
            _lblPosFeedback.Text = "";

            List<DrawOption> selectedDraws = GetSelectedOpenDraws();
            if (selectedDraws.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Marca al menos un sorteo de Triple o Terminal abierto en la lista.";
                return false;
            }

            List<string> missingLinked;
            List<DrawOption> terminalDraws = ResolveLinkedTerminalDraws(selectedDraws, out missingLinked);
            if (terminalDraws.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                if (missingLinked.Count > 0)
                {
                    _lblPosFeedback.Text = "No hay producto Terminal activo/abierto para: " + string.Join(", ", missingLinked.ToArray()) + ". Ejecuta el SQL 033 o activa la loteria Terminal.";
                }
                else
                {
                    _lblPosFeedback.Text = "Selecciona un sorteo de Triple o Terminal abierto para jugar Terminales.";
                }
                return false;
            }

            double amt;
            if (!double.TryParse(_txtAmount.Text.Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out amt) || amt <= 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ingresa un monto valido mayor a 0.";
                return false;
            }

            var normList = new List<string>();
            foreach (string r in rawTerminals)
            {
                string norm = FormatHelpers.NormalizeTerminalNumber(r);
                if (!FormatHelpers.IsValidTerminal2Digits(norm))
                {
                    _lblPosFeedback.ForeColor = Theme.RoseText;
                    _lblPosFeedback.Text = "Terminal invalido (" + r + "). Usa 2 digitos de 00 a 99 (ej: 34).";
                    return false;
                }
                normList.Add(norm);
            }

            if (normList.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ingresa al menos un terminal de 2 digitos (00-99).";
                return false;
            }

            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
            string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
            string firstError = null;
            int added = 0;

            foreach (string termNum in normList)
            {
                foreach (DrawOption opt in terminalDraws)
                {
                    LotteryProduct prod = opt.Product;
                    string key = prod.id + "-" + dateIso + "-" + opt.DrawTime + "-" + termNum;
                    DraftPlay existing = _plays.Find(delegate(DraftPlay p) { return p.Key == key; });
                    double alreadyInSlip = existing != null ? existing.Amount : 0;
                    double effectiveMax = GetEffectiveMaxBet(prod, termNum);
                    if (amt < prod.min_bet || (alreadyInSlip + amt) > effectiveMax)
                    {
                        if (firstError == null) firstError = prod.code + " Terminal #" + termNum + ": tope " + prod.min_bet + " a " + effectiveMax;
                        continue;
                    }

                    if (existing != null)
                    {
                        existing.Amount = Math.Round(existing.Amount + amt, 2);
                    }
                    else
                    {
                        _plays.Add(new DraftPlay
                        {
                            Key = key,
                            ProductId = prod.id,
                            ProductName = prod.name,
                            ProductCode = prod.code,
                            GameTypeCode = "TERMINALES",
                            GameTypeName = FormatHelpers.GetProductGameTypeLabel(prod),
                            Selections = new List<string> { termNum },
                            DrawDate = dateIso,
                            DrawTime = opt.DrawTime,
                            AnimalNumber = termNum,
                            AnimalName = "Terminal " + termNum,
                            Amount = Math.Round(amt, 2),
                            PayoutMultiplier = prod.payout_multiplier,
                            Currency = curr
                        });
                    }
                    added++;
                }
            }

            if (firstError != null && added == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = firstError;
            }
            else if (firstError != null)
            {
                _lblPosFeedback.ForeColor = Theme.AmberText;
                _lblPosFeedback.Text = firstError;
            }
            else if (added > 0)
            {
                _lblPosFeedback.ForeColor = Theme.EmeraldText;
                _lblPosFeedback.Text = "Terminal(es) agregado(s): " + string.Join(", ", normList.ToArray()) + " (" + added + " jugada" + (added > 1 ? "s" : "") + ").";
            }

            RefreshSlipGrid();
            RenderAnimalBoard();
            return added > 0;
        }

        private void AddAnimalPlays(List<string> rawNumbers)
        {
            _lblPosFeedback.Text = "";

            List<DrawOption> targetDraws = GetSelectedOpenDraws();
            if (targetDraws.Count == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Marca al menos un sorteo disponible en la lista.";
                return;
            }

            double amt;
            if (!double.TryParse(_txtAmount.Text.Replace(',', '.'), NumberStyles.Any, CultureInfo.InvariantCulture, out amt) || amt <= 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "Ingresa un monto valido mayor a 0.";
                return;
            }

            var singleDraws = new List<DrawOption>();
            var comboDraws = new List<DrawOption>();
            foreach (DrawOption opt in targetDraws)
            {
                if (FormatHelpers.GetRequiredSelections(opt.Product) > 1) comboDraws.Add(opt);
                else singleDraws.Add(opt);
            }

            var rawList = new List<string>();
            foreach (string r in rawNumbers)
            {
                string c = (r ?? "").Trim();
                if (c.Length > 0) rawList.Add(c);
            }

            if (comboDraws.Count > 0 && rawList.Count == FormatHelpers.GetRequiredSelections(comboDraws[0].Product))
            {
                AddComboPlays(rawList, comboDraws);
                if (singleDraws.Count == 0) return;
            }
            else if (comboDraws.Count > 0 && singleDraws.Count == 0)
            {
                if (rawList.Count == 1)
                {
                    ToggleComboBoardToken(rawList[0]);
                    return;
                }
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = comboDraws[0].Product.name + " requiere " + FormatHelpers.GetRequiredSelections(comboDraws[0].Product) + " selecciones (ej. 05 12 24).";
                return;
            }

            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
            string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
            string firstError = null;
            int added = 0;

            foreach (string rawClean in rawList)
            {
                foreach (DrawOption opt in singleDraws)
                {
                    LotteryProduct prod = opt.Product;
                    string playNumber, resolvedName, errMsg;
                    if (!ResolveTokenLabel(prod, rawClean, out playNumber, out resolvedName, out errMsg))
                    {
                        if (firstError == null) firstError = errMsg;
                        continue;
                    }
                    string playName = FormatHelpers.IsTripleProduct(prod) ? "Triple" : resolvedName;
                    string gameCode = FormatHelpers.GetProductGameTypeCode(prod);
                    string gameLabel = FormatHelpers.GetProductGameTypeLabel(prod);

                    string key = prod.id + "-" + dateIso + "-" + opt.DrawTime + "-" + playNumber;
                    DraftPlay existing = _plays.Find(delegate(DraftPlay p) { return p.Key == key; });
                    double alreadyInSlip = existing != null ? existing.Amount : 0;
                    double effectiveMax = GetEffectiveMaxBet(prod, playNumber);
                    if (amt < prod.min_bet || (alreadyInSlip + amt) > effectiveMax)
                    {
                        if (firstError == null) firstError = prod.code + " #" + playNumber + ": tope " + prod.min_bet + " a " + effectiveMax;
                        continue;
                    }

                    if (existing != null)
                    {
                        existing.Amount = Math.Round(existing.Amount + amt, 2);
                    }
                    else
                    {
                        _plays.Add(new DraftPlay
                        {
                            Key = key,
                            ProductId = prod.id,
                            ProductName = prod.name,
                            ProductCode = prod.code,
                            GameTypeCode = gameCode,
                            GameTypeName = gameLabel,
                            Selections = new List<string> { playNumber },
                            DrawDate = dateIso,
                            DrawTime = opt.DrawTime,
                            AnimalNumber = playNumber,
                            AnimalName = playName,
                            Amount = Math.Round(amt, 2),
                            PayoutMultiplier = prod.payout_multiplier,
                            Currency = curr
                        });
                    }
                    added++;
                }
            }

            if (firstError != null && added == 0)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = firstError;
            }
            else if (firstError != null)
            {
                _lblPosFeedback.ForeColor = Theme.AmberText;
                _lblPosFeedback.Text = firstError;
            }

            RefreshSlipGrid();
            RenderAnimalBoard();
        }

        private void RefreshSlipGrid()
        {
            _gridSlip.Rows.Clear();
            double total = 0;
            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";

            foreach (DraftPlay p in _plays)
            {
                total += p.Amount;
                bool isSpecialType = (p.Selections != null && p.Selections.Count > 1) ||
                                     (!string.IsNullOrWhiteSpace(p.GameTypeCode) && !string.Equals(p.GameTypeCode, "ANIMALITOS", StringComparison.OrdinalIgnoreCase));
                string tag = string.Equals(p.GameTypeCode, "TRIPLETAS", StringComparison.OrdinalIgnoreCase)
                    ? "TRIPLETA"
                    : (p.GameTypeCode ?? "");
                string playDisplay = isSpecialType
                    ? ("[" + tag + "] #" + p.AnimalNumber + " " + p.AnimalName)
                    : ("#" + p.AnimalNumber + " " + p.AnimalName);

                _gridSlip.Rows.Add(
                    playDisplay,
                    p.ProductCode + " " + FormatHelpers.FormatDrawTime12h(p.DrawTime),
                    p.Amount.ToString("N2", CultureInfo.GetCultureInfo("es-VE"))
                );
            }

            _lblTotalBanner.Text = "TOTAL: " + FormatHelpers.FormatMoney(total, curr);
            _lblJugadasCount.Text = "JUGADAS: " + _plays.Count;
            _lblJugadasCount.Left = Math.Max(_lblTotalBanner.Right + 8, _bannerTotal.ClientSize.Width - _lblJugadasCount.Width - 10);
            _btnSellPrint.Enabled = _plays.Count > 0;
        }

        private async Task SellTicketAsync()
        {
            if (_plays.Count == 0 || !_btnSellPrint.Enabled) return;
            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";
            if (!_canSellDollars && string.Equals(curr, "$", StringComparison.Ordinal))
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = "La venta en dolares ($) esta deshabilitada para tu nivel por el Master.";
                ApplyCurrencyPermission();
                return;
            }
            _btnSellPrint.Enabled = false;
            _btnSellPrint.Text = "Registrando...";
            _lblPosFeedback.Text = "";

            try
            {
                string effectiveCurr = _canSellDollars ? curr : "Bs.";
                Ticket sold = await _api.CreateTicketAsync(_user.id, _plays, effectiveCurr);
                _lastSoldTicket = sold;
                _btnReprintLast.Enabled = true;
                _plays.Clear();
                _comboSlots.Clear();
                RefreshSlipGrid();
                UpdateComboBuilderUi();
                RenderAnimalBoard();

                _lblPosFeedback.ForeColor = Theme.EmeraldText;
                _lblPosFeedback.Text = "Ticket " + sold.serial + " vendido · " + FormatHelpers.FormatMoney(sold.total_amount, sold.currency);

                if (_printerSettings != null && _printerSettings.auto_print == 1)
                {
                    TryPrintWithFeedback(sold, false);
                }
                try
                {
                    _topes = await _api.GetTopesAsync();
                }
                catch
                {
                    // Ignore transient refresh failure
                }
                _txtQuickNumber.Focus();
            }
            catch (Exception ex)
            {
                _lblPosFeedback.ForeColor = Theme.RoseText;
                _lblPosFeedback.Text = ex.Message;
            }
            finally
            {
                UpdateSellButtonText();
                _btnSellPrint.Enabled = _plays.Count > 0;
            }
        }

        private void ReprintLastTicket()
        {
            if (_lastSoldTicket == null) return;
            TryPrintWithFeedback(_lastSoldTicket, true);
        }

        private void TryPrintWithFeedback(Ticket ticket, bool showDialogOnError)
        {
            try
            {
                ThermalPrinter.PrintTicket(ticket, _printerSettings, _config);
            }
            catch (Exception ex)
            {
                if (showDialogOnError)
                {
                    MessageBox.Show("Error de impresion: " + ex.Message, "Impresora Termica", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                }
                else
                {
                    _lblPosFeedback.ForeColor = Theme.AmberText;
                    _lblPosFeedback.Text = "Ticket " + ticket.serial + " vendido (impresora: " + ex.Message + ")";
                }
            }
        }

        private void OnGlobalKeyDown(object sender, KeyEventArgs e)
        {
            if (!_viewVender.Visible) return;

            if (_centerMode == "triples")
            {
                if (e.KeyCode == Keys.F2)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("serie");
                    return;
                }
                else if (e.KeyCode == Keys.F3)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("permuta");
                    return;
                }
                else if (e.KeyCode == Keys.F4)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("punta_cola");
                    return;
                }
                else if (e.KeyCode == Keys.F6)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("barrida");
                    return;
                }
                else if (e.KeyCode == Keys.F7)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("terminal_auto");
                    return;
                }
                else if (e.KeyCode == Keys.F9)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("terminales");
                    return;
                }
                else if (e.KeyCode == Keys.F11)
                {
                    e.Handled = true;
                    ToggleTripleSpecialMode("extremo");
                    return;
                }
                else if (e.KeyCode == Keys.F12)
                {
                    e.Handled = true;
                    Task ignored = SellTicketAsync();
                    return;
                }
                else if (e.KeyCode == Keys.F8)
                {
                    e.Handled = true;
                    ReprintLastTicket();
                    return;
                }
            }
            else
            {
                if (e.KeyCode == Keys.F2 || e.KeyCode == Keys.F12)
                {
                    e.Handled = true;
                    Task ignored = SellTicketAsync();
                }
                else if (e.KeyCode == Keys.F4)
                {
                    e.Handled = true;
                    OpenVerifyPayDialog();
                }
                else if (e.KeyCode == Keys.F8)
                {
                    e.Handled = true;
                    ReprintLastTicket();
                }
            }
        }

        // =====================================================================
        // DIALOGS: PAGAR (F4), ANULA, TRAER / REPETIR
        // =====================================================================
        private void OpenVerifyPayDialog()
        {
            OpenTicketModal("Verificar y Pagar Ticket Premiado", "pagar");
        }

        private void OpenVoidDialog()
        {
            OpenTicketModal("Anular Ticket Pendiente", "anula");
        }

        private void OpenBringTicketDialog()
        {
            OpenTicketModal("Traer / Repetir o Reimprimir Ticket", "traer");
        }

        private void OpenTicketModal(string title, string mode)
        {
            Form dlg = new Form
            {
                Text = title,
                StartPosition = FormStartPosition.CenterParent,
                FormBorderStyle = FormBorderStyle.FixedDialog,
                MaximizeBox = false,
                MinimizeBox = false,
                ClientSize = new Size(460, 320),
                BackColor = Theme.BgSurface,
                ForeColor = Theme.TextPrimary,
                Font = Theme.FontBody
            };

            dlg.Controls.Add(new Label { Text = "Serial (TK-...) o PIN de 6 digitos:", Location = new Point(18, 16), AutoSize = true, Font = Theme.FontSmall, ForeColor = Theme.TextSecondary });

            TextBox txtQ = Theme.CreateTextBox(true);
            txtQ.Location = new Point(18, 40);
            txtQ.Size = new Size(310, 32);
            dlg.Controls.Add(txtQ);

            Button btnFind = Theme.CreatePrimaryButton("Buscar", 32);
            btnFind.Location = new Point(338, 39);
            btnFind.Width = 104;
            dlg.Controls.Add(btnFind);

            Label lblInfo = new Label
            {
                Location = new Point(18, 86),
                Size = new Size(424, 150),
                BackColor = Theme.BgInput,
                BorderStyle = BorderStyle.FixedSingle,
                Padding = new Padding(10),
                Font = Theme.FontMono,
                ForeColor = Theme.TextPrimary,
                Text = "Ingresa el serial o PIN y pulsa Buscar."
            };
            dlg.Controls.Add(lblInfo);

            Button btnAction = (mode == "anula")
                ? Theme.CreateDangerButton("Confirmar Anulacion", 38)
                : Theme.CreatePrimaryButton(mode == "traer" ? "Cargar al Ticket" : "Pagar Premio Ahora", 38);
            btnAction.Location = new Point(18, 254);
            btnAction.Width = 220;
            btnAction.Enabled = false;
            dlg.Controls.Add(btnAction);

            Button btnReprint = Theme.CreateSecondaryButton("Reimprimir", 38);
            btnReprint.Location = new Point(250, 254);
            btnReprint.Width = 110;
            btnReprint.Enabled = false;
            dlg.Controls.Add(btnReprint);

            Ticket currentFound = null;

            btnFind.Click += async delegate
            {
                btnAction.Enabled = false;
                btnReprint.Enabled = false;
                currentFound = null;
                try
                {
                    currentFound = await _api.VerifyTicketAsync(txtQ.Text);
                    lblInfo.ForeColor = (currentFound.status == "premiado") ? Theme.EmeraldText : Theme.TextPrimary;
                    lblInfo.Text =
                        "SERIAL:  " + currentFound.serial + "\n" +
                        "AGENCIA: " + currentFound.agency_name + "\n" +
                        "ESTADO:  " + FormatHelpers.StatusLabel(currentFound.status).ToUpperInvariant() + "\n" +
                        "JUGADO:  " + FormatHelpers.FormatMoney(currentFound.total_amount, currentFound.currency) + "\n" +
                        "PREMIO:  " + FormatHelpers.FormatMoney(currentFound.total_prize, currentFound.currency);
                    btnReprint.Enabled = true;

                    if (mode == "pagar") btnAction.Enabled = (currentFound.status == "premiado");
                    else if (mode == "anula") btnAction.Enabled = (currentFound.status == "pendiente");
                    else if (mode == "traer") btnAction.Enabled = (currentFound.items != null && currentFound.items.Count > 0);
                }
                catch (Exception ex)
                {
                    lblInfo.ForeColor = Theme.RoseText;
                    lblInfo.Text = ex.Message;
                }
            };

            btnAction.Click += async delegate
            {
                if (currentFound == null) return;
                try
                {
                    if (mode == "pagar")
                    {
                        currentFound = await _api.PayTicketAsync(currentFound.id);
                        lblInfo.ForeColor = Theme.EmeraldText;
                        lblInfo.Text = "PREMIO PAGADO EXITOSAMENTE\n\nSERIAL: " + currentFound.serial + "\nMONTO:  " + FormatHelpers.FormatMoney(currentFound.total_prize, currentFound.currency);
                        btnAction.Enabled = false;
                    }
                    else if (mode == "anula")
                    {
                        currentFound = await _api.VoidTicketAsync(currentFound.id, "Anulado desde Taquilla Windows");
                        lblInfo.ForeColor = Theme.RoseText;
                        lblInfo.Text = "TICKET ANULADO\n\nSERIAL: " + currentFound.serial;
                        btnAction.Enabled = false;
                    }
                    else if (mode == "traer")
                    {
                        CloneFoundTicketToSlip(currentFound);
                        dlg.Close();
                    }
                }
                catch (Exception ex)
                {
                    MessageBox.Show(ex.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            };

            btnReprint.Click += delegate
            {
                if (currentFound != null) TryPrintWithFeedback(currentFound, true);
            };

            dlg.AcceptButton = btnFind;
            dlg.ShowDialog(this);
        }

        private void CloneFoundTicketToSlip(Ticket source)
        {
            if (source == null || source.items == null) return;
            _plays.Clear();
            string dateIso = _dtpPosDate.Value.ToString("yyyy-MM-dd");
            string curr = (_cmbCurrency.SelectedItem != null) ? _cmbCurrency.SelectedItem.ToString() : "Bs.";

            foreach (TicketItem item in source.items)
            {
                DrawOption openOpt = _allDrawOptions.Find(delegate(DrawOption o) { return !o.Closed && o.Product.id == item.product_id; });
                string timeToUse = (openOpt != null) ? openOpt.DrawTime : item.draw_time;
                _plays.Add(new DraftPlay
                {
                    Key = item.product_id + "-" + dateIso + "-" + timeToUse + "-" + item.animal_number,
                    ProductId = item.product_id,
                    ProductName = item.product_name,
                    ProductCode = item.product_code,
                    GameTypeCode = item.game_type_code,
                    GameTypeName = item.game_type_name,
                    Selections = item.selections,
                    DrawDate = dateIso,
                    DrawTime = timeToUse,
                    AnimalNumber = item.animal_number,
                    AnimalName = item.animal_name,
                    Amount = item.amount,
                    PayoutMultiplier = item.payout_multiplier,
                    Currency = curr
                });
            }
            RefreshSlipGrid();
            RenderAnimalBoard();
            _lblPosFeedback.ForeColor = Theme.EmeraldText;
            _lblPosFeedback.Text = "Cargadas " + _plays.Count + " jugadas del ticket " + source.serial + ".";
        }

        // =====================================================================
        // TICKETS, CUADRE, RESULTS & PRINTER HANDLERS
        // =====================================================================
        private Ticket GetSelectedTicketRow()
        {
            if (_gridTickets.SelectedRows.Count == 0) return null;
            int idx = _gridTickets.SelectedRows[0].Index;
            if (idx < 0 || idx >= _loadedTickets.Count) return null;
            return _loadedTickets[idx];
        }

        private async Task RefreshTicketsAndReportAsync()
        {
            try
            {
                string rawFrom = _dtpRepFrom.Value.ToString("yyyy-MM-dd");
                string rawTo = _dtpRepTo.Value.ToString("yyyy-MM-dd");
                string fromIso;
                string toIso;
                ApiClient.ClampDateRangeMax7Days(rawFrom, rawTo, out fromIso, out toIso);
                if (fromIso != rawFrom || toIso != rawTo)
                {
                    _dtpRepFrom.Value = DateTime.ParseExact(fromIso, "yyyy-MM-dd", CultureInfo.InvariantCulture);
                    _dtpRepTo.Value = DateTime.ParseExact(toIso, "yyyy-MM-dd", CultureInfo.InvariantCulture);
                }
                string statusRaw = (_cmbStatus.SelectedItem != null) ? _cmbStatus.SelectedItem.ToString() : "vendidos|Todos";
                string statusCode = statusRaw.Split('|')[0];

                SalesReportResponse rep = await _api.GetReportsAsync(fromIso, toIso);
                if (rep != null && rep.summary != null)
                {
                    _lblKpiVentas.Text = FormatHelpers.FormatMoney(rep.summary.gross_sales, "Bs.");
                    _lblKpiComision.Text = FormatHelpers.FormatMoney(rep.summary.total_commission, "Bs.");
                    _lblKpiPremios.Text = FormatHelpers.FormatMoney(rep.summary.prizes_generated, "Bs.");
                    _lblKpiPorPagar.Text = FormatHelpers.FormatMoney(rep.summary.prizes_unpaid, "Bs.");
                    _lblKpiNeto.Text = FormatHelpers.FormatMoney(rep.summary.net_profit, "Bs.");
                }

                _loadedTickets = await _api.GetTicketsAsync(statusCode, fromIso, toIso, _txtTicketSearch.Text, 150, 0);
                _gridTickets.Rows.Clear();
                foreach (Ticket t in _loadedTickets)
                {
                    string summary = (t.items != null ? t.items.Count : 0) + " jugada(s)";
                    if (t.items != null && t.items.Count > 0)
                    {
                        TicketItem firstItem = t.items[0];
                        string typeTag = (firstItem.selections != null && firstItem.selections.Count > 1) ||
                                         string.Equals(firstItem.game_type_code, "TRIPLETAS", StringComparison.OrdinalIgnoreCase)
                            ? "[TRIPLETA] "
                            : "";
                        summary += ": " + typeTag + firstItem.product_code + " #" + firstItem.animal_number;
                        if (t.items.Count > 1) summary += " +" + (t.items.Count - 1);
                    }
                    string created = (t.created_at != null && t.created_at.Length >= 16) ? t.created_at.Substring(0, 16) : (t.created_at ?? "");
                    _gridTickets.Rows.Add(
                        t.serial,
                        t.verification_code,
                        created,
                        summary,
                        FormatHelpers.FormatMoney(t.total_amount, t.currency),
                        t.total_prize > 0 ? FormatHelpers.FormatMoney(t.total_prize, t.currency) : "—",
                        FormatHelpers.StatusLabel(t.status)
                    );
                }
            }
            catch (Exception ex)
            {
                MessageBox.Show("Error consultando tickets: " + ex.Message, "MHplay", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private int GetSelectedResProductId()
        {
            if (_cmbResProduct == null) return 0;
            var item = _cmbResProduct.SelectedItem as ProductFilterItem;
            return item != null ? item.Id : 0;
        }

        private string GetSelectedResDrawTime()
        {
            if (_cmbResTime == null) return "";
            var item = _cmbResTime.SelectedItem as TimeFilterItem;
            return item != null ? (item.Value ?? "") : "";
        }

        private void PopulateResultsFilters()
        {
            if (_cmbResProduct == null) return;
            int prevProdId = GetSelectedResProductId();
            string prevTime = GetSelectedResDrawTime();

            _suppressResultsEvents = true;
            _cmbResProduct.Items.Clear();
            _cmbResProduct.Items.Add(new ProductFilterItem { Id = 0, Name = "Todos los Productos" });
            int selectedIdx = 0;
            foreach (LotteryProduct p in _products)
            {
                int idx = _cmbResProduct.Items.Add(new ProductFilterItem
                {
                    Id = p.id,
                    Name = p.name + " (" + p.code + ")"
                });
                if (p.id == prevProdId) selectedIdx = idx;
            }
            _cmbResProduct.SelectedIndex = selectedIdx;
            _suppressResultsEvents = false;

            PopulateResultsTimeFilter(prevTime);
        }

        private void PopulateResultsTimeFilter(string preferredTime)
        {
            if (_cmbResTime == null) return;
            int prodId = GetSelectedResProductId();
            var uniqueTimes = new List<string>();

            if (prodId > 0)
            {
                LotteryProduct prod = _products.Find(delegate(LotteryProduct p) { return p.id == prodId; });
                if (prod != null && prod.draw_times != null)
                {
                    foreach (string t in prod.draw_times)
                    {
                        if (!string.IsNullOrWhiteSpace(t) && !uniqueTimes.Contains(t))
                        {
                            uniqueTimes.Add(t);
                        }
                    }
                }
            }
            else
            {
                foreach (LotteryProduct p in _products)
                {
                    if (p.draw_times == null) continue;
                    foreach (string t in p.draw_times)
                    {
                        if (!string.IsNullOrWhiteSpace(t) && !uniqueTimes.Contains(t))
                        {
                            uniqueTimes.Add(t);
                        }
                    }
                }
                uniqueTimes.Sort(StringComparer.Ordinal);
            }

            _suppressResultsEvents = true;
            _cmbResTime.Items.Clear();
            _cmbResTime.Items.Add(new TimeFilterItem { Value = "", Label = "Todos los Horarios" });
            int selectedIdx = 0;
            foreach (string t in uniqueTimes)
            {
                int idx = _cmbResTime.Items.Add(new TimeFilterItem
                {
                    Value = t,
                    Label = FormatHelpers.FormatDrawTime12h(t) + " (" + t + ")"
                });
                if (!string.IsNullOrEmpty(preferredTime) && t == preferredTime)
                {
                    selectedIdx = idx;
                }
            }
            _cmbResTime.SelectedIndex = selectedIdx;
            _suppressResultsEvents = false;
        }

        private async Task RefreshResultsAsync()
        {
            _resultsLoading = true;
            RenderResultsGrouped();
            try
            {
                string dateIso = _dtpResDate.Value.ToString("yyyy-MM-dd");
                List<DrawResult> draws = await _api.GetDrawsAsync(dateIso);
                _loadedResults = draws ?? new List<DrawResult>();
            }
            catch (Exception ex)
            {
                _loadedResults = new List<DrawResult>();
                MessageBox.Show("Error consultando resultados: " + ex.Message, "MHplay", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                _resultsLoading = false;
                RenderResultsGrouped();
            }
        }

        private void RenderResultsGrouped()
        {
            if (_resultsScrollHost == null) return;

            string dateIso = _dtpResDate.Value.ToString("yyyy-MM-dd");
            int selectedProdId = GetSelectedResProductId();
            string selectedTime = GetSelectedResDrawTime();
            string query = (_txtResSearch != null ? _txtResSearch.Text : "").Trim().ToLowerInvariant();

            DateTime caracasNow = GetCaracasNow();
            string todayIso = caracasNow.ToString("yyyy-MM-dd");
            string currentTime = caracasNow.ToString("HH:mm");

            var seen = new HashSet<string>();
            var filtered = new List<DrawResult>();

            foreach (DrawResult d in _loadedResults)
            {
                if (d == null) continue;
                if (!string.Equals(d.draw_date, dateIso, StringComparison.Ordinal)) continue;
                if (string.Equals(dateIso, todayIso, StringComparison.Ordinal) &&
                    string.CompareOrdinal(d.draw_time ?? "", currentTime) > 0)
                {
                    continue;
                }
                if (selectedProdId > 0 && d.product_id != selectedProdId) continue;
                if (!string.IsNullOrEmpty(selectedTime) && !string.Equals(d.draw_time, selectedTime, StringComparison.Ordinal)) continue;

                LotteryProduct prod = _products.Find(delegate(LotteryProduct p) { return p.id == d.product_id; });
                if (prod != null && prod.draw_times != null && prod.draw_times.Count > 0)
                {
                    if (!prod.draw_times.Contains(d.draw_time)) continue;
                }

                if (!string.IsNullOrEmpty(query))
                {
                    string hay = ((d.product_name ?? "") + " " + (d.product_code ?? "") + " " + (d.winning_number ?? "") + " " + (d.winning_animal ?? "")).ToLowerInvariant();
                    if (!hay.Contains(query)) continue;
                }

                string dedupeKey = d.product_id + "-" + d.draw_date + "-" + d.draw_time;
                if (seen.Add(dedupeKey))
                {
                    filtered.Add(d);
                }
            }

            filtered.Sort(delegate(DrawResult a, DrawResult b)
            {
                return string.CompareOrdinal(a.draw_time ?? "", b.draw_time ?? "");
            });

            var groupOrder = new List<string>();
            var groupMap = new Dictionary<string, ResultGroup>();
            foreach (DrawResult d in filtered)
            {
                string gKey = d.product_id + "-" + (d.product_name ?? "");
                ResultGroup grp;
                if (!groupMap.TryGetValue(gKey, out grp))
                {
                    grp = new ResultGroup
                    {
                        ProductName = d.product_name ?? "",
                        ProductCode = d.product_code ?? "",
                        Draws = new List<DrawResult>()
                    };
                    groupMap[gKey] = grp;
                    groupOrder.Add(gKey);
                }
                grp.Draws.Add(d);
            }

            _lblResultsHeaderTitle.Text = "Resultados Ganadores para el " + dateIso;
            _lblResultsTotalCount.Text = filtered.Count + " sorteos";

            _resultsScrollHost.SuspendLayout();
            _resultsScrollHost.AutoScrollPosition = new Point(0, 0);
            _resultsScrollHost.Controls.Clear();

            int hostWidth = Math.Max(320, _resultsScrollHost.ClientSize.Width);

            if (_resultsLoading)
            {
                Label lblLoad = new Label
                {
                    Location = new Point(0, 20),
                    Size = new Size(hostWidth, 90),
                    Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Font = Theme.FontSmall,
                    ForeColor = Theme.TextMuted,
                    Text = "Consultando resultados oficiales del dia..."
                };
                _resultsScrollHost.Controls.Add(lblLoad);
                _resultsScrollHost.ResumeLayout(true);
                return;
            }

            if (groupOrder.Count == 0)
            {
                Label lblEmpty = new Label
                {
                    Location = new Point(0, 20),
                    Size = new Size(hostWidth, 90),
                    Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Font = Theme.FontBody,
                    ForeColor = Theme.TextMuted,
                    Text = "No hay resultados ganadores publicados para la fecha " + dateIso + " y filtros seleccionados."
                };
                _resultsScrollHost.Controls.Add(lblEmpty);
                _resultsScrollHost.ResumeLayout(true);
                return;
            }

            const int headerH = 34;
            const int subHeaderH = 26;
            const int rowH = 38;
            int y = 0;

            foreach (string gKey in groupOrder)
            {
                ResultGroup grp = groupMap[gKey];
                int panelHeight = headerH + subHeaderH + (grp.Draws.Count * rowH);

                var grpPanel = new DoubleBufferedPanel
                {
                    Location = new Point(0, y),
                    Size = new Size(hostWidth, panelHeight),
                    Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
                    BackColor = Color.FromArgb(8, 14, 20),
                    Tag = grp
                };

                grpPanel.Paint += delegate(object sender, PaintEventArgs e)
                {
                    Control pCtrl = sender as Control;
                    ResultGroup capturedGrp = pCtrl != null ? (pCtrl.Tag as ResultGroup) : null;
                    if (pCtrl == null || capturedGrp == null) return;

                    Graphics g = e.Graphics;
                    int w = pCtrl.ClientSize.Width;
                    int col2X = Math.Max(220, w / 3);

                    // Group title header (e.g. "Triple Centena (TPC)")
                    using (var headerBrush = new SolidBrush(Color.FromArgb(24, 34, 46)))
                    {
                        g.FillRectangle(headerBrush, 0, 0, w, headerH);
                    }
                    TextRenderer.DrawText(
                        g,
                        capturedGrp.ProductName + " (" + capturedGrp.ProductCode + ")",
                        Theme.FontBodyBold,
                        new Rectangle(16, 0, Math.Max(100, w - 120), headerH),
                        Color.White,
                        TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis
                    );
                    TextRenderer.DrawText(
                        g,
                        capturedGrp.Draws.Count + " sorteos",
                        Theme.FontSmall,
                        new Rectangle(Math.Max(0, w - 110), 0, 94, headerH),
                        Theme.TextMuted,
                        TextFormatFlags.VerticalCenter | TextFormatFlags.Right
                    );

                    // Column subheader
                    using (var subBrush = new SolidBrush(Color.FromArgb(13, 20, 28)))
                    {
                        g.FillRectangle(subBrush, 0, headerH, w, subHeaderH);
                    }
                    using (var borderPen = new Pen(Color.FromArgb(30, 42, 56)))
                    {
                        g.DrawLine(borderPen, 0, headerH + subHeaderH - 1, w, headerH + subHeaderH - 1);
                    }
                    TextRenderer.DrawText(
                        g,
                        "Horario",
                        Theme.FontSmall,
                        new Rectangle(16, headerH, col2X - 24, subHeaderH),
                        Theme.TextMuted,
                        TextFormatFlags.VerticalCenter | TextFormatFlags.Left
                    );
                    TextRenderer.DrawText(
                        g,
                        "Número / Animalito Ganador",
                        Theme.FontSmall,
                        new Rectangle(col2X, headerH, Math.Max(100, w - col2X - 16), subHeaderH),
                        Theme.TextMuted,
                        TextFormatFlags.VerticalCenter | TextFormatFlags.Left
                    );

                    // Rows
                    int ry = headerH + subHeaderH;
                    using (var rowEven = new SolidBrush(Color.FromArgb(8, 14, 20)))
                    using (var rowOdd = new SolidBrush(Color.FromArgb(11, 18, 26)))
                    using (var rowLine = new Pen(Color.FromArgb(22, 33, 45)))
                    {
                        for (int i = 0; i < capturedGrp.Draws.Count; i++)
                        {
                            DrawResult d = capturedGrp.Draws[i];
                            g.FillRectangle(i % 2 == 0 ? rowEven : rowOdd, 0, ry, w, rowH);
                            g.DrawLine(rowLine, 0, ry + rowH - 1, w, ry + rowH - 1);

                            string time12 = FormatHelpers.FormatDrawTime12h(d.draw_time);
                            Size timeSize = TextRenderer.MeasureText(g, time12, Theme.FontMono, new Size(col2X - 24, rowH), TextFormatFlags.NoPadding);
                            TextRenderer.DrawText(
                                g,
                                time12,
                                Theme.FontMono,
                                new Rectangle(16, ry, timeSize.Width + 6, rowH),
                                Theme.TextPrimary,
                                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.NoPadding
                            );
                            TextRenderer.DrawText(
                                g,
                                "(" + (d.draw_time ?? "") + ")",
                                Theme.FontSmall,
                                new Rectangle(16 + timeSize.Width + 10, ry, Math.Max(60, col2X - (16 + timeSize.Width + 14)), rowH),
                                Theme.TextMuted,
                                TextFormatFlags.VerticalCenter | TextFormatFlags.Left
                            );

                            string winnerText = "#" + (d.winning_number ?? "") + " " + (d.winning_animal ?? "");
                            TextRenderer.DrawText(
                                g,
                                winnerText,
                                Theme.FontMonoBold,
                                new Rectangle(col2X, ry, Math.Max(120, w - col2X - 16), rowH),
                                Theme.EmeraldText,
                                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis
                            );

                            ry += rowH;
                        }
                    }
                };

                _resultsScrollHost.Controls.Add(grpPanel);
                y += panelHeight;
            }

            _resultsScrollHost.ResumeLayout(true);
        }

        private async Task SavePrinterSettingsAsync()
        {
            _lblPrinterFeedback.Text = "";
            _config.PrinterName = (_cmbPrinter.SelectedItem != null) ? _cmbPrinter.SelectedItem.ToString() : "";
            _config.UseRawEscPos = (_cmbPrintMode.SelectedIndex == 0);
            _config.Save();

            var next = new ServerPrinterSettings
            {
                paper_width = (_cmbPaperWidth.SelectedIndex == 1) ? "80mm" : "58mm",
                copies = int.Parse(_cmbCopies.SelectedItem != null ? _cmbCopies.SelectedItem.ToString() : "1"),
                header_title = _txtHeaderTitle.Text.Trim(),
                header_subtitle = _txtHeaderSubtitle.Text.Trim(),
                footer_note = _txtFooterNote.Text.Trim(),
                auto_print = _chkAutoPrint.Checked ? 1 : 0,
                show_qr = _chkShowQr.Checked ? 1 : 0
            };

            try
            {
                _printerSettings = await _api.SavePrinterSettingsAsync(next);
                _lblPrinterFeedback.ForeColor = Theme.EmeraldText;
                _lblPrinterFeedback.Text = "Configuracion guardada correctamente.";
            }
            catch (Exception ex)
            {
                _lblPrinterFeedback.ForeColor = Theme.RoseText;
                _lblPrinterFeedback.Text = "Guardado local OK, pero fallo sincronizar con servidor: " + ex.Message;
            }
        }

        private void PrintTestTicket()
        {
            _config.PrinterName = (_cmbPrinter.SelectedItem != null) ? _cmbPrinter.SelectedItem.ToString() : "";
            _config.UseRawEscPos = (_cmbPrintMode.SelectedIndex == 0);

            var previewSettings = new ServerPrinterSettings
            {
                paper_width = (_cmbPaperWidth.SelectedIndex == 1) ? "80mm" : "58mm",
                copies = 1,
                header_title = _txtHeaderTitle.Text.Trim(),
                header_subtitle = _txtHeaderSubtitle.Text.Trim(),
                footer_note = _txtFooterNote.Text.Trim(),
                show_qr = _chkShowQr.Checked ? 1 : 0
            };

            var sample = new Ticket
            {
                serial = "TK-PRUEBA-0001",
                verification_code = "492817",
                agency_name = _user.name,
                agency_code = _user.code,
                currency = "Bs.",
                total_amount = 190,
                created_at = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"),
                items = new List<TicketItem>
                {
                    new TicketItem { product_name = "Guacharo Activo", product_code = "GA", draw_time = "11:00", animal_number = "75", animal_name = "Guacharo", amount = 50 },
                    new TicketItem { product_name = "Lotto Activo", product_code = "LA", draw_time = "12:00", animal_number = "05", animal_name = "Leon", amount = 70 },
                    new TicketItem { product_name = "Lotto Activo", product_code = "LA", draw_time = "12:00", animal_number = "12", animal_name = "Caballo", amount = 30 },
                    new TicketItem { product_name = "Lotto Activo", product_code = "LA", draw_time = "12:00", animal_number = "24", animal_name = "Iguana", amount = 40 }
                }
            };

            try
            {
                ThermalPrinter.PrintTicket(sample, previewSettings, _config);
                _lblPrinterFeedback.ForeColor = Theme.EmeraldText;
                _lblPrinterFeedback.Text = "Ticket de prueba enviado a la impresora termica.";
            }
            catch (Exception ex)
            {
                _lblPrinterFeedback.ForeColor = Theme.RoseText;
                _lblPrinterFeedback.Text = ex.Message;
            }
        }

        private async Task CheckForUpdatesAsync(bool silent)
        {
            if (_btnCheckUpdate != null && !_btnCheckUpdate.IsDisposed)
            {
                _btnCheckUpdate.Enabled = false;
                _btnCheckUpdate.Text = "Buscando...";
            }
            if (!silent && _lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
            {
                _lblUpdateStatus.ForeColor = Theme.TextSecondary;
                _lblUpdateStatus.Text = "Consultando ultima version disponible...";
            }

            try
            {
                UpdateCheckResult check = await UpdateChecker.CheckForUpdateAsync(_config, silent);
                if (IsDisposed) return;

                if (!check.SourceConfigured)
                {
                    if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                    {
                        _lblUpdateStatus.ForeColor = Theme.TextMuted;
                        _lblUpdateStatus.Text = "Compilacion local manual (v" + check.CurrentVersion + "). Las actualizaciones automaticas aplican al instalador publicado en GitHub Releases.";
                    }
                    if (!silent)
                    {
                        MessageBox.Show(
                            "Esta copia fue compilada localmente sin canal de GitHub Releases configurado.\n\nPara usar actualizaciones automaticas, instala la taquilla usando MHplay-Taquilla-Setup.exe descargado de GitHub Releases.",
                            "Actualizaciones MHplay",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Information
                        );
                    }
                    return;
                }

                if (!string.IsNullOrWhiteSpace(check.ErrorMessage))
                {
                    if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                    {
                        _lblUpdateStatus.ForeColor = Theme.AmberText;
                        _lblUpdateStatus.Text = "No se pudo consultar actualizaciones: " + check.ErrorMessage;
                    }
                    if (!silent)
                    {
                        MessageBox.Show(
                            "No se pudo verificar si hay actualizaciones:\n\n" + check.ErrorMessage,
                            "Actualizaciones MHplay",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Warning
                        );
                    }
                    return;
                }

                if (!check.HasUpdate)
                {
                    if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                    {
                        _lblUpdateStatus.ForeColor = Theme.EmeraldText;
                        _lblUpdateStatus.Text = "Tu taquilla ya esta actualizada (v" + check.CurrentVersion + ").";
                    }
                    if (!silent)
                    {
                        MessageBox.Show(
                            "Tu taquilla ya cuenta con la version mas reciente (v" + check.CurrentVersion + ").",
                            "Actualizaciones MHplay",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Information
                        );
                    }
                    return;
                }

                if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                {
                    _lblUpdateStatus.ForeColor = Theme.EmeraldText;
                    _lblUpdateStatus.Text = "Nueva version disponible: v" + check.LatestVersion + " (instalada: v" + check.CurrentVersion + ").";
                }

                if (silent && _updatePromptShown) return;
                _updatePromptShown = true;

                DialogResult ans = MessageBox.Show(
                    "Hay una nueva version disponible de MHplay Taquilla:\n\n" +
                    "  Version instalada: v" + check.CurrentVersion + "\n" +
                    "  Nueva version:     v" + check.LatestVersion + "\n\n" +
                    "Deseas descargar y ejecutar el instalador ahora?\n" +
                    "(Tu impresora, configuracion y estacion vinculada se conservaran intactas).",
                    "Nueva actualizacion disponible",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question
                );

                if (ans != DialogResult.Yes) return;

                if (_btnCheckUpdate != null && !_btnCheckUpdate.IsDisposed)
                {
                    _btnCheckUpdate.Text = "Descargando...";
                }
                if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                {
                    _lblUpdateStatus.ForeColor = Theme.TextSecondary;
                    _lblUpdateStatus.Text = "Descargando MHplay-Taquilla-Setup.exe (v" + check.LatestVersion + ")...";
                }

                string installerPath = await UpdateChecker.DownloadInstallerAsync(check);
                if (IsDisposed) return;

                UpdateChecker.LaunchSilentInstaller(installerPath);
                Application.Exit();
            }
            catch (Exception ex)
            {
                if (_lblUpdateStatus != null && !_lblUpdateStatus.IsDisposed)
                {
                    _lblUpdateStatus.ForeColor = Theme.RoseText;
                    _lblUpdateStatus.Text = "Error actualizando: " + ex.Message;
                }
                if (!silent)
                {
                    MessageBox.Show(
                        "No se pudo completar la descarga del instalador:\n\n" + ex.Message,
                        "Error al actualizar",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error
                    );
                }
            }
            finally
            {
                if (_btnCheckUpdate != null && !_btnCheckUpdate.IsDisposed)
                {
                    _btnCheckUpdate.Enabled = true;
                    _btnCheckUpdate.Text = "Buscar Actualizacion";
                }
            }
        }
    }
}
