# Guía de Migración de Cuentas MHplay (Google AI Studio, GitHub, Supabase y Cloudflare)

Esta guía resume el orden recomendado para mover MHplay a un correo nuevo sin perder datos ni dañar el funcionamiento en producción.

---

## 1. Google AI Studio (Correo nuevo)

Tienes 2 formas de pasar el proyecto a tu nueva cuenta de Google:

1. **Opción rápida (Remix por enlace compartido)**:
   - Abre este proyecto en tu **Google AI Studio actual**.
   - Pulsa **Share** (arriba a la derecha) y activa el enlace para compartir.
   - Inicia sesión en Google AI Studio con tu **correo nuevo**, abre el enlace compartido y pulsa **Remix**.
   - Eso crea una copia completa del código en tu cuenta nueva.
2. **Opción por descarga / GitHub**:
   - Descarga el proyecto completo o súbelo a tu GitHub nuevo y ábrelo/impórtalo desde tu nueva cuenta de AI Studio.

---

## 2. GitHub (Cuenta nueva o cambio de correo)

- **Si solo quieres cambiar el correo en tu misma cuenta GitHub**:
  - Ve a **GitHub -> Settings -> Emails**, agrega tu correo nuevo, márcalo como **Primary** y elimina el anterior. Así no cambia `harlenk44/MHPLAY` y Cloudflare sigue conectado igual.
- **Si vas a crear una cuenta GitHub nueva**:
  1. Crea un repositorio nuevo en tu cuenta nueva (ej. `tu-usuario-nuevo/MHPLAY`).
  2. Sube todo el código del proyecto a la rama `main` (incluyendo la carpeta `.github/workflows/`).
  3. En el nuevo repositorio ve a **Actions** y ejecuta manualmente **Compilar MHplay Taquilla (.EXE Windows 7-11)** para generar el instalador `.exe` y el manifiesto `taquilla-version.json` ya apuntando al repositorio nuevo.
  4. En Cloudflare Pages agrega la variable de entorno `VITE_GITHUB_REPO=tu-usuario-nuevo/MHPLAY` para que el botón de descarga apunte al nuevo GitHub.

---

## 3. Supabase (Cuenta nueva con cuota gratuita de 5 GB limpia)

Crear un proyecto en una cuenta nueva de Supabase separa el tráfico de este sistema del proyecto anterior (y te da 5 GB/mes de Egress limpio).

1. Regístrate en **Supabase** con tu correo nuevo y crea un proyecto nuevo (ej. `mhplay-prod`).
2. **Copiar base de datos y TODOS los datos existentes** (usuarios, bancas, listeros, agencias, saldos, productos, tickets y resultados):
   - En el proyecto **viejo** -> botón **Connect** -> copia la URI de **Session Pooler** (puerto `5432`).
   - En el proyecto **nuevo** -> botón **Connect** -> copia la URI de **Session Pooler** (puerto `5432`).
   - En el **SQL Editor** del proyecto nuevo ejecuta primero:
     ```sql
     CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
     ```
   - Desde una PC con herramientas de PostgreSQL (`pg_dump` y `psql`), ejecuta:
     ```bash
     pg_dump "URI_POOLER_VIEJO" --schema=public --no-owner --no-privileges -f mhplay_backup.sql
     psql "URI_POOLER_NUEVO" -f mhplay_backup.sql
     ```
   - *(Si en vez de migrar datos prefieres iniciar una base de datos vacía desde cero, ejecuta en el SQL Editor del proyecto nuevo los archivos `supabase/migrations/001` hasta `030` en orden numérico).*
3. En el proyecto **nuevo** ve a **Project Settings -> Data API / API Keys** y copia:
   - **Project URL** (`https://NUEVO_ID.supabase.co`)
   - **Publishable Key** (`sb_publishable_...`)

---

## 4. Cloudflare Pages y Worker Cron

1. En **Cloudflare Dashboard -> Workers & Pages -> tu proyecto (`mhplay`)**:
   - Si creaste cuenta nueva de GitHub, reconecta el repositorio en **Settings -> Build & deployments**.
   - Si también vas a cambiar de correo en Cloudflare, crea el proyecto Pages en la nueva cuenta conectado al GitHub nuevo.
2. En **Settings -> Environment variables** (tanto **Production** como **Preview**), agrega/actualiza:
   - `VITE_SUPABASE_URL` = `https://NUEVO_ID.supabase.co`
   - `VITE_SUPABASE_PUBLISHABLE_KEY` = `sb_publishable_...`
   - `VITE_GITHUB_REPO` = `tu-usuario-nuevo/MHPLAY` *(si cambiaste de cuenta GitHub)*
3. Haz un **Retry deployment** (o un nuevo push a `main`) en Cloudflare Pages. Con eso Cloudflare regenerará automáticamente:
   - La web y PWA (`/taquilla`) apuntando al nuevo Supabase.
   - `/mhplay-config.json` con las credenciales nuevas.
   - `/downloads/MHplay-Taquilla-Win7-11.zip` con el `mhplay-config.ini` nuevo.
4. **Cloudflare Worker Cron (`cloudflare-cron/wrangler.toml`)**:
   - Actualiza sus 4 secretos en Cloudflare (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `MHPLAY_MASTER_USERNAME`, `MHPLAY_MASTER_PASSWORD`).
   - Si cambiaste de cuenta GitHub, agrega en el nuevo repo los secretos `CLOUDFLARE_API_TOKEN` y `CLOUDFLARE_ACCOUNT_ID` para `.github/workflows/deploy-worker.yml`.

---

## 5. Taquillas Windows (`.exe`) y APK Android

- **Taquillas Windows ya instaladas**: no hace falta modificar el código fuente de `taquilla-winforms/`. Pueden descargar el ZIP nuevo desde el portal desplegado, o simplemente editar su archivo `mhplay-config.ini` (al lado del `.exe`) poniendo:
  ```ini
  ServerUrl=https://tu-sitio.pages.dev
  ```
  (o directamente `ServerUrl=https://NUEVO_ID.supabase.co` y `SupabaseApiKey=sb_publishable_...`).
- **APK Android**: cuando ya tengas configurados `VITE_SUPABASE_URL` y `VITE_SUPABASE_PUBLISHABLE_KEY` en `.env`, vuelve a compilar el bundle con `npm run build:android` y genera el APK nuevo.
