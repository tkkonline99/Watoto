import {
  BadRequestException,
  Body,
  Controller,
  ForbiddenException,
  Post,
  Req,
} from '@nestjs/common';
import type { Request } from 'express';
import { z } from 'zod';
import { loadConfig } from '../../common/config/config';
import { RateLimit } from '../../common/security/rate-limit.guard';
import { TokenService } from './token.service';

const devTokenSchema = z.object({
  role: z.enum(['child', 'parent', 'teacher', 'admin']),
  userId: z.string().uuid().optional(),
  childId: z.string().uuid().optional(),
});

const LOOPBACK_IPS = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

@Controller('auth')
export class AuthController {
  constructor(private readonly tokens: TokenService) {}

  /**
   * Local development-only token mint. Disabled by default (fail-closed) unless
   * ENABLE_DEV_AUTH=true on a loopback development socket with no Firebase SA configured.
   */
  @Post('dev-token')
  @RateLimit({ limit: 10, windowMs: 60_000 })
  async devToken(
    @Req() req: Request,
    @Body() body: unknown,
  ): Promise<{ accessToken: string }> {
    const config = loadConfig();
    const devExplicitlyAllowed =
      (config.nodeEnv === 'development' && config.enableDevAuth) ||
      (config.nodeEnv === 'test' && config.enableDevAuth);
    if (
      !devExplicitlyAllowed ||
      config.nodeEnv === 'production' ||
      config.nodeEnv === 'staging' ||
      config.firebaseSaB64 !== ''
    ) {
      throw new ForbiddenException('dev-token is disabled');
    }

    const remoteAddr = req.socket?.remoteAddress ?? req.ip ?? '';
    if (config.nodeEnv !== 'test' && remoteAddr && !LOOPBACK_IPS.has(remoteAddr)) {
      throw new ForbiddenException('dev-token is restricted to loopback requests');
    }

    const parsed = devTokenSchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException(parsed.error.flatten());
    }
    const { role, userId, childId } = parsed.data;
    if (role === 'admin' && !config.allowDevAdminToken) {
      throw new ForbiddenException('Admin dev-token minting is disabled');
    }
    const accessToken = await this.tokens.issueAccessToken({
      sub: userId ?? '00000000-0000-0000-0000-000000000001',
      role,
      childId: role === 'child' ? (childId ?? '00000000-0000-0000-0000-000000000002') : undefined,
    });
    return { accessToken };
  }
}
