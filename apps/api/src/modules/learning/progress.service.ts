import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma, ProgressStatus } from '@prisma/client';
import { PrismaService } from '../../common/prisma/prisma.service';
import type { WatotoClaims } from '../auth/token.service';
import { GradeResult, SubmittedAnswer, gradeFromScore, gradeQuiz } from './grading';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_SAFE_TIME_SPENT_S = 2_000_000_000;

export function isUuidString(value: string): boolean {
  return UUID_RE.test(value);
}

export interface ProgressUpsert {
  childId: string;
  lessonId: string;
  status: ProgressStatus;
  scorePct?: number;
  timeSpentS: number;
  clientUpdatedAt: Date;
}

/** Rank used to enforce "status never regresses" during merges. */
const STATUS_RANK: Record<ProgressStatus, number> = {
  not_started: 0,
  in_progress: 1,
  completed: 2,
  mastered: 3,
};

@Injectable()
export class ProgressService {
  constructor(private readonly prisma: PrismaService) {}

  /**
   * Resolves and authorizes the target childId for a child or parent session.
   */
  async resolveAuthorizedChildId(
    principal: WatotoClaims,
    requestedChildId?: string,
  ): Promise<string> {
    if (principal.role === 'child') {
      if (!principal.childId || !isUuidString(principal.childId)) {
        throw new ForbiddenException('Child token missing childId claim');
      }
      if (requestedChildId && requestedChildId !== principal.childId) {
        throw new ForbiddenException('Child token cannot act on another child profile');
      }
      return principal.childId;
    }
    if (principal.role === 'parent') {
      const targetId = requestedChildId ?? principal.childId;
      if (!targetId || !isUuidString(targetId)) {
        throw new ForbiddenException('Parent session must specify a valid childId');
      }
      const child = await this.prisma.childProfile.findFirst({
        where: { id: targetId, parentId: principal.sub, deletedAt: null },
        select: { id: true },
      });
      if (!child) {
        throw new ForbiddenException('Child profile not found or not owned by parent');
      }
      return child.id;
    }
    throw new ForbiddenException('Only child or parent sessions may record learning progress');
  }

  /**
   * Last-write-wins on clientUpdatedAt with monotonic guards:
   * status only moves forward and scorePct keeps the maximum
   * (see docs/15-offline-sync.md §15.4).
   */
  async upsert(op: ProgressUpsert): Promise<{ result: 'applied' | 'merged' }> {
    const safeDeltaTime = Math.min(86_400, Math.max(0, Math.floor(op.timeSpentS)));
    let existing = await this.prisma.lessonProgress.findUnique({
      where: { childId_lessonId: { childId: op.childId, lessonId: op.lessonId } },
    });

    if (!existing) {
      try {
        await this.prisma.lessonProgress.create({
          data: {
            childId: op.childId,
            lessonId: op.lessonId,
            status: op.status,
            scorePct: op.scorePct ?? null,
            timeSpentS: safeDeltaTime,
            clientUpdatedAt: op.clientUpdatedAt,
            completedAt: STATUS_RANK[op.status] >= STATUS_RANK.completed ? new Date() : null,
          },
        });
        return { result: 'applied' };
      } catch (e) {
        // Concurrent create race on @@unique([childId, lessonId]): re-read and merge.
        const code = (e as { code?: string })?.code;
        if (code !== 'P2002') throw e;
        existing = await this.prisma.lessonProgress.findUnique({
          where: { childId_lessonId: { childId: op.childId, lessonId: op.lessonId } },
        });
        if (!existing) throw e;
      }
    }

    const incomingNewer = op.clientUpdatedAt > existing.clientUpdatedAt;
    const mergedStatus =
      STATUS_RANK[op.status] >= STATUS_RANK[existing.status] ? op.status : existing.status;
    const mergedScore = Math.max(op.scorePct ?? 0, existing.scorePct ?? 0) || null;
    const clampedTotalTime = Math.min(MAX_SAFE_TIME_SPENT_S, existing.timeSpentS + safeDeltaTime);

    await this.prisma.lessonProgress.update({
      where: { childId_lessonId: { childId: op.childId, lessonId: op.lessonId } },
      data: {
        status: mergedStatus,
        scorePct: mergedScore,
        timeSpentS: clampedTotalTime,
        clientUpdatedAt: incomingNewer ? op.clientUpdatedAt : existing.clientUpdatedAt,
        completedAt:
          existing.completedAt ??
          (STATUS_RANK[mergedStatus] >= STATUS_RANK.completed ? new Date() : null),
      },
    });
    return { result: incomingNewer ? 'applied' : 'merged' };
  }

  /**
   * Grades server-side from raw answers (client scores are advisory) and
   * stores the attempt. Idempotent on clientOpId scoped strictly to the same
   * childId & quizId (blocks cross-tenant score disclosure IDOR on P2002).
   */
  async submitQuizAttempt(input: {
    childId: string;
    quizId: string;
    answers: SubmittedAnswer[];
    durationS: number;
    clientOpId: string;
    attemptedAt?: Date;
  }): Promise<GradeResult> {
    const quizWhere = isUuidString(input.quizId)
      ? { OR: [{ id: input.quizId }, { slug: input.quizId }], status: 'published' as const }
      : { slug: input.quizId, status: 'published' as const };
    const quiz = await this.prisma.quiz.findFirst({
      where: quizWhere,
      include: { questions: { orderBy: { sort: 'asc' } } },
    });
    if (!quiz) throw new NotFoundException('Quiz not found');

    const grade = gradeQuiz(
      quiz.questions.map((q, idx) => ({
        id: q.id,
        aliases: [`${quiz.slug}.q${idx}`, `${quiz.id}.q${idx}`, `q${idx}`],
        body: q.body as { options?: Array<{ correct?: boolean }> },
      })),
      input.answers,
      quiz.passPct,
    );

    try {
      await this.prisma.quizAttempt.create({
        data: {
          childId: input.childId,
          quizId: quiz.id,
          scorePct: grade.scorePct,
          passed: grade.passed,
          answers: input.answers as unknown as Prisma.InputJsonValue,
          durationS: Math.min(86_400, Math.max(0, Math.floor(input.durationS))),
          attemptedAt: input.attemptedAt ?? new Date(),
          clientOpId: input.clientOpId,
        },
      });
      return grade;
    } catch (e) {
      if ((e as { code?: string })?.code === 'P2002') {
        const existing = await this.prisma.quizAttempt.findUnique({
          where: { clientOpId: input.clientOpId },
        });
        if (existing) {
          if (existing.childId !== input.childId || existing.quizId !== quiz.id) {
            throw new ForbiddenException('clientOpId belongs to a different profile or quiz');
          }
          return gradeFromScore(
            existing.scorePct,
            quiz.questions.length,
            Math.round((existing.scorePct / 100) * quiz.questions.length),
            quiz.passPct,
          );
        }
      }
      throw e;
    }
  }

  /**
   * Records that a child finished a story. Idempotent on clientOpId for the
   * same childId; rejects cross-tenant clientOpId collisions.
   */
  async recordStoryRead(input: {
    childId: string;
    storyId: string;
    clientOpId: string;
    readAt?: Date;
  }): Promise<void> {
    try {
      await this.prisma.storyRead.create({
        data: {
          childId: input.childId,
          storyId: input.storyId,
          readAt: input.readAt ?? new Date(),
          clientOpId: input.clientOpId,
        },
      });
    } catch (e) {
      if ((e as { code?: string })?.code === 'P2002') {
        const existing = await this.prisma.storyRead?.findUnique?.({
          where: { clientOpId: input.clientOpId },
        });
        if (existing && existing.childId !== input.childId) {
          throw new ForbiddenException('clientOpId belongs to a different profile');
        }
        return; // already recorded (duplicate op for same child)
      }
      throw e;
    }
  }
}
