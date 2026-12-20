import fs from 'fs';
import path from 'path';

const distAndroidDir = path.resolve(process.cwd(), 'dist-android');
const taquillaHtml = path.join(distAndroidDir, 'taquilla.html');
const indexHtml = path.join(distAndroidDir, 'index.html');
const downloadsDir = path.join(distAndroidDir, 'downloads');

if (!fs.existsSync(taquillaHtml)) {
  throw new Error('No se encontró dist-android/taquilla.html tras vite build.');
}

// Promote taquilla.html as the APK root entry point
fs.copyFileSync(taquillaHtml, indexHtml);

// Remove heavy Windows desktop bundles and server/hosting files from APK assets
for (const unused of [downloadsDir, path.join(distAndroidDir, 'supabase'), path.join(distAndroidDir, '_headers'), path.join(distAndroidDir, '_redirects')]) {
  if (fs.existsSync(unused)) {
    fs.rmSync(unused, {recursive: true, force: true});
  }
}

// Remove leftover PWA service worker files inside native APK bundle
for (const entry of fs.readdirSync(distAndroidDir)) {
  if (/^(sw|workbox-.*|registerSW)\.(js|mjs)$/i.test(entry) || entry === 'manifest.webmanifest') {
    fs.rmSync(path.join(distAndroidDir, entry), {force: true});
  }
}

// Keep only the official MHplay logo from assets/aistudio to keep the APK compact
const aistudioDir = path.join(distAndroidDir, 'assets', 'aistudio');
if (fs.existsSync(aistudioDir)) {
  for (const file of fs.readdirSync(aistudioDir)) {
    if (file !== 'image_ddb9b366.png') {
      fs.rmSync(path.join(aistudioDir, file), {recursive: true, force: true});
    }
  }
}

console.log('dist-android preparado con taquilla.html como entrada principal.');
