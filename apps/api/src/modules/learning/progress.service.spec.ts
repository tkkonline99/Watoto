import { ProgressService } from './progress.service';
import { PrismaService } from '../../common/prisma/prisma.service';

describe('ProgressService merge rules (docs/15-offline-sync.md §15.4)', () => {
  const findUnique = jest.fn();
  const create = jest.fn();
  const update = jest.fn();
  const quizFindFirst = jest.fn();
  const quizAttemptCreate = jest.fn();
  const prisma = {
    lessonProgress: { findUnique, create, update },
    quiz: { findFirst: quizFindFirst },
    quizAttempt: { create: quizAttemptCreate },
  } as unknown as PrismaService;
  const service = new ProgressService(prisma);

  const base = {
    childId: '11111111-1111-1111-1111-111111111111',
    lessonId: '22222222-2222-2222-2222-222222222222',
    timeSpentS: 60,
  };

  beforeEach(() => jest.clearAllMocks());

  it('creates a row on first write', async () => {
    findUnique.mockResolvedValue(null);
    const res = await service.upsert({
      ...base,
      status: 'in_progress',
      clientUpdatedAt: new Date('2026-06-12T10:00:00Z'),
    });
    expect(res.result).toBe('applied');
    expect(create).toHaveBeenCalledTimes(1);
  });

  it('never regresses status: late in_progress cannot undo completed', async () => {
    findUnique.mockResolvedValue({
      status: 'completed',
      scorePct: 80,
      timeSpentS: 100,
      clientUpdatedAt: new Date('2026-06-12T09:00:00Z'),
      completedAt: new Date('2026-06-12T09:00:00Z'),
    });
    await service.upsert({
      ...base,
      status: 'in_progress',
      clientUpdatedAt: new Date('2026-06-12T10:00:00Z'), // newer, but lower status
    });
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ status: 'completed' }) }),
    );
  });

  it('keeps the max score across devices', async () => {
    findUnique.mockResolvedValue({
      status: 'completed',
      scorePct: 90,
      timeSpentS: 100,
      clientUpdatedAt: new Date('2026-06-12T09:00:00Z'),
      completedAt: new Date(),
    });
    await service.upsert({
      ...base,
      status: 'completed',
      scorePct: 70,
      clientUpdatedAt: new Date('2026-06-12T11:00:00Z'),
    });
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ scorePct: 90 }) }),
    );
  });

  it('older write is merged, not applied (LWW)', async () => {
    findUnique.mockResolvedValue({
      status: 'in_progress',
      scorePct: null,
      timeSpentS: 10,
      clientUpdatedAt: new Date('2026-06-12T12:00:00Z'),
      completedAt: null,
    });
    const res = await service.upsert({
      ...base,
      status: 'in_progress',
      clientUpdatedAt: new Date('2026-06-12T08:00:00Z'), // stale
    });
    expect(res.result).toBe('merged');
  });

  it('recovers cleanly from concurrent P2002 unique race on initial upsert', async () => {
    findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({
        status: 'in_progress',
        scorePct: 50,
        timeSpentS: 20,
        clientUpdatedAt: new Date('2026-06-12T10:00:00Z'),
        completedAt: null,
      });
    create.mockRejectedValueOnce({ code: 'P2002' });

    const res = await service.upsert({
      childId: base.childId,
      lessonId: 's04.math.lesson.01',
      status: 'completed',
      scorePct: 95,
      timeSpentS: 40,
      clientUpdatedAt: new Date('2026-06-12T10:05:00Z'),
    });
    expect(res.result).toBe('applied');
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ status: 'completed', scorePct: 95, timeSpentS: 60 }),
      }),
    );
  });

  it('resolves content-library quiz slugs without querying UUID column with non-UUID', async () => {
    quizFindFirst.mockResolvedValueOnce({
      id: '8c1d2e3f-4a5b-4c6d-8e7f-9a0b1c2d3e4f',
      slug: 's04.math.quiz.01',
      passPct: 70,
      questions: [
        {
          id: '11111111-1111-4111-8111-111111111101',
          sort: 0,
          body: { options: [{ correct: false }, { correct: true }] },
        },
      ],
    });
    quizAttemptCreate.mockResolvedValueOnce({});

    const grade = await service.submitQuizAttempt({
      childId: base.childId,
      quizId: 's04.math.quiz.01',
      answers: [{ questionId: 's04.math.quiz.01.q0', selectedIndex: 1 }],
      durationS: 25,
      clientOpId: '33333333-3333-4333-8333-333333333333',
    });

    expect(quizFindFirst).toHaveBeenCalledWith(
      expect.objectContaining({ where: { slug: 's04.math.quiz.01', status: 'published' } }),
    );
    expect(quizAttemptCreate).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({ quizId: '8c1d2e3f-4a5b-4c6d-8e7f-9a0b1c2d3e4f' }),
      }),
    );
    expect(grade.scorePct).toBe(100);
    expect(grade.passed).toBe(true);
  });
});
