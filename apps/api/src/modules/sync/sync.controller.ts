import { BadRequestException, Body, Controller, Headers, Post, Req, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { RateLimit } from '../../common/security/rate-limit.guard';
import { AuthedRequest, JwtAuthGuard } from '../auth/jwt-auth.guard';
import { SyncService, syncOpSchema } from './sync.service';

const batchSchema = z.object({
  ops: z.array(syncOpSchema).min(1).max(200),
});

const deviceIdSchema = z
  .string()
  .trim()
  .min(1)
  .max(64)
  .regex(/^[A-Za-z0-9._:-]+$/);

@Controller('sync')
@UseGuards(JwtAuthGuard)
@RateLimit({ limit: 30, windowMs: 60_000 })
export class SyncController {
  constructor(private readonly sync: SyncService) {}

  @Post('batch')
  async batch(
    @Req() req: AuthedRequest,
    @Body() body: unknown,
    @Headers('x-device-id') deviceId = 'unknown',
  ) {
    const parsed = batchSchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException(parsed.error.flatten());
    }
    const safeDeviceId = deviceIdSchema.catch('unknown').parse(deviceId);
    const results = await this.sync.applyBatchForPrincipal(
      req.principal,
      safeDeviceId,
      parsed.data.ops,
    );
    return { results, serverTime: new Date().toISOString() };
  }
}
