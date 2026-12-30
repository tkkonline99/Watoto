import { NestFactory } from '@nestjs/core';
import { json, urlencoded } from 'express';
import helmet from 'helmet';
import { AppModule } from './app.module';
import { loadConfig } from './common/config/config';

async function bootstrap(): Promise<void> {
  const config = loadConfig();
  const app = await NestFactory.create(AppModule, { bodyParser: false });

  // Strict payload size caps prevent memory/DB exhaustion DoS.
  app.use(json({ limit: '512kb' }));
  app.use(urlencoded({ extended: false, limit: '64kb' }));

  app.use(
    helmet({
      contentSecurityPolicy: {
        directives: {
          defaultSrc: ["'none'"],
          frameAncestors: ["'none'"],
          baseUri: ["'none'"],
          formAction: ["'none'"],
        },
      },
      frameguard: { action: 'deny' },
      referrerPolicy: { policy: 'no-referrer' },
      hsts: { maxAge: 63_072_000, includeSubDomains: true, preload: true },
    }),
  );

  app.setGlobalPrefix('v1');
  const isLockedEnv = config.nodeEnv === 'production' || config.nodeEnv === 'staging';
  app.enableCors({
    origin: isLockedEnv
      ? config.corsOrigins
      : [...config.corsOrigins, /^http:\/\/localhost:\d+$/, /^http:\/\/127\.0\.0\.1:\d+$/],
    methods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Authorization', 'Content-Type', 'X-Device-Id'],
    maxAge: 86400,
  });
  app.enableShutdownHooks();

  await app.listen(config.port);
  // eslint-disable-next-line no-console
  console.log(`Watoto API listening on :${config.port} (${config.nodeEnv})`);
}

void bootstrap();
