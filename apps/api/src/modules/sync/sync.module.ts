import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { LearningModule } from '../learning/learning.module';
import { BackupController } from './backup.controller';
import { SyncController } from './sync.controller';
import { SyncService } from './sync.service';

@Module({
  imports: [AuthModule, LearningModule],
  controllers: [SyncController, BackupController],
  providers: [SyncService],
})
export class SyncModule {}
