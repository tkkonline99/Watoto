import { Controller, Get, ServiceUnavailableException } from '@nestjs/common';
import { PrismaService } from '../../common/prisma/prisma.service';
import { RateLimit } from '../../common/security/rate-limit.guard';

@Controller()
export class HealthController {
  constructor(private readonly prisma: PrismaService) {}

  /** Liveness: process is up. */
  @Get('health')
  @RateLimit({ limit: 120, windowMs: 60_000 })
  health(): { status: string } {
    return { status: 'ok' };
  }

  /** Readiness: dependencies reachable (used by ALB/ECS health checks). */
  @Get('ready')
  @RateLimit({ limit: 30, windowMs: 60_000 })
  async ready(): Promise<{ status: string; db: string }> {
    const db = await this.prisma.isHealthy();
    if (!db) {
      throw new ServiceUnavailableException({ status: 'degraded', db: 'down' });
    }
    return { status: 'ok', db: 'ok' };
  }
}
