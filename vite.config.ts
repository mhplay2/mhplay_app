import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import fs from 'fs';
import path from 'path';
import {defineConfig} from 'vite';
import {VitePWA} from 'vite-plugin-pwa';

export default defineConfig(() => {
  return {
    plugins: [
      react(),
      tailwindcss(),
      VitePWA({
        registerType: 'autoUpdate',
        includeAssets: [
          'icon.svg',
          'apple-touch-icon.png',
          'assets/aistudio/image_ddb9b366.png',
        ],
        manifest: {
          id: '/taquilla',
          name: 'MHplay Taquilla — Punto de Venta de Animalitos',
          short_name: 'MHplay Taquilla',
          description:
            'Taquilla liviana instalable para venta de loterías de animalitos con impresión térmica 58mm y 80mm.',
          lang: 'es',
          theme_color: '#091017',
          background_color: '#091017',
          display: 'standalone',
          start_url: '/taquilla',
          scope: '/',
          icons: [
            {
              src: '/pwa-192x192.png',
              sizes: '192x192',
              type: 'image/png',
              purpose: 'any',
            },
            {
              src: '/pwa-512x512.png',
              sizes: '512x512',
              type: 'image/png',
              purpose: 'any',
            },
            {
              src: '/pwa-maskable-512x512.png',
              sizes: '512x512',
              type: 'image/png',
              purpose: 'maskable',
            },
          ],
        },
        workbox: {
          globPatterns: ['**/*.{js,css,html,ico,png,svg,woff,woff2}'],
          globIgnores: ['assets/aistudio/**'],
          navigateFallback: null,
          runtimeCaching: [
            {
              urlPattern: /^https:\/\/fonts\.googleapis\.com\/.*/i,
              handler: 'CacheFirst',
              options: {
                cacheName: 'google-fonts-cache',
                expiration: {
                  maxEntries: 10,
                  maxAgeSeconds: 60 * 60 * 24 * 365,
                },
                cacheableResponse: {
                  statuses: [0, 200],
                },
              },
            },
            {
              urlPattern: /^https:\/\/fonts\.gstatic\.com\/.*/i,
              handler: 'CacheFirst',
              options: {
                cacheName: 'gstatic-fonts-cache',
                expiration: {
                  maxEntries: 10,
                  maxAgeSeconds: 60 * 60 * 24 * 365,
                },
                cacheableResponse: {
                  statuses: [0, 200],
                },
              },
            },
          ],
        },
        devOptions: {
          enabled: true,
          type: 'module',
        },
      }),
      // Generates dist/mhplay-config.json with the Cloudflare Pages VITE_SUPABASE_* env vars
      // so the Windows Taquilla (.exe) can connect using either *.pages.dev or Supabase URL.
      {
        name: 'emit-mhplay-runtime-config',
        apply: 'build',
        closeBundle(error?: Error): void {
          if (error) {
            return;
          }
          const distDir = path.resolve(__dirname, 'dist');
          if (!fs.existsSync(distDir)) {
            return;
          }
          const configPayload = {
            supabaseUrl:
              process.env.VITE_SUPABASE_URL || 'https://gfyklenmryccqyfgxqxq.supabase.co',
            supabasePublishableKey:
              process.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
              'sb_publishable_rVQ51cVdyeaNUjvikCSutA_R4cv1Nnu',
            taquillaPath: '/taquilla',
          };
          fs.writeFileSync(
            path.resolve(distDir, 'mhplay-config.json'),
            JSON.stringify(configPayload, null, 2) + '\n',
            'utf8'
          );
        },
      },
      // Copies src/assets into dist/ so root-relative URLs like
      // "/src/assets/images/..." (e.g. generate_image output) still resolve
      // in production builds. Do not remove.
      {
        name: 'copy-unbundled-src-assets',
        apply: 'build',
        closeBundle(error?: Error): void {
          if (error) {
            return;
          }
          const distDir = path.resolve(__dirname, 'dist');
          const srcAssets = path.resolve(__dirname, 'src/assets');
          const distAssets = path.resolve(distDir, 'src/assets');
          if (fs.existsSync(distDir) && fs.existsSync(srcAssets)) {
            fs.cpSync(srcAssets, distAssets, {recursive: true, force: true});
          }
        },
      },
      // Rebuilds dist/downloads/MHplay-Taquilla-Win7-11.zip directly from taquilla-winforms/
      // on every Vite production build so Cloudflare Pages (*.pages.dev) always serves the latest code.
      {
        name: 'emit-taquilla-win7-zip',
        apply: 'build',
        closeBundle(error?: Error): void {
          if (error) {
            return;
          }
          const distDir = path.resolve(__dirname, 'dist');
          const winformsDir = path.resolve(__dirname, 'taquilla-winforms');
          if (!fs.existsSync(distDir) || !fs.existsSync(winformsDir)) {
            return;
          }

          const allowedFiles = [
            'MHplayTaquilla.csproj',
            'App.config',
            'AssemblyInfo.cs',
            'BuildInfo.cs',
            'Program.cs',
            'Models.cs',
            'Theme.cs',
            'ApiClient.cs',
            'ThermalPrinter.cs',
            'UpdateChecker.cs',
            'LoginForm.cs',
            'MainPosForm.cs',
            'MHplay-Taquilla-Setup.iss',
            'COMPILAR-EXE-WINDOWS.bat',
            'LEEME.txt',
            'app.ico',
            'logo.png',
            'update_icon.png',
          ];

          const entries: {name: string; data: Buffer; mtime: Date}[] = [];
          for (const filename of allowedFiles) {
            const fullPath = path.join(winformsDir, filename);
            if (fs.existsSync(fullPath)) {
              const stat = fs.statSync(fullPath);
              let data = fs.readFileSync(fullPath);
              if (/\.(bat|cs|csproj|config|txt|ini)$/i.test(filename)) {
                const crlf = data.toString('utf8').replace(/\r?\n/g, '\r\n');
                data = Buffer.from(crlf, 'utf8');
              }
              entries.push({
                name: `MHplay-Taquilla-Win7/${filename}`,
                data,
                mtime: stat.mtime,
              });
            }
          }

          const supabaseUrl =
            process.env.VITE_SUPABASE_URL || 'https://gfyklenmryccqyfgxqxq.supabase.co';
          const supabaseKey =
            process.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
            'sb_publishable_rVQ51cVdyeaNUjvikCSutA_R4cv1Nnu';
          const iniContent = [
            '# Configuracion local de MHplay Taquilla (.NET Framework 4.x - Supabase Directo)',
            `ServerUrl=${supabaseUrl}`,
            `SupabaseApiKey=${supabaseKey}`,
            'PrinterName=',
            'UseRawEscPos=true',
            'LastUsername=',
            '',
          ].join('\r\n');

          entries.push({
            name: 'MHplay-Taquilla-Win7/mhplay-config.ini',
            data: Buffer.from(iniContent, 'utf8'),
            mtime: new Date(),
          });

          const crc32 = (buf: Buffer): number => {
            let crc = 0xffffffff;
            for (let i = 0; i < buf.length; i++) {
              crc ^= buf[i];
              for (let j = 0; j < 8; j++) {
                crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
              }
            }
            return (crc ^ 0xffffffff) >>> 0;
          };

          const toDosTimeDate = (d: Date): {time: number; date: number} => {
            const year = Math.max(1980, d.getFullYear());
            const month = d.getMonth() + 1;
            const day = d.getDate();
            const hours = d.getHours();
            const minutes = d.getMinutes();
            const seconds = d.getSeconds();
            return {
              time: ((hours & 0x1f) << 11) | ((minutes & 0x3f) << 5) | ((seconds >> 1) & 0x1f),
              date: (((year - 1980) & 0x7f) << 9) | ((month & 0x0f) << 5) | (day & 0x1f),
            };
          };

          const localParts: Buffer[] = [];
          const centralParts: Buffer[] = [];
          let offset = 0;

          for (const entry of entries) {
            const nameBuf = Buffer.from(entry.name, 'utf8');
            const data = entry.data;
            const crc = crc32(data);
            const {time, date} = toDosTimeDate(entry.mtime);

            const localHeader = Buffer.alloc(30);
            localHeader.writeUInt32LE(0x04034b50, 0);
            localHeader.writeUInt16LE(20, 4);
            localHeader.writeUInt16LE(0, 6);
            localHeader.writeUInt16LE(0, 8);
            localHeader.writeUInt16LE(time, 10);
            localHeader.writeUInt16LE(date, 12);
            localHeader.writeUInt32LE(crc, 14);
            localHeader.writeUInt32LE(data.length, 18);
            localHeader.writeUInt32LE(data.length, 22);
            localHeader.writeUInt16LE(nameBuf.length, 26);
            localHeader.writeUInt16LE(0, 28);

            localParts.push(localHeader, nameBuf, data);

            const centralHeader = Buffer.alloc(46);
            centralHeader.writeUInt32LE(0x02014b50, 0);
            centralHeader.writeUInt16LE(20, 4);
            centralHeader.writeUInt16LE(20, 6);
            centralHeader.writeUInt16LE(0, 8);
            centralHeader.writeUInt16LE(0, 10);
            centralHeader.writeUInt16LE(time, 12);
            centralHeader.writeUInt16LE(date, 14);
            centralHeader.writeUInt32LE(crc, 16);
            centralHeader.writeUInt32LE(data.length, 20);
            centralHeader.writeUInt32LE(data.length, 24);
            centralHeader.writeUInt16LE(nameBuf.length, 28);
            centralHeader.writeUInt16LE(0, 30);
            centralHeader.writeUInt16LE(0, 32);
            centralHeader.writeUInt16LE(0, 34);
            centralHeader.writeUInt16LE(0, 36);
            centralHeader.writeUInt32LE(0, 38);
            centralHeader.writeUInt32LE(offset, 42);

            centralParts.push(centralHeader, nameBuf);
            offset += localHeader.length + nameBuf.length + data.length;
          }

          const centralDir = Buffer.concat(centralParts);
          const eocd = Buffer.alloc(22);
          eocd.writeUInt32LE(0x06054b50, 0);
          eocd.writeUInt16LE(0, 4);
          eocd.writeUInt16LE(0, 6);
          eocd.writeUInt16LE(entries.length, 8);
          eocd.writeUInt16LE(entries.length, 10);
          eocd.writeUInt32LE(centralDir.length, 12);
          eocd.writeUInt32LE(offset, 16);
          eocd.writeUInt16LE(0, 20);

          const zipBuf = Buffer.concat([...localParts, centralDir, eocd]);
          const downloadsDir = path.resolve(distDir, 'downloads');
          fs.mkdirSync(downloadsDir, {recursive: true});
          fs.writeFileSync(path.resolve(downloadsDir, 'MHplay-Taquilla-Win7-11.zip'), zipBuf);
        },
      },
    ],
    build: {
      rollupOptions: {
        input: {
          main: path.resolve(__dirname, 'index.html'),
          taquilla: path.resolve(__dirname, 'taquilla.html'),
        },
      },
    },
    resolve: {
      alias: {
        '@': path.resolve(__dirname, '.'),
      },
    },
    server: {
      // HMR is disabled in AI Studio via DISABLE_HMR env var.
      // Do not modify—file watching is disabled to prevent flickering during agent edits.
      hmr: process.env.DISABLE_HMR !== 'true',
      // Disable file watching when DISABLE_HMR is true to save CPU during agent edits.
      watch: process.env.DISABLE_HMR === 'true' ? null : {},
    },
  };
});
