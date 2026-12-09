using System;
using System.Net;
using System.Windows.Forms;

namespace MHplayTaquilla
{
    static class Program
    {
        [STAThread]
        static void Main()
        {
            // Indispensable en Windows 7 SP1 para conectar a servidores HTTPS modernos (TLS 1.2)
            // y habilitar conexiones paralelas sin esperar Expect: 100-continue
            try
            {
                ServicePointManager.SecurityProtocol =
                    (SecurityProtocolType)3072 |
                    (SecurityProtocolType)768 |
                    SecurityProtocolType.Tls;
                ServicePointManager.DefaultConnectionLimit = 16;
                ServicePointManager.Expect100Continue = false;
            }
            catch
            {
                // Ignore on runtimes where specific flags are unavailable
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            LocalConfig config = LocalConfig.Load();

            while (true)
            {
                ApiClient client = null;
                HierarchyNode user = null;

                using (var login = new LoginForm(config))
                {
                    if (login.ShowDialog() != DialogResult.OK)
                    {
                        break;
                    }
                    client = login.AuthenticatedClient;
                    user = login.AuthenticatedUser;
                }

                if (client == null || user == null)
                {
                    break;
                }

                bool wantsRelogin = false;
                using (var mainPos = new MainPosForm(client, user, config))
                {
                    Application.Run(mainPos);
                    wantsRelogin = mainPos.LoggedOutToLogin;
                }

                if (!wantsRelogin)
                {
                    break;
                }
            }
        }
    }
}
