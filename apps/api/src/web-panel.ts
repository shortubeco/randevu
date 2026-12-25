import { existsSync } from 'fs';
import { join, sep } from 'path';
import { NestExpressApplication } from '@nestjs/platform-express';
import type { NextFunction, Request, Response } from 'express';

// Web paneli (apps/web derlemesi) sunucuda dist/ ile yan yana duran web/ klasöründedir.
// Klasör yoksa (yerel geliştirme) yalnızca API çalışır.
const WEB_DIR = join(__dirname, '..', 'web');

export function serveWebPanel(app: NestExpressApplication): void {
  const index = join(WEB_DIR, 'index.html');
  if (!existsSync(index)) return;

  app.useStaticAssets(WEB_DIR, {
    index: false,
    setHeaders: (res, path) => {
      // assets/ altındaki dosya adlarında içerik özeti vardır; içerik değişince ad da değişir.
      const hashed = path.startsWith(join(WEB_DIR, 'assets') + sep);
      res.setHeader('Cache-Control', hashed ? 'public, max-age=31536000, immutable' : 'public, max-age=86400');
    },
  });

  // Tek sayfa uygulama: /giris, /panel gibi adresler index.html ile açılır.
  // /api adresleri ve uzantılı (dosya) adresler buraya düşmez; bulunamazsa 404 döner.
  app.use((req: Request, res: Response, next: NextFunction) => {
    const isPage = req.method === 'GET' || req.method === 'HEAD';
    if (!isPage || /^\/api(\/|$)/.test(req.path) || /\.[a-z0-9]+$/i.test(req.path)) return next();
    res.setHeader('Cache-Control', 'no-cache');
    res.sendFile(index);
  });
}
