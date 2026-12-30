import { z } from 'zod';

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'staging', 'production']).default('development'),
  PORT: z.coerce.number().int().positive().default(3000),
  DATABASE_URL: z.string().url().default('postgresql://watoto:watoto@localhost:5432/watoto?schema=public'),
  REDIS_URL: z.string().default('redis://localhost:6379'),
  JWT_SECRET: z.string().min(8).default('dev-secret-change-me'),
  JWT_ACCESS_TTL: z.coerce.number().int().positive().max(86400).default(900),
  FIREBASE_SA_B64: z.string().optional().default(''),
  ENABLE_DEV_AUTH: z.string().optional().default('false'),
  ALLOW_DEV_ADMIN_TOKEN: z.string().optional().default('false'),
  CORS_ORIGINS: z.string().optional().default('https://app.watoto.app,https://cms.watoto.app'),
});

export interface AppConfig {
  nodeEnv: 'development' | 'test' | 'staging' | 'production';
  port: number;
  databaseUrl: string;
  redisUrl: string;
  jwtSecret: string;
  jwtAccessTtl: number;
  firebaseSaB64: string;
  enableDevAuth: boolean;
  allowDevAdminToken: boolean;
  corsOrigins: string[];
}

let cached: AppConfig | undefined;

/** Validates process.env once and fails fast on bad configuration. */
export function loadConfig(): AppConfig {
  if (cached) return cached;
  const parsed = envSchema.parse(process.env);
  if (parsed.NODE_ENV === 'production' || parsed.NODE_ENV === 'staging') {
    if (
      parsed.JWT_SECRET === 'dev-secret-change-me' ||
      Buffer.byteLength(parsed.JWT_SECRET, 'utf8') < 32
    ) {
      throw new Error(
        'JWT_SECRET must be set to a strong >= 32-byte secret in staging and production',
      );
    }
  }
  const corsOrigins = parsed.CORS_ORIGINS.split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  cached = {
    nodeEnv: parsed.NODE_ENV,
    port: parsed.PORT,
    databaseUrl: parsed.DATABASE_URL,
    redisUrl: parsed.REDIS_URL,
    jwtSecret: parsed.JWT_SECRET,
    jwtAccessTtl: parsed.JWT_ACCESS_TTL,
    firebaseSaB64: parsed.FIREBASE_SA_B64,
    enableDevAuth: parsed.ENABLE_DEV_AUTH === 'true',
    allowDevAdminToken: parsed.ALLOW_DEV_ADMIN_TOKEN === 'true',
    corsOrigins: corsOrigins.length > 0 ? corsOrigins : ['https://app.watoto.app', 'https://cms.watoto.app'],
  };
  return cached;
}

/** Test seam: clears the memoized config. */
export function resetConfigForTests(): void {
  cached = undefined;
}
