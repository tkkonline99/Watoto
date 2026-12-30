import {
  CanActivate,
  ExecutionContext,
  Injectable,
  Optional,
  UnauthorizedException,
} from '@nestjs/common';
import type { Request } from 'express';
import { PrismaService } from '../../common/prisma/prisma.service';
import { TokenService, WatotoClaims } from './token.service';

export interface AuthedRequest extends Request {
  principal: WatotoClaims;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly tokens: TokenService,
    @Optional() private readonly prisma?: PrismaService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest<AuthedRequest>();
    const header = req.headers.authorization ?? '';
    const [scheme, token] = header.split(' ');
    if (scheme !== 'Bearer' || !token || token.length > 4096) {
      throw new UnauthorizedException('Missing bearer token');
    }
    let claims: WatotoClaims;
    try {
      claims = await this.tokens.verify(token);
    } catch {
      throw new UnauthorizedException('Invalid or expired token');
    }

    // Revocation / soft-delete check when user record exists in PostgreSQL.
    if (this.prisma && claims.role !== 'child' && UUID_RE.test(claims.sub)) {
      const user = await this.prisma.user
        .findUnique({
          where: { id: claims.sub },
          select: { isActive: true, deletedAt: true },
        })
        .catch(() => null);
      if (user && (!user.isActive || user.deletedAt !== null)) {
        throw new UnauthorizedException('Account is deactivated or scheduled for deletion');
      }
    }

    req.principal = claims;
    return true;
  }
}
