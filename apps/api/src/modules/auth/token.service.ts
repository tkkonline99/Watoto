import { Injectable, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { z } from 'zod';

export const WATOTO_JWT_ISSUER = 'watoto-api';
export const WATOTO_JWT_AUDIENCE = 'watoto-app';

export type PrincipalRole = 'child' | 'parent' | 'teacher' | 'admin' | 'super_admin';

export const watotoClaimsSchema = z
  .object({
    sub: z.string().min(1).max(128),
    role: z.enum(['child', 'parent', 'teacher', 'admin', 'super_admin']),
    familyId: z.string().min(1).max(128).optional(),
    childId: z.string().uuid().optional(),
    ent: z.enum(['free', 'premium']).optional(),
  })
  .refine((c) => c.role !== 'child' || Boolean(c.childId), {
    message: 'Child token requires childId claim',
  });

export type WatotoClaims = z.infer<typeof watotoClaimsSchema>;

@Injectable()
export class TokenService {
  constructor(private readonly jwt: JwtService) {}

  async issueAccessToken(claims: WatotoClaims): Promise<string> {
    const validated = watotoClaimsSchema.parse(claims);
    return this.jwt.signAsync(validated, {
      algorithm: 'HS256',
      issuer: WATOTO_JWT_ISSUER,
      audience: WATOTO_JWT_AUDIENCE,
    });
  }

  async verify(token: string): Promise<WatotoClaims> {
    const raw = await this.jwt.verifyAsync<Record<string, unknown>>(token, {
      algorithms: ['HS256'],
      issuer: WATOTO_JWT_ISSUER,
      audience: WATOTO_JWT_AUDIENCE,
    });
    const parsed = watotoClaimsSchema.safeParse(raw);
    if (!parsed.success) {
      throw new UnauthorizedException('Malformed token claims');
    }
    if (parsed.data.role === 'child' && !parsed.data.childId) {
      throw new UnauthorizedException('Child token missing childId claim');
    }
    return parsed.data;
  }
}
