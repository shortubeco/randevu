import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { AppModule } from './app.module';
import { serveWebPanel } from './web-panel';

async function bootstrap() {
  const app = await NestFactory.create<NestExpressApplication>(AppModule);
  app.setGlobalPrefix('api/v1');
  // cPanel'de uygulama bir proxy arkasında çalışır; gerçek istemci IP'si için gerekli (istek sınırı).
  app.set('trust proxy', 1);
  app.disable('x-powered-by');

  // Panel ve API aynı alan adındadır (randevu.hakanegne.xyz); CORS yalnızca yerel geliştirme için gerekir.
  // Kimlik Bearer token ile taşındığı için çerez/credentials gerekmez.
  const origins = (process.env.CORS_ORIGINS ?? 'https://randevu.hakanegne.xyz,http://localhost:5173')
    .split(',')
    .map((o) => o.trim());
  app.enableCors({ origin: origins, methods: 'GET,POST,PUT,PATCH,DELETE,OPTIONS' });

  app.useGlobalPipes(
    new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }),
  );

  serveWebPanel(app);

  // cPanel Node.js App, uygulamaya PORT ortam değişkeni atar.
  const port = process.env.PORT ?? 3000;
  await app.listen(port);
}

bootstrap();
