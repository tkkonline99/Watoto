import {
  BadRequestException,
  Body,
  Controller,
  ForbiddenException,
  Get,
  NotFoundException,
  Param,
  Put,
  Req,
  UseGuards,
} from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { z } from 'zod';
import { PrismaService } from '../../common/prisma/prisma.service';
import { AuthedRequest, JwtAuthGuard } from '../auth/jwt-auth.guard';

const backupBodySchema = z.record(z.unknown());

@Controller('accounts')
@UseGuards(JwtAuthGuard)
export class BackupController {
  constructor(private readonly prisma: PrismaService) {}

  private assertAccountOwner(req: AuthedRequest, uid: string): void {
    const isSelf = req.principal.sub === uid || req.principal.familyId === uid;
    if (!isSelf || (req.principal.role !== 'parent' && req.principal.role !== 'admin')) {
      throw new ForbiddenException('Only the account holder may access family backups');
    }
  }

  @Put(':uid/backup')
  async putBackup(
    @Req() req: AuthedRequest,
    @Param('uid') uid: string,
    @Body() body: unknown,
  ): Promise<{ ok: true; updatedAt: string }> {
    this.assertAccountOwner(req, uid);
    const parsed = backupBodySchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException('Invalid backup JSON payload');
    }
    const row = await this.prisma.accountBackup.upsert({
      where: { accountUid: uid },
      create: {
        accountUid: uid,
        payload: parsed.data as Prisma.InputJsonValue,
      },
      update: {
        payload: parsed.data as Prisma.InputJsonValue,
      },
    });
    return { ok: true, updatedAt: row.updatedAt.toISOString() };
  }

  @Get(':uid/backup')
  async getBackup(@Req() req: AuthedRequest, @Param('uid') uid: string): Promise<unknown> {
    this.assertAccountOwner(req, uid);
    const row = await this.prisma.accountBackup.findUnique({
      where: { accountUid: uid },
    });
    if (!row) {
      throw new NotFoundException('No backup snapshot found');
    }
    return row.payload;
  }
}
