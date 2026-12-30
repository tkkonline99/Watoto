import { z } from 'zod';

const FORBIDDEN_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

export interface SafeJsonOptions {
  maxBytes: number;
  maxDepth?: number;
  maxKeysPerObject?: number;
  maxArrayLength?: number;
}

function inspectJsonNode(
  value: unknown,
  opts: Required<SafeJsonOptions>,
  depth: number,
): boolean {
  if (depth > opts.maxDepth) return false;
  if (
    value === null ||
    typeof value === 'string' ||
    typeof value === 'boolean'
  ) {
    return true;
  }
  if (typeof value === 'number') {
    return Number.isFinite(value);
  }
  if (Array.isArray(value)) {
    if (value.length > opts.maxArrayLength) return false;
    for (const item of value) {
      if (!inspectJsonNode(item, opts, depth + 1)) return false;
    }
    return true;
  }
  if (typeof value === 'object') {
    const proto = Object.getPrototypeOf(value);
    if (proto !== Object.prototype && proto !== null) return false;
    const keys = Object.keys(value as Record<string, unknown>);
    if (keys.length > opts.maxKeysPerObject) return false;
    for (const k of keys) {
      if (FORBIDDEN_KEYS.has(k) || k.length > 128) return false;
      if (
        !inspectJsonNode(
          (value as Record<string, unknown>)[k],
          opts,
          depth + 1,
        )
      ) {
        return false;
      }
    }
    return true;
  }
  return false;
}

export function isBoundedSafeJsonRecord(
  value: unknown,
  options: SafeJsonOptions,
): value is Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return false;
  }
  const fullOpts: Required<SafeJsonOptions> = {
    maxBytes: options.maxBytes,
    maxDepth: options.maxDepth ?? 12,
    maxKeysPerObject: options.maxKeysPerObject ?? 2_000,
    maxArrayLength: options.maxArrayLength ?? 5_000,
  };
  if (!inspectJsonNode(value, fullOpts, 0)) return false;
  try {
    return Buffer.byteLength(JSON.stringify(value), 'utf8') <= fullOpts.maxBytes;
  } catch {
    return false;
  }
}

export function isBoundedSafeJsonValue(
  value: unknown,
  options: SafeJsonOptions,
): boolean {
  const fullOpts: Required<SafeJsonOptions> = {
    maxBytes: options.maxBytes,
    maxDepth: options.maxDepth ?? 8,
    maxKeysPerObject: options.maxKeysPerObject ?? 64,
    maxArrayLength: options.maxArrayLength ?? 128,
  };
  if (!inspectJsonNode(value, fullOpts, 0)) return false;
  try {
    return Buffer.byteLength(JSON.stringify(value), 'utf8') <= fullOpts.maxBytes;
  } catch {
    return false;
  }
}

const MIN_CLIENT_DATE_MS = Date.parse('2020-01-01T00:00:00.000Z');
const MAX_FUTURE_SKEW_MS = 5 * 60 * 1000; // 5 minutes, aligned with firestore.rules

/**
 * Validates client-supplied timestamps so far-future timestamps cannot permanently
 * lock out Last-Write-Wins sync merges across devices.
 */
export const boundedClientDateSchema = z.coerce
  .date()
  .refine(
    (d) =>
      !Number.isNaN(d.getTime()) &&
      d.getTime() >= MIN_CLIENT_DATE_MS &&
      d.getTime() <= Date.now() + MAX_FUTURE_SKEW_MS,
    { message: 'clientUpdatedAt is outside the allowed clock-skew window' },
  );
