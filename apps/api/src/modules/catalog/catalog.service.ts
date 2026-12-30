import { ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { AgeBand } from '@prisma/client';
import { PrismaService } from '../../common/prisma/prisma.service';
import type { WatotoClaims } from '../auth/token.service';
import { isUuidString } from '../learning/progress.service';

@Injectable()
export class CatalogService {
  constructor(private readonly prisma: PrismaService) {}

  private assertContentEntitlement(isPremium: boolean, principal?: WatotoClaims): void {
    if (!isPremium) return;
    const allowed =
      principal?.ent === 'premium' ||
      principal?.role === 'admin' ||
      principal?.role === 'super_admin';
    if (!allowed) {
      throw new ForbiddenException('Premium subscription required for this content');
    }
  }

  async listSubjects(ageBand?: AgeBand) {
    return this.prisma.subject.findMany({
      orderBy: { sort: 'asc' },
      include: {
        courses: {
          where: { status: 'published', ...(ageBand ? { ageBand } : {}) },
          orderBy: { sort: 'asc' },
          select: { id: true, slug: true, ageBand: true },
        },
      },
    });
  }

  async getCourse(courseIdOrSlug: string) {
    const where = isUuidString(courseIdOrSlug)
      ? { OR: [{ id: courseIdOrSlug }, { slug: courseIdOrSlug }], status: 'published' as const }
      : { slug: courseIdOrSlug, status: 'published' as const };
    const course = await this.prisma.course.findFirst({
      where,
      include: {
        subject: true,
        units: {
          orderBy: { sort: 'asc' },
          include: {
            lessons: {
              where: { status: 'published' },
              orderBy: { sort: 'asc' },
              select: {
                id: true,
                slug: true,
                lessonType: true,
                difficulty: true,
                estMinutes: true,
                isPremium: true,
                sort: true,
              },
            },
          },
        },
      },
    });
    if (!course) throw new NotFoundException('Course not found');
    return course;
  }

  async getLesson(lessonIdOrSlug: string, principal?: WatotoClaims) {
    const where = isUuidString(lessonIdOrSlug)
      ? { OR: [{ id: lessonIdOrSlug }, { slug: lessonIdOrSlug }], status: 'published' as const }
      : { slug: lessonIdOrSlug, status: 'published' as const };
    const lesson = await this.prisma.lesson.findFirst({ where });
    if (!lesson) throw new NotFoundException('Lesson not found');
    this.assertContentEntitlement(lesson.isPremium, principal);
    const isPrivilegedAuthor =
      principal?.role === 'admin' || principal?.role === 'super_admin';
    return isPrivilegedAuthor
      ? lesson
      : { ...lesson, body: stripLessonCheckAnswers(lesson.body) };
  }

  /** Quiz with questions — answer keys stripped; grading is server-side. */
  async getQuiz(quizIdOrSlug: string, principal?: WatotoClaims) {
    const where = isUuidString(quizIdOrSlug)
      ? { OR: [{ id: quizIdOrSlug }, { slug: quizIdOrSlug }], status: 'published' as const }
      : { slug: quizIdOrSlug, status: 'published' as const };
    const quiz = await this.prisma.quiz.findFirst({
      where,
      include: { questions: { orderBy: { sort: 'asc' } } },
    });
    if (!quiz) throw new NotFoundException('Quiz not found');
    this.assertContentEntitlement(quiz.isPremium, principal);
    return {
      ...quiz,
      questions: quiz.questions.map((q) => ({ ...q, body: stripAnswerKey(q.body) })),
    };
  }
}

export function stripAnswerKey(body: unknown): unknown {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return body;
  const record = body as Record<string, unknown>;
  const {
    correct: _c,
    isCorrect: _ic,
    correctIndex: _ci,
    correctAnswer: _ca,
    answerKey: _ak,
    ...cleanTop
  } = record;
  if (!Array.isArray(record.options)) return cleanTop;
  return {
    ...cleanTop,
    options: record.options.map((opt) => {
      if (!opt || typeof opt !== 'object' || Array.isArray(opt)) return opt;
      const {
        correct: _optC,
        isCorrect: _optIc,
        ...rest
      } = opt as Record<string, unknown>;
      return rest;
    }),
  };
}

function stripLessonCheckAnswers(body: unknown): unknown {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return body;
  const record = body as Record<string, unknown>;
  if (!Array.isArray(record.blocks)) return body;
  return {
    ...record,
    blocks: record.blocks.map((block) => {
      if (!block || typeof block !== 'object' || Array.isArray(block)) return block;
      const b = block as Record<string, unknown>;
      if (b.question && typeof b.question === 'object') {
        return { ...b, question: stripAnswerKey(b.question) };
      }
      return stripAnswerKey(b);
    }),
  };
}
