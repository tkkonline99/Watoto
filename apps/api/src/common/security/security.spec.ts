import { ExecutionContext, ForbiddenException, HttpException, NotFoundException } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import type { Request } from 'express';
import { loadConfig, resetConfigForTests } from '../config/config';
import { PrismaService } from '../prisma/prisma.service';
import { AuthController } from '../../modules/auth/auth.controller';
import { TokenService } from '../../modules/auth/token.service';
import { CatalogService, stripAnswerKey } from '../../modules/catalog/catalog.service';
import { ProgressService } from '../../modules/learning/progress.service';
import { SyncService } from '../../modules/sync/sync.service';
import { boundedClientDateSchema, isBoundedSafeJsonRecord } from './json-guard';
import { RateLimitGuard } from './rate-limit.guard';

describe('API Security Hardening Suite', () => {
  const origEnv = process.env;

  beforeEach(() => {
    process.env = { ...origEnv };
    resetConfigForTests();
  });

  afterAll(() => {
    process.env = origEnv;
    resetConfigForTests();
  });

  it('rejects short (< 32-byte) JWT_SECRET in staging and production', () => {
    process.env.NODE_ENV = 'production';
    process.env.JWT_SECRET = 'short-secret-16b';
    expect(() => loadConfig()).toThrow(/JWT_SECRET/);

    resetConfigForTests();
    process.env.NODE_ENV = 'staging';
    process.env.JWT_SECRET = 'a'.repeat(31);
    expect(() => loadConfig()).toThrow(/JWT_SECRET/);

    resetConfigForTests();
    process.env.JWT_SECRET = 'a'.repeat(32);
    expect(loadConfig().jwtSecret).toHaveLength(32);
  });

  it('pins HS256 issuer/audience on JWTs and fails closed on dev-token unless ENABLE_DEV_AUTH=true', async () => {
    const jwt = new JwtService({ secret: 's'.repeat(32) });
    const tokens = new TokenService(jwt);

    const valid = await tokens.issueAccessToken({
      sub: '00000000-0000-0000-0000-000000000001',
      role: 'parent',
    });
    const claims = await tokens.verify(valid);
    expect(claims.role).toBe('parent');

    // Token signed with wrong issuer/audience must be rejected
    const wrongAud = await jwt.signAsync(
      { sub: '00000000-0000-0000-0000-000000000001', role: 'parent' },
      { algorithm: 'HS256', issuer: 'other-service', audience: 'other-aud' },
    );
    await expect(tokens.verify(wrongAud)).rejects.toThrow();

    // Child token missing childId is rejected
    await expect(
      tokens.issueAccessToken({ sub: 'u1', role: 'child' } as any),
    ).rejects.toThrow();

    // dev-token is disabled by default even in development unless ENABLE_DEV_AUTH=true
    process.env.NODE_ENV = 'development';
    delete process.env.ENABLE_DEV_AUTH;
    resetConfigForTests();
    const ctrl = new AuthController(tokens);
    const loopbackReq = { socket: { remoteAddress: '127.0.0.1' }, ip: '127.0.0.1' } as unknown as Request;
    await expect(ctrl.devToken(loopbackReq, { role: 'parent' })).rejects.toBeInstanceOf(
      ForbiddenException,
    );

    // Even when ENABLE_DEV_AUTH=true, admin token minting is blocked by default
    process.env.ENABLE_DEV_AUTH = 'true';
    resetConfigForTests();
    await expect(ctrl.devToken(loopbackReq, { role: 'admin' })).rejects.toBeInstanceOf(
      ForbiddenException,
    );
    const issued = await ctrl.devToken(loopbackReq, { role: 'parent' });
    expect(issued.accessToken).toBeTruthy();
  });

  it('blocks prototype-pollution keys, oversized JSON blobs, and far-future LWW timestamps', () => {
    const polluted = JSON.parse('{"safe":1,"__proto__":{"isAdmin":true}}');
    expect(isBoundedSafeJsonRecord(polluted, { maxBytes: 1024 })).toBe(false);
    expect(
      isBoundedSafeJsonRecord({ constructor: 'bad' }, { maxBytes: 1024 }),
    ).toBe(false);
    expect(
      isBoundedSafeJsonRecord({ data: 'x'.repeat(2048) }, { maxBytes: 512 }),
    ).toBe(false);
    expect(
      isBoundedSafeJsonRecord({ ok: true, count: 3 }, { maxBytes: 512 }),
    ).toBe(true);

    // Far-future timestamp (> +5 minutes) rejected to prevent LWW lockout
    const year2099 = new Date('2099-01-01T00:00:00Z');
    expect(boundedClientDateSchema.safeParse(year2099).success).toBe(false);
    expect(boundedClientDateSchema.safeParse(new Date()).success).toBe(true);
  });

  it('enforces sliding-window rate limits with 429 and Retry-After header', () => {
    const reflector = {
      getAllAndOverride: () => ({ limit: 2, windowMs: 60_000 }),
    } as unknown as Reflector;
    const guard = new RateLimitGuard(reflector);
    const headers: Record<string, string> = {};
    const ctx = {
      getHandler: () => ({}),
      getClass: () => ({}),
      switchToHttp: () => ({
        getRequest: () => ({
          method: 'POST',
          baseUrl: '/v1',
          path: '/sync/batch',
          ip: '203.0.113.10',
        }),
        getResponse: () => ({
          setHeader: (k: string, v: string) => {
            headers[k] = v;
          },
        }),
      }),
    } as unknown as ExecutionContext;

    expect(guard.canActivate(ctx)).toBe(true);
    expect(guard.canActivate(ctx)).toBe(true);
    expect(() => guard.canActivate(ctx)).toThrow(HttpException);
    expect(headers['Retry-After']).toBeDefined();
  });

  it('blocks cross-tenant QuizAttempt clientOpId IDOR score leaks and pre-auth sync_ops DB bloat', async () => {
    const quizFindFirst = jest.fn().mockResolvedValue({
      id: '8c1d2e3f-4a5b-4c6d-8e7f-9a0b1c2d3e4f',
      slug: 's04.math.quiz.01',
      passPct: 70,
      questions: [{ id: 'q1', sort: 0, body: { options: [{ correct: true }] } }],
    });
    const quizAttemptCreate = jest.fn().mockRejectedValue({ code: 'P2002' });
    const quizAttemptFindUnique = jest.fn().mockResolvedValue({
      childId: '99999999-9999-4999-8999-999999999999', // Victim child!
      quizId: '8c1d2e3f-4a5b-4c6d-8e7f-9a0b1c2d3e4f',
      scorePct: 100,
    });
    const syncOpCreate = jest.fn();
    const childFindFirst = jest.fn().mockResolvedValue(null); // Not owned by attacker parent

    const prisma = {
      quiz: { findFirst: quizFindFirst },
      quizAttempt: { create: quizAttemptCreate, findUnique: quizAttemptFindUnique },
      syncOp: { create: syncOpCreate, delete: jest.fn() },
      childProfile: { findFirst: childFindFirst },
    } as unknown as PrismaService;

    const progress = new ProgressService(prisma);
    await expect(
      progress.submitQuizAttempt({
        childId: '11111111-1111-4111-8111-111111111111',
        quizId: 's04.math.quiz.01',
        answers: [{ questionId: 'q0', selectedIndex: 0 }],
        durationS: 10,
        clientOpId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      }),
    ).rejects.toBeInstanceOf(ForbiddenException);

    // SyncService must NOT write unauthorized or unknown ops into sync_ops
    const sync = new SyncService(prisma, progress);
    const results = await sync.applyBatchForPrincipal(
      { sub: '22222222-2222-4222-8222-222222222222', role: 'parent' },
      'dev-1',
      [
        {
          clientOpId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
          opType: 'unknown_malicious_op',
          payload: { blob: 'junk' },
          clientUpdatedAt: new Date(),
        },
        {
          clientOpId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
          opType: 'lesson_progress',
          payload: {
            childId: '99999999-9999-4999-8999-999999999999',
            lessonId: 's01.math.lesson.01',
            status: 'completed',
            timeSpentS: 15,
          },
          clientUpdatedAt: new Date(),
        },
      ],
    );
    expect(results.map((r) => r.result)).toEqual(['rejected', 'rejected']);
    expect(syncOpCreate).not.toHaveBeenCalled();
  });

  it('enforces isPremium entitlement on CatalogService and strips answer keys safely', async () => {
    const prisma = {
      lesson: {
        findFirst: jest.fn().mockResolvedValue({
          id: 'l1',
          slug: 's09.math.lesson.01',
          isPremium: true,
          body: {
            blocks: [
              {
                type: 'check',
                question: { options: [{ text: '4', correct: true }] },
              },
            ],
          },
        }),
      },
      quiz: {
        findFirst: jest.fn().mockResolvedValue(null),
      },
    } as unknown as PrismaService;
    const catalog = new CatalogService(prisma);

    // Free user rejected from premium lesson
    await expect(
      catalog.getLesson('s09.math.lesson.01', { sub: 'u1', role: 'parent', ent: 'free' }),
    ).rejects.toBeInstanceOf(ForbiddenException);

    // Premium user receives lesson with check answer key stripped
    const lesson = await catalog.getLesson('s09.math.lesson.01', {
      sub: 'u1',
      role: 'parent',
      ent: 'premium',
    });
    const opts = (lesson.body as any).blocks[0].question.options;
    expect(opts[0].correct).toBeUndefined();

    // stripAnswerKey handles non-array malformed options without crashing
    expect(stripAnswerKey({ options: 'not-an-array', correctIndex: 1 })).toEqual({
      options: 'not-an-array',
    });
    await expect(catalog.getQuiz('missing')).rejects.toBeInstanceOf(NotFoundException);
  });
});
