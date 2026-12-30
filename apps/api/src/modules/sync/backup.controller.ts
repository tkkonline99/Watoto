import {
  BadRequestException,
  Body,
  Controller,
  Delete,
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
import { isBoundedSafeJsonRecord } from '../../common/security/json-guard';
import { RateLimit } from '../../common/security/rate-limit.guard';
import { AuthedRequest, JwtAuthGuard } from '../auth/jwt-auth.guard';
import { isUuidString } from '../learning/progress.service';

const accountUidSchema = z
  .string()
  .min(1)
  .max(128)
  .regex(/^[A-Za-z0-9_-]+$/);

const backupBodySchema = z
  .record(z.unknown())
  .refine(
    (val) =>
      isBoundedSafeJsonRecord(val, {
        maxBytes: 450 * 1024,
        maxDepth: 12,
        maxKeysPerObject: 5_000,
        maxArrayLength: 5_000,
      }),
    {
      message:
        'Backup JSON payload exceeds 450 KB / 12-level depth bound or contains unsafe keys',
    },
  );

@Controller('accounts')
@UseGuards(JwtAuthGuard)
@RateLimit({ limit: 20, windowMs: 60_000 })
export class BackupController {
  constructor(private readonly prisma: PrismaService) {}

  private validateAndAssertAccountOwner(req: AuthedRequest, uid: string): string {
    const parsedUid = accountUidSchema.safeParse(uid);
    if (!parsedUid.success) {
      throw new BadRequestException('Invalid account identifier');
    }
    const cleanUid = parsedUid.data;
    const isAdmin = req.principal.role === 'admin' || req.principal.role === 'super_admin';
    const isSelfParent =
      req.principal.role === 'parent' &&
      (req.principal.sub === cleanUid || req.principal.familyId === cleanUid);
    if (!isAdmin && !isSelfParent) {
      throw new ForbiddenException('Only the account holder may access family backups');
    }
    return cleanUid;
  }

  @Put(':uid/backup')
  async putBackup(
    @Req() req: AuthedRequest,
    @Param('uid') uid: string,
    @Body() body: unknown,
  ): Promise<{ ok: true; updatedAt: string }> {
    const cleanUid = this.validateAndAssertAccountOwner(req, uid);
    const parsed = backupBodySchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException('Invalid or oversized backup JSON payload');
    }
    const row = await this.prisma.accountBackup.upsert({
      where: { accountUid: cleanUid },
      create: {
        accountUid: cleanUid,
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
    const cleanUid = this.validateAndAssertAccountOwner(req, uid);
    const row = await this.prisma.accountBackup.findUnique({
      where: { accountUid: cleanUid },
    });
    if (!row) {
      throw new NotFoundException('No backup snapshot found');
    }
    return row.payload;
  }

  /**
   * COPPA / GDPR Right-to-Erasure: purges the family backup snapshot and, when
   * `:uid` matches a PostgreSQL User (by UUID or firebaseUid), cascades removal
   * across child profiles, progress, quiz attempts, story reads, and sync ops.
   */
  @Delete(':uid/backup')
  async deleteBackupAndPurge(
    @Req() req: AuthedRequest,
    @Param('uid') uid: string,
  ): Promise<{ ok: true; purged: boolean }> {
    const cleanUid = this.validateAndAssertAccountOwner(req, uid);
    await this.prisma.accountBackup.deleteMany({ where: { accountUid: cleanUid } });

    const userWhere = isUuidString(cleanUid)
      ? { OR: [{ id: cleanUid }, { firebaseUid: cleanUid }] }
      : { firebaseUid: cleanUid };
    const user = await this.prisma.user.findFirst({
      where: userWhere,
      select: { id: true, children: { select: { id: true } } },
    });

    if (user) {
      const childIds = user.children.map((c) => c.id);
      await this.prisma.$transaction([
        ...(childIds.length > 0
          ? [
              this.prisma.lessonProgress.deleteMany({ where: { childId: { in: childIds } } }),
              this.prisma.quizAttempt.deleteMany({ where: { childId: { in: childIds } } }),
              this.prisma.storyRead.deleteMany({ where: { childId: { in: childIds } } }),
              this.prisma.syncOp.deleteMany({ where: { childId: { in: childIds } } }),
              this.prisma.childProfile.deleteMany({ where: { id: { in: childIds } } }),
            ]
          : []),
        this.prisma.user.delete({ where: { id: user.id } }),
      ]);
      return { ok: true, purged: true };
    }

    return { ok: true, purged: false };
  }
}
