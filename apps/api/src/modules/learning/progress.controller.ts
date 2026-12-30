import { BadRequestException, Body, Controller, Post, Req, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { boundedClientDateSchema } from '../../common/security/json-guard';
import { RateLimit } from '../../common/security/rate-limit.guard';
import { AuthedRequest, JwtAuthGuard } from '../auth/jwt-auth.guard';
import { ProgressService } from './progress.service';

// Content ids are slugs from the content library (e.g. s08.math.lesson.01),
// not UUIDs — so they validate as bounded safe slugs. clientOpId stays a UUID.
const contentId = z
  .string()
  .min(1)
  .max(80)
  .regex(/^[A-Za-z0-9._-]+$/);

const progressSchema = z.object({
  childId: z.string().uuid().optional(),
  lessonId: contentId,
  status: z.enum(['not_started', 'in_progress', 'completed', 'mastered']),
  scorePct: z.number().int().min(0).max(100).optional(),
  timeSpentS: z.number().int().min(0).max(86400).default(0),
  clientUpdatedAt: boundedClientDateSchema,
});

const quizAttemptSchema = z.object({
  childId: z.string().uuid().optional(),
  quizId: contentId,
  durationS: z.number().int().min(0).max(86400).default(0),
  clientOpId: z.string().uuid(),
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

@Controller('progress')
@UseGuards(JwtAuthGuard)
@RateLimit({ limit: 60, windowMs: 60_000 })
export class ProgressController {
  constructor(private readonly progress: ProgressService) {}

  @Post('lessons')
  async upsertLesson(@Req() req: AuthedRequest, @Body() body: unknown) {
    const parsed = progressSchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException(parsed.error.flatten());
    }
    const { childId: requestedChildId, ...rest } = parsed.data;
    const childId = await this.progress.resolveAuthorizedChildId(req.principal, requestedChildId);
    return this.progress.upsert({ childId, ...rest });
  }

  /** Server grades from raw answers and returns {scorePct, passed, stars, xp}. */
  @Post('quizzes')
  async submitQuiz(@Req() req: AuthedRequest, @Body() body: unknown) {
    const parsed = quizAttemptSchema.safeParse(body);
    if (!parsed.success) {
      throw new BadRequestException(parsed.error.flatten());
    }
    const { childId: requestedChildId, ...rest } = parsed.data;
    const childId = await this.progress.resolveAuthorizedChildId(req.principal, requestedChildId);
    return this.progress.submitQuizAttempt({ childId, ...rest });
  }
}
