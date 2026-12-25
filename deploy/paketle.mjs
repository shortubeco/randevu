// Sunucuya yüklenecek dosyaları hazırlar: node deploy/paketle.mjs
//
// Önce derleme gerekir:  apps/api → npm run build,  apps/web → npm run build
// Çıktı (deploy/cikti/, git'e girmez):
//   randevu-app.zip        → cPanel ev klasörüne açılır (randevu-app/dist, web, package.json)
//   1-kurulum.sql          → tablolar + il/ilçe listesi
//   2-ornek-veri.sql       → örnek işletmeler, kuaförler, randevular, yorumlar
import { execFileSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const api = join(root, 'apps/api');
const web = join(root, 'apps/web');
const out = join(import.meta.dirname, 'cikti');
const app = join(out, 'randevu-app');

for (const f of [join(api, 'dist/main.js'), join(web, 'dist/index.html')]) {
  if (!existsSync(f)) throw new Error(`Önce derleyin, dosya yok: ${f}`);
}

rmSync(out, { recursive: true, force: true });
mkdirSync(app, { recursive: true });

// Yalnızca çalışan kod; tip ve kaynak haritası dosyaları yüklenmez.
cpSync(join(api, 'dist'), join(app, 'dist'), {
  recursive: true,
  filter: (src) => !/\.(d\.ts|map|tsbuildinfo)$/.test(src),
});
// .htaccess yüklenmez: yönlendirmeleri Node uygulaması yapar (apps/api/src/web-panel.ts).
cpSync(join(web, 'dist'), join(app, 'web'), { recursive: true, filter: (src) => !src.endsWith('.htaccess') });

// Sunucuda denenmiş sürümlerin aynısı kurulsun diye bağımlılıklar tam sürümle yazılır.
const pkg = JSON.parse(readFileSync(join(api, 'package.json'), 'utf8'));
const dependencies = Object.fromEntries(
  Object.keys(pkg.dependencies).map((name) => [
    name,
    JSON.parse(readFileSync(join(api, 'node_modules', name, 'package.json'), 'utf8')).version,
  ]),
);
writeFileSync(
  join(app, 'package.json'),
  JSON.stringify(
    { name: pkg.name, version: pkg.version, private: true, main: 'dist/main.js', scripts: { start: pkg.scripts.start }, engines: pkg.engines, dependencies },
    null,
    2,
  ) + '\n',
);

const sql = (...names) => names.map((n) => readFileSync(join(api, 'db', `saas-${n}.sql`), 'utf8')).join('\n\n');
writeFileSync(join(out, '1-kurulum.sql'), sql('schema', 'il-ilce'));
writeFileSync(join(out, '2-ornek-veri.sql'), sql('test-data', 'landing-reviews', 'bulk-test-data', 'bulk-test-data-city'));

// Windows'un kendi tar'ı ZIP üretir (Git Bash'teki GNU tar üretmez).
execFileSync('C:\\Windows\\System32\\tar.exe', ['-a', '-c', '-f', 'randevu-app.zip', 'randevu-app'], { cwd: out });
console.log('Hazır:', out);
