import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, ProgressStatus } from '@prisma/client';
import { z } from 'zod';
import { PrismaService } from '../../common/prisma/prisma.service';
import {
  boundedClientDateSchema,
  isBoundedSafeJsonRecord,
  isBoundedSafeJsonValue,
} from '../../common/security/json-guard';
import type { WatotoClaims } from '../auth/token.service';
import { ProgressService, isUuidString } from '../learning/progress.service';

export const syncOpSchema = z.object({
  clientOpId: z.string().uuid(),
  // Relaxed to string so extended mobile ops (profile_delete, classroom_focus,
  // creative_state, classroom_roster_checkin) never 400-wedge the entire batch.
  opType: z.string().min(1).max(64),
  payload: z.record(z.unknown()).refine(
    (val) => isBoundedSafeJsonRecord(val, { maxBytes: 16_384, maxDepth: 8, maxKeysPerObject: 64 }),
    { message: 'Sync op payload exceeds size/depth bounds or contains unsafe keys' },
  ),
  clientUpdatedAt: boundedClientDateSchema,
});

export type SyncOpInput = z.infer<typeof syncOpSchema>;
export type SyncOpResult = 'applied' | 'duplicate' | 'conflict_server_won' | 'rejected';

const KNOWN_OP_TYPES = new Set([
  'lesson_progress',
  'quiz_attempt',
  'story_read',
  'profile_delete',
  'creative_state',
  'classroom_focus',
  'classroom_roster_checkin',
]);

// Content ids are content-library slugs (e.g. s08.math.lesson.01), not UUIDs.
const contentId = z
  .string()
  .min(1)
  .max(80)
  .regex(/^[A-Za-z0-9._-]+$/);

const progressPayloadSchema = z.object({
  childId: z.string().uuid().optional(),
  lessonId: contentId,
  status: z.enum(['not_started', 'in_progress', 'completed', 'mastered']),
  scorePct: z.number().int().min(0).max(100).optional(),
  timeSpentS: z.number().int().min(0).max(86400).default(0),
});

const quizPayloadSchema = z.object({
  childId: z.string().uuid().optional(),
  quizId: contentId,
  durationS: z.number().int().min(0).max(86400).default(0),
  answers: z
    .array(
      z.object({
        questionId: contentId,
        selectedIndex: z.number().int().min(0).max(32),
      }),
    )
    .min(1)
    .max(50),
});

const storyPayloadSchema = z.object({
  childId: z.string().uuid().optional(),
  storyId: contentId,
});

const profileDeletePayloadSchema = z.object({
  profileId: z.string().min(1).max(64),
});

const classroomFocusPayloadSchema = z.object({
  classCode: z.string().min(4).max(12).regex(/^[A-Za-z0-9]+$/),
  focusSubject: z.string().min(1).max(64),
});

const creativeItemSchema = z
  .unknown()
  .refine((v) => isBoundedSafeJsonValue(v, { maxBytes: 1_024, maxDepth: 5, maxKeysPerObject: 24 }), {
    message: 'Creative item exceeds size/depth bounds',
  });

const creativeStatePayloadSchema = z.object({
  profileId: z.string().min(1).max(64),
  habitatItems: z.array(creativeItemSchema).max(60).optional(),
  galleryItems: z.array(creativeItemSchema).max(40).optional(),
});

const rosterCheckinPayloadSchema = z.object({
  classCode: z.string().min(4).max(12).regex(/^[A-Za-z0-9]+$/),
  studentId: z.string().min(1).max(64).regex(/^[A-Za-z0-9._-]+$/),
  nickname: z.string().min(1).max(30),
  completedCount: z.number().int().min(0).max(100_000).default(0),
});

@Injectable()
export class SyncService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly progress: ProgressService,
  ) {}

  async applyBatchForPrincipal(
    principal: WatotoClaims,
    deviceId: string,
    ops: SyncOpInput[],
  ): Promise<Array<{ clientOpId: string; result: SyncOpResult }>> {
    if (principal.role !== 'child' && principal.role !== 'parent') {
      throw new ForbiddenException('Only child or parent sessions sync learning ops');
    }
    const results: Array<{ clientOpId: string; result: SyncOpResult }> = [];
    for (const op of ops) {
      results.push({
        clientOpId: op.clientOpId,
        result: await this.applyOneForPrincipal(principal, deviceId, op),
      });
    }
    return results;
  }

  async applyBatch(
    childId: string,
    deviceId: string,
    ops: SyncOpInput[],
  ): Promise<Array<{ clientOpId: string; result: SyncOpResult }>> {
    return this.applyBatchForPrincipal({ sub: childId, role: 'child', childId }, deviceId, ops);
  }

  private async resolveOpChildId(
    principal: WatotoClaims,
    payloadChildId?: unknown,
  ): Promise<string | null> {
    const requested = typeof payloadChildId === 'string' ? payloadChildId : undefined;
    try {
      return await this.progress.resolveAuthorizedChildId(principal, requested);
    } catch {
      return null;
    }
  }

  /**
   * Validate opType, payload schema, and childId authorization BEFORE persisting
   * to `sync_ops` so invalid or cross-tenant payloads cannot exhaust PostgreSQL
   * storage or squat global `clientOpId` keys.
   */
  private async preflightAndAuthorize(
    principal: WatotoClaims,
    op: SyncOpInput,
  ): Promise<{ authorizedChildId: string | null } | null> {
    if (!KNOWN_OP_TYPES.has(op.opType)) return null;

    switch (op.opType) {
      case 'lesson_progress': {
        if (!progressPayloadSchema.safeParse(op.payload).success) return null;
        const childId = await this.resolveOpChildId(principal, op.payload.childId);
        return childId ? { authorizedChildId: childId } : null;
      }
      case 'quiz_attempt': {
        if (!quizPayloadSchema.safeParse(op.payload).success) return null;
        const childId = await this.resolveOpChildId(principal, op.payload.childId);
        return childId ? { authorizedChildId: childId } : null;
      }
      case 'story_read': {
        if (!storyPayloadSchema.safeParse(op.payload).success) return null;
        const childId = await this.resolveOpChildId(principal, op.payload.childId);
        return childId ? { authorizedChildId: childId } : null;
      }
      case 'profile_delete': {
        const parsed = profileDeletePayloadSchema.safeParse(op.payload);
        if (!parsed.success) return null;
        return { authorizedChildId: null };
      }
      case 'creative_state': {
        const parsed = creativeStatePayloadSchema.safeParse(op.payload);
        if (!parsed.success) return null;
        const childId = await this.resolveOpChildId(principal, parsed.data.profileId);
        return { authorizedChildId: childId };
      }
      case 'classroom_focus': {
        return classroomFocusPayloadSchema.safeParse(op.payload).success
          ? { authorizedChildId: null }
          : null;
      }
      case 'classroom_roster_checkin': {
        return rosterCheckinPayloadSchema.safeParse(op.payload).success
          ? { authorizedChildId: null }
          : null;
      }
      default:
        return null;
    }
  }

  private async applyOneForPrincipal(
    principal: WatotoClaims,
    deviceId: string,
    op: SyncOpInput,
  ): Promise<SyncOpResult> {
    const preflight = await this.preflightAndAuthorize(principal, op);
    if (!preflight) {
      return 'rejected';
    }

    try {
      // Idempotency gate: only reached for schema-valid, authorized ops.
      await this.prisma.syncOp.create({
        data: {
          clientOpId: op.clientOpId,
          childId: preflight.authorizedChildId,
          opType: op.opType,
          payload: op.payload as Prisma.InputJsonValue,
          deviceId,
        },
      });
    } catch (e) {
      if ((e as { code?: string })?.code === 'P2002') {
        const existing = await this.prisma.syncOp?.findUnique?.({
          where: { clientOpId: op.clientOpId },
          select: { childId: true },
        });
        if (
          existing?.childId &&
          preflight.authorizedChildId &&
          existing.childId !== preflight.authorizedChildId
        ) {
          return 'rejected';
        }
        return 'duplicate';
      }
      throw e;
    }

    try {
      switch (op.opType) {
        case 'lesson_progress':
          return await this.applyLessonProgress(preflight.authorizedChildId!, op);
        case 'quiz_attempt':
          return await this.applyQuizAttempt(preflight.authorizedChildId!, op);
        case 'story_read':
          return await this.applyStoryRead(preflight.authorizedChildId!, op);
        case 'profile_delete':
          return await this.applyProfileDelete(principal, op);
        case 'creative_state':
          return await this.applyCreativeState(preflight.authorizedChildId, op);
        case 'classroom_focus':
        case 'classroom_roster_checkin':
          return 'applied';
        default:
          return 'rejected';
      }
    } catch (err) {
      if (err instanceof ForbiddenException) {
        await this.prisma.syncOp.delete({ where: { clientOpId: op.clientOpId } }).catch(() => undefined);
        return 'rejected';
      }
      // Remove the idempotency marker if downstream persistence failed so client retries succeed.
      await this.prisma.syncOp.delete({ where: { clientOpId: op.clientOpId } }).catch(() => undefined);
      throw err;
    }
  }

  private async applyProfileDelete(principal: WatotoClaims, op: SyncOpInput): Promise<SyncOpResult> {
    const parsed = profileDeletePayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';
    const profileId = parsed.data.profileId;
    if (principal.role === 'parent' && isUuidString(profileId)) {
      await this.prisma.childProfile.updateMany({
        where: { id: profileId, parentId: principal.sub, deletedAt: null },
        data: { deletedAt: new Date() },
      });
    }
    return 'applied';
  }

  private async applyCreativeState(
    authorizedChildId: string | null,
    op: SyncOpInput,
  ): Promise<SyncOpResult> {
    const parsed = creativeStatePayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';
    if (authorizedChildId) {
      const child = await this.prisma.childProfile.findUnique({
        where: { id: authorizedChildId },
        select: { settings: true },
      });
      if (child) {
        const currentSettings =
          child.settings && typeof child.settings === 'object' && !Array.isArray(child.settings)
            ? (child.settings as Record<string, unknown>)
            : {};
        const nextCreative = {
          ...((currentSettings.creative as Record<string, unknown> | undefined) ?? {}),
          ...(parsed.data.habitatItems ? { habitatItems: parsed.data.habitatItems } : {}),
          ...(parsed.data.galleryItems ? { galleryItems: parsed.data.galleryItems } : {}),
          updatedAt: op.clientUpdatedAt.toISOString(),
        };
        await this.prisma.childProfile.update({
          where: { id: authorizedChildId },
          data: {
            settings: { ...currentSettings, creative: nextCreative } as Prisma.InputJsonValue,
          },
        });
      }
    }
    return 'applied';
  }

  private async applyLessonProgress(childId: string, op: SyncOpInput): Promise<SyncOpResult> {
    const parsed = progressPayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';

    const { result } = await this.progress.upsert({
      childId,
      lessonId: parsed.data.lessonId,
      status: parsed.data.status as ProgressStatus,
      scorePct: parsed.data.scorePct,
      timeSpentS: parsed.data.timeSpentS,
      clientUpdatedAt: op.clientUpdatedAt,
    });
    return result === 'applied' ? 'applied' : 'conflict_server_won';
  }

  private async applyQuizAttempt(childId: string, op: SyncOpInput): Promise<SyncOpResult> {
    const parsed = quizPayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';

    try {
      await this.progress.submitQuizAttempt({
        childId,
        quizId: parsed.data.quizId,
        answers: parsed.data.answers,
        durationS: parsed.data.durationS,
        clientOpId: op.clientOpId,
        attemptedAt: op.clientUpdatedAt,
      });
      return 'applied';
    } catch (err) {
      if (err instanceof NotFoundException) {
        return 'rejected'; // quiz unpublished or unknown slug
      }
      throw err;
    }
  }

  private async applyStoryRead(childId: string, op: SyncOpInput): Promise<SyncOpResult> {
    const parsed = storyPayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';

    await this.progress.recordStoryRead({
      childId,
      storyId: parsed.data.storyId,
      clientOpId: op.clientOpId,
      readAt: op.clientUpdatedAt,
    });
    return 'applied';
  }
}
