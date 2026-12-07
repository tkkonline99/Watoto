import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, ProgressStatus } from '@prisma/client';
import { z } from 'zod';
import { PrismaService } from '../../common/prisma/prisma.service';
import type { WatotoClaims } from '../auth/token.service';
import { ProgressService, isUuidString } from '../learning/progress.service';

export const syncOpSchema = z.object({
  clientOpId: z.string().uuid(),
  // Relaxed to string so extended mobile ops (profile_delete, classroom_focus,
  // creative_state, classroom_roster_checkin) never 400-wedge the entire batch.
  opType: z.string().min(1).max(64),
  payload: z.record(z.unknown()),
  clientUpdatedAt: z.coerce.date(),
});

export type SyncOpInput = z.infer<typeof syncOpSchema>;
export type SyncOpResult = 'applied' | 'duplicate' | 'conflict_server_won' | 'rejected';

// Content ids are content-library slugs (e.g. s08.math.lesson.01), not UUIDs.
const contentId = z.string().min(1).max(80);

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
        selectedIndex: z.number().int().min(0),
      }),
    )
    .min(1)
    .max(50),
  // scorePct/passed from the client are advisory only — server re-grades.
});

const storyPayloadSchema = z.object({
  childId: z.string().uuid().optional(),
  storyId: contentId,
});

const profileDeletePayloadSchema = z.object({
  profileId: z.string().min(1).max(64),
});

const classroomFocusPayloadSchema = z.object({
  classCode: z.string().min(4).max(12),
  focusSubject: z.string().min(1).max(64),
});

const creativeStatePayloadSchema = z.object({
  profileId: z.string().min(1).max(64),
  habitatItems: z.array(z.unknown()).max(60).optional(),
  galleryItems: z.array(z.unknown()).max(40).optional(),
});

const rosterCheckinPayloadSchema = z.object({
  classCode: z.string().min(4).max(12),
  studentId: z.string().min(1).max(64),
  nickname: z.string().min(1).max(30),
  completedCount: z.number().int().min(0).default(0),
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

  private async applyOneForPrincipal(
    principal: WatotoClaims,
    deviceId: string,
    op: SyncOpInput,
  ): Promise<SyncOpResult> {
    const candidateChildId =
      principal.role === 'child'
        ? principal.childId ?? null
        : typeof op.payload.childId === 'string' && isUuidString(op.payload.childId)
          ? op.payload.childId
          : null;

    try {
      // Idempotency gate: the unique PK on client_op_id makes duplicates explicit.
      await this.prisma.syncOp.create({
        data: {
          clientOpId: op.clientOpId,
          childId: candidateChildId,
          opType: op.opType,
          payload: op.payload as Prisma.InputJsonValue,
          deviceId,
        },
      });
    } catch (e) {
      if ((e as { code?: string })?.code === 'P2002') {
        return 'duplicate';
      }
      throw e;
    }

    try {
      switch (op.opType) {
        case 'lesson_progress': {
          const childId = await this.resolveOpChildId(principal, op.payload.childId);
          if (!childId) return 'rejected';
          return await this.applyLessonProgress(childId, op);
        }
        case 'quiz_attempt': {
          const childId = await this.resolveOpChildId(principal, op.payload.childId);
          if (!childId) return 'rejected';
          return await this.applyQuizAttempt(childId, op);
        }
        case 'story_read': {
          const childId = await this.resolveOpChildId(principal, op.payload.childId);
          if (!childId) return 'rejected';
          return await this.applyStoryRead(childId, op);
        }
        case 'profile_delete':
          return await this.applyProfileDelete(principal, op);
        case 'creative_state':
          return await this.applyCreativeState(principal, op);
        case 'classroom_focus':
          return classroomFocusPayloadSchema.safeParse(op.payload).success ? 'applied' : 'rejected';
        case 'classroom_roster_checkin':
          return rosterCheckinPayloadSchema.safeParse(op.payload).success ? 'applied' : 'rejected';
        default:
          return 'rejected';
      }
    } catch (err) {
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
        data: { deletedAt: op.clientUpdatedAt },
      });
    }
    return 'applied';
  }

  private async applyCreativeState(principal: WatotoClaims, op: SyncOpInput): Promise<SyncOpResult> {
    const parsed = creativeStatePayloadSchema.safeParse(op.payload);
    if (!parsed.success) return 'rejected';
    const childId = await this.resolveOpChildId(principal, parsed.data.profileId);
    if (childId) {
      const child = await this.prisma.childProfile.findUnique({
        where: { id: childId },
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
          where: { id: childId },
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
      throw err; // rethrow transient DB errors so outer catch rolls back syncOp for retry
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
