import { BadRequestException, Controller, Get, Param, Query, Req, UseGuards } from '@nestjs/common';
import { AgeBand } from '@prisma/client';
import { z } from 'zod';
import { AuthedRequest, JwtAuthGuard } from '../auth/jwt-auth.guard';
import { CatalogService } from './catalog.service';

const AGE_BAND_PARAM: Readonly<Record<string, AgeBand>> = Object.freeze({
  '0_2': 'b0_2',
  '3_5': 'b3_5',
  '6_8': 'b6_8',
  '9_10': 'b9_10',
});

const idOrSlugSchema = z
  .string()
  .min(1)
  .max(80)
  .regex(/^[A-Za-z0-9._-]+$/);

@Controller('catalog')
@UseGuards(JwtAuthGuard)
export class CatalogController {
  constructor(private readonly catalog: CatalogService) {}

  @Get('subjects')
  listSubjects(@Query('ageBand') ageBand?: string) {
    if (
      ageBand !== undefined &&
      !Object.prototype.hasOwnProperty.call(AGE_BAND_PARAM, ageBand)
    ) {
      throw new BadRequestException('ageBand must be one of 0_2, 3_5, 6_8, 9_10');
    }
    return this.catalog.listSubjects(ageBand ? AGE_BAND_PARAM[ageBand] : undefined);
  }

  @Get('courses/:id')
  getCourse(@Param('id') id: string) {
    const clean = idOrSlugSchema.safeParse(id);
    if (!clean.success) throw new BadRequestException('Invalid course identifier');
    return this.catalog.getCourse(clean.data);
  }

  @Get('lessons/:id')
  getLesson(@Req() req: AuthedRequest, @Param('id') id: string) {
    const clean = idOrSlugSchema.safeParse(id);
    if (!clean.success) throw new BadRequestException('Invalid lesson identifier');
    return this.catalog.getLesson(clean.data, req.principal);
  }

  @Get('quizzes/:id')
  getQuiz(@Req() req: AuthedRequest, @Param('id') id: string) {
    const clean = idOrSlugSchema.safeParse(id);
    if (!clean.success) throw new BadRequestException('Invalid quiz identifier');
    return this.catalog.getQuiz(clean.data, req.principal);
  }
}
