using System;
using System.Drawing;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace MHplayTaquilla
{
    public class LoginForm : Form
    {
        private readonly LocalConfig _config;
        private TextBox _txtUser;
        private TextBox _txtPass;
        private Button _btnLogin;
        private Label _lblError;
        private PictureBox _btnUpdateIcon;
        private Label _lblUpdateCaption;
        private ToolTip _toolTip;
        private bool _checkingUpdate;

        public ApiClient AuthenticatedClient { get; private set; }
        public HierarchyNode AuthenticatedUser { get; private set; }

        public LoginForm(LocalConfig config)
        {
            _config = config;
            BuildUi();
        }

        private void BuildUi()
        {
            Text = "MHplay Taquilla — Acceso de Agencia";
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = true;
            ClientSize = new Size(460, 512);
            BackColor = Theme.BgCanvas;
            ForeColor = Theme.TextPrimary;
            Font = Theme.FontBody;
            Icon appIcon = Theme.LoadAppIcon();
            if (appIcon != null) Icon = appIcon;

            _toolTip = new ToolTip();

            // Version label top-left
            Label lblVersion = new Label
            {
                Text = "v" + BuildInfo.AppVersion,
                Location = new Point(16, 14),
                AutoSize = true,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Regular),
                ForeColor = Theme.TextMuted
            };
            Controls.Add(lblVersion);

            // Logo MHplay
            PictureBox picLogo = new PictureBox
            {
                Size = new Size(168, 128),
                Location = new Point((ClientSize.Width - 168) / 2, 22),
                SizeMode = PictureBoxSizeMode.Zoom,
                BackColor = Theme.BgCanvas
            };
            Image logo = Theme.LoadLogo();
            if (logo != null)
            {
                picLogo.Image = logo;
            }
            Controls.Add(picLogo);

            // Update button top-right (cyan icon)
            _btnUpdateIcon = new PictureBox
            {
                Size = new Size(46, 46),
                Location = new Point(ClientSize.Width - 74, 16),
                SizeMode = PictureBoxSizeMode.StretchImage,
                BackColor = Theme.BgSurface,
                BorderStyle = BorderStyle.FixedSingle,
                Cursor = Cursors.Hand
            };
            Image updImg = Theme.LoadUpdateIcon();
            if (updImg != null)
            {
                _btnUpdateIcon.Image = updImg;
            }
            else
            {
                _btnUpdateIcon.Paint += delegate(object sender, PaintEventArgs pe)
                {
                    using (Font f = new Font("Segoe UI", 16f, FontStyle.Bold))
                    using (Brush b = new SolidBrush(Color.FromArgb(56, 189, 248)))
                    {
                        pe.Graphics.DrawString("↻", f, b, 9f, 6f);
                    }
                };
            }
            _btnUpdateIcon.MouseEnter += delegate
            {
                _btnUpdateIcon.BackColor = Color.FromArgb(20, 42, 62);
            };
            _btnUpdateIcon.MouseLeave += delegate
            {
                _btnUpdateIcon.BackColor = Theme.BgSurface;
            };
            _btnUpdateIcon.Click += async delegate { await CheckUpdateFromLoginAsync(false); };
            _toolTip.SetToolTip(_btnUpdateIcon, "Buscar actualizacion de MHplay Taquilla");
            Controls.Add(_btnUpdateIcon);

            _lblUpdateCaption = new Label
            {
                Text = "Actualizar",
                Location = new Point(ClientSize.Width - 94, 65),
                Size = new Size(86, 18),
                TextAlign = ContentAlignment.MiddleCenter,
                Font = new Font("Segoe UI", 8f, FontStyle.Bold),
                ForeColor = Color.FromArgb(56, 189, 248),
                Cursor = Cursors.Hand
            };
            _lblUpdateCaption.Click += async delegate { await CheckUpdateFromLoginAsync(false); };
            _toolTip.SetToolTip(_lblUpdateCaption, "Buscar actualizacion de MHplay Taquilla");
            Controls.Add(_lblUpdateCaption);

            // Card container
            Panel card = new Panel
            {
                Location = new Point(28, 162),
                Size = new Size(404, 322),
                BackColor = Theme.BgSurface,
                BorderStyle = BorderStyle.FixedSingle
            };
            Controls.Add(card);

            Label lblTitle = new Label
            {
                Text = "Acceso a Taquilla",
                Location = new Point(22, 18),
                AutoSize = true,
                Font = Theme.FontTitle,
                ForeColor = Theme.TextPrimary
            };
            card.Controls.Add(lblTitle);

            Label lblSub = new Label
            {
                Text = "Ingresa el usuario y clave de tu agencia.",
                Location = new Point(22, 48),
                AutoSize = true,
                Font = Theme.FontSmall,
                ForeColor = Theme.TextMuted
            };
            card.Controls.Add(lblSub);

            // Username
            Label lblUser = new Label
            {
                Text = "Usuario de Agencia",
                Location = new Point(22, 84),
                AutoSize = true,
                Font = Theme.FontSmall,
                ForeColor = Theme.TextSecondary
            };
            card.Controls.Add(lblUser);

            _txtUser = Theme.CreateTextBox(true);
            _txtUser.Location = new Point(22, 106);
            _txtUser.Size = new Size(358, 30);
            _txtUser.Text = _config.LastUsername;
            card.Controls.Add(_txtUser);

            // Password
            Label lblPass = new Label
            {
                Text = "Contrasena",
                Location = new Point(22, 146),
                AutoSize = true,
                Font = Theme.FontSmall,
                ForeColor = Theme.TextSecondary
            };
            card.Controls.Add(lblPass);

            _txtPass = Theme.CreateTextBox(false);
            _txtPass.Location = new Point(22, 168);
            _txtPass.Size = new Size(358, 30);
            _txtPass.UseSystemPasswordChar = true;
            card.Controls.Add(_txtPass);

            // Error label
            _lblError = new Label
            {
                Location = new Point(22, 204),
                Size = new Size(358, 54),
                Font = Theme.FontSmall,
                ForeColor = Theme.RoseText,
                Text = ""
            };
            card.Controls.Add(_lblError);

            // Submit Button
            _btnLogin = Theme.CreatePrimaryButton("Abrir Taquilla", 40);
            _btnLogin.Location = new Point(22, 262);
            _btnLogin.Size = new Size(358, 40);
            _btnLogin.Click += OnLoginClick;
            card.Controls.Add(_btnLogin);

            AcceptButton = _btnLogin;

            Shown += async delegate
            {
                if (string.IsNullOrWhiteSpace(_txtUser.Text)) _txtUser.Focus();
                else _txtPass.Focus();
                await CheckUpdateFromLoginAsync(true);
            };
        }

        private async Task CheckUpdateFromLoginAsync(bool silent)
        {
            if (_checkingUpdate) return;
            _checkingUpdate = true;

            if (!silent)
            {
                _lblUpdateCaption.ForeColor = Theme.AmberText;
                _lblUpdateCaption.Text = "Buscando...";
                _btnUpdateIcon.Enabled = false;
            }

            try
            {
                UpdateCheckResult check = await UpdateChecker.CheckForUpdateAsync(_config, silent);
                if (IsDisposed) return;

                if (!check.SourceConfigured)
                {
                    _lblUpdateCaption.ForeColor = Color.FromArgb(56, 189, 248);
                    _lblUpdateCaption.Text = "Actualizar";
                    if (!silent)
                    {
                        MessageBox.Show(
                            "Esta copia fue compilada localmente (v" + check.CurrentVersion + ").\n\nPara recibir actualizaciones automaticas, instala MHplay-Taquilla-Setup.exe desde MHplay o GitHub Releases.",
                            "Actualizacion MHplay Taquilla",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Information
                        );
                    }
                    return;
                }

                if (!string.IsNullOrWhiteSpace(check.ErrorMessage))
                {
                    _lblUpdateCaption.ForeColor = Color.FromArgb(56, 189, 248);
                    _lblUpdateCaption.Text = "Actualizar";
                    if (!silent)
                    {
                        MessageBox.Show(
                            "No se pudo verificar actualizaciones:\n\n" + check.ErrorMessage,
                            "Actualizacion MHplay Taquilla",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Warning
                        );
                    }
                    return;
                }

                if (!check.HasUpdate)
                {
                    _lblUpdateCaption.ForeColor = Theme.EmeraldText;
                    _lblUpdateCaption.Text = "Al dia";
                    if (!silent)
                    {
                        MessageBox.Show(
                            "Tu taquilla ya cuenta con la version mas reciente (v" + check.CurrentVersion + ").",
                            "Actualizacion MHplay Taquilla",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Information
                        );
                    }
                    return;
                }

                _lblUpdateCaption.ForeColor = Theme.EmeraldText;
                _lblUpdateCaption.Text = "Nueva v" + check.LatestVersion;
                _toolTip.SetToolTip(_btnUpdateIcon, "Hay una nueva version disponible: v" + check.LatestVersion);

                if (silent) return;

                DialogResult ans = MessageBox.Show(
                    "Hay una nueva version disponible de MHplay Taquilla:\n\n" +
                    "  Version instalada: v" + check.CurrentVersion + "\n" +
                    "  Nueva version:     v" + check.LatestVersion + "\n\n" +
                    "Deseas descargar e instalar la actualizacion ahora?\n" +
                    "(Tu impresora, configuracion y estacion vinculada se conservaran intactas).",
                    "Actualizar MHplay Taquilla",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question
                );

                if (ans != DialogResult.Yes) return;

                _lblUpdateCaption.ForeColor = Theme.AmberText;
                _lblUpdateCaption.Text = "Bajando...";

                string installerPath = await UpdateChecker.DownloadInstallerAsync(check);
                if (IsDisposed) return;

                UpdateChecker.LaunchSilentInstaller(installerPath);
                Application.Exit();
            }
            catch (Exception ex)
            {
                if (IsDisposed || Disposing) return;
                _lblUpdateCaption.ForeColor = Color.FromArgb(56, 189, 248);
                _lblUpdateCaption.Text = "Actualizar";
                if (!silent)
                {
                    MessageBox.Show(
                        "No se pudo descargar el instalador:\n\n" + ex.Message,
                        "Error al actualizar",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error
                    );
                }
            }
            finally
            {
                _checkingUpdate = false;
                if (!_btnUpdateIcon.IsDisposed)
                {
                    _btnUpdateIcon.Enabled = true;
                }
            }
        }

        private async void OnLoginClick(object sender, EventArgs e)
        {
            _lblError.Text = "";
            string serverUrl = string.IsNullOrWhiteSpace(_config.ServerUrl)
                ? LocalConfig.DefaultSupabaseUrl
                : _config.ServerUrl.Trim();
            string user = _txtUser.Text.Trim();
            string pass = _txtPass.Text;

            if (string.IsNullOrEmpty(user) || string.IsNullOrEmpty(pass))
            {
                _lblError.Text = "Completa usuario y contrasena.";
                return;
            }

            _btnLogin.Enabled = false;
            _btnLogin.Text = "Conectando...";

            try
            {
                string deviceId = _config.EnsureDeviceId();
                var client = new ApiClient(serverUrl, _config.SupabaseApiKey, deviceId);
                HierarchyNode node = await client.LoginAsync(user, pass);

                _config.ServerUrl = client.ConfiguredBaseUrl;
                _config.LastUsername = user;
                _config.Save();

                AuthenticatedClient = client;
                AuthenticatedUser = node;
                DialogResult = DialogResult.OK;
                Close();
            }
            catch (Exception ex)
            {
                _lblError.Text = ex.Message;
            }
            finally
            {
                _btnLogin.Enabled = true;
                _btnLogin.Text = "Abrir Taquilla";
            }
        }
    }
}
