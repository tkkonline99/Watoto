import {
  CanActivate,
  ExecutionContext,
  HttpException,
  HttpStatus,
  Injectable,
  SetMetadata,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import type { Request, Response } from 'express';

export const RATE_LIMIT_KEY = 'watoto:rate_limit';

export interface RateLimitPolicy {
  limit: number;
  windowMs: number;
}

export const RateLimit = (policy: RateLimitPolicy) =>
  SetMetadata(RATE_LIMIT_KEY, policy);

interface Bucket {
  count: number;
  resetAt: number;
}

const DEFAULT_POLICY: RateLimitPolicy = {
  limit: 120,
  windowMs: 60_000,
};

const MAX_BUCKETS = 10_000;

@Injectable()
export class RateLimitGuard implements CanActivate {
  private readonly buckets = new Map<string, Bucket>();

  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const policy =
      this.reflector.getAllAndOverride<RateLimitPolicy>(RATE_LIMIT_KEY, [
        context.getHandler(),
        context.getClass(),
      ]) ?? DEFAULT_POLICY;

    const req = context.switchToHttp().getRequest<
      Request & { principal?: { sub?: string } }
    >();
    const res = context.switchToHttp().getResponse<Response>();

    const actor = req.principal?.sub ?? req.ip ?? req.socket?.remoteAddress ?? 'anon';
    const routeKey = `${req.method}:${req.baseUrl || ''}${req.route?.path || req.path || ''}`;
    const key = `${actor}::${routeKey}`;
    const now = Date.now();

    if (this.buckets.size > MAX_BUCKETS) {
      for (const [k, b] of this.buckets) {
        if (b.resetAt <= now) this.buckets.delete(k);
      }
      if (this.buckets.size > MAX_BUCKETS) {
        const oldestKey = this.buckets.keys().next().value;
        if (oldestKey) this.buckets.delete(oldestKey);
      }
    }

    let bucket = this.buckets.get(key);
    if (!bucket || bucket.resetAt <= now) {
      bucket = { count: 1, resetAt: now + policy.windowMs };
      this.buckets.set(key, bucket);
      return true;
    }

    bucket.count += 1;
    if (bucket.count > policy.limit) {
      const retryAfterSec = Math.max(1, Math.ceil((bucket.resetAt - now) / 1000));
      if (typeof res?.setHeader === 'function') {
        res.setHeader('Retry-After', String(retryAfterSec));
      }
      throw new HttpException(
        'Too many requests. Please slow down and try again shortly.',
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    return true;
  }

  /** Test helper to reset in-memory buckets between test cases. */
  clearBucketsForTests(): void {
    this.buckets.clear();
  }
}
