import { Module } from '@nestjs/common';
import { JwtModule } from '@nestjs/jwt';
import { loadConfig } from '../../common/config/config';
import { AuthController } from './auth.controller';
import { TokenService, WATOTO_JWT_AUDIENCE, WATOTO_JWT_ISSUER } from './token.service';
import { JwtAuthGuard } from './jwt-auth.guard';

@Module({
  imports: [
    JwtModule.registerAsync({
      useFactory: () => {
        const config = loadConfig();
        return {
          secret: config.jwtSecret,
          signOptions: {
            algorithm: 'HS256',
            expiresIn: config.jwtAccessTtl,
            issuer: WATOTO_JWT_ISSUER,
            audience: WATOTO_JWT_AUDIENCE,
          },
          verifyOptions: {
            algorithms: ['HS256'],
            issuer: WATOTO_JWT_ISSUER,
            audience: WATOTO_JWT_AUDIENCE,
          },
        };
      },
    }),
  ],
  controllers: [AuthController],
  providers: [TokenService, JwtAuthGuard],
  exports: [TokenService, JwtAuthGuard, JwtModule],
})
export class AuthModule {}
