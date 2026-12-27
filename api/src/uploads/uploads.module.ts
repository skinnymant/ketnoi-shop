import { Module } from '@nestjs/common';
import { UploadsController } from './uploads.controller';
import { UploadsService } from './uploads.service';
import { AdminGuard } from '../admin/admin.guard';

@Module({
  controllers: [UploadsController],
  providers: [UploadsService, AdminGuard],
})
export class UploadsModule {}
