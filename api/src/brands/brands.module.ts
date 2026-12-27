import { Module } from '@nestjs/common';
import { BrandsService } from './brands.service';
import { BrandsController } from './brands.controller';
import { AdminGuard } from '../admin/admin.guard';

@Module({
  controllers: [BrandsController],
  providers: [BrandsService, AdminGuard],
})
export class BrandsModule {}
