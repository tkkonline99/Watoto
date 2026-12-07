import { Injectable, NotFoundException } from '@nestjs/common';
import { AgeBand } from '@prisma/client';
import { PrismaService } from '../../common/prisma/prisma.service';
import { isUuidString } from '../learning/progress.service';

@Injectable()
export class CatalogService {
  constructor(private readonly prisma: PrismaService) {}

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

  async getLesson(lessonIdOrSlug: string) {
    const where = isUuidString(lessonIdOrSlug)
      ? { OR: [{ id: lessonIdOrSlug }, { slug: lessonIdOrSlug }], status: 'published' as const }
      : { slug: lessonIdOrSlug, status: 'published' as const };
    const lesson = await this.prisma.lesson.findFirst({ where });
    if (!lesson) throw new NotFoundException('Lesson not found');
    return lesson;
  }

  /** Quiz with questions — answer keys stripped; grading is server-side. */
  async getQuiz(quizIdOrSlug: string) {
    const where = isUuidString(quizIdOrSlug)
      ? { OR: [{ id: quizIdOrSlug }, { slug: quizIdOrSlug }], status: 'published' as const }
      : { slug: quizIdOrSlug, status: 'published' as const };
    const quiz = await this.prisma.quiz.findFirst({
      where,
      include: { questions: { orderBy: { sort: 'asc' } } },
    });
    if (!quiz) throw new NotFoundException('Quiz not found');
    return {
      ...quiz,
      questions: quiz.questions.map((q) => ({ ...q, body: stripAnswerKey(q.body) })),
    };
  }
}

function stripAnswerKey(body: unknown): unknown {
  const b = body as { options?: Array<Record<string, unknown>> } | null;
  if (!b?.options) return body;
  return {
    ...b,
    options: b.options.map(({ correct: _correct, ...rest }) => rest),
  };
}
