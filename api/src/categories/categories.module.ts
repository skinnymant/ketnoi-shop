import { Module } from '@nestjs/common';
import { CategoriesService } from './categories.service';
import { CategoriesController } from './categories.controller';
import { AdminGuard } from '../admin/admin.guard';

@Module({
  controllers: [CategoriesController],
  providers: [CategoriesService, AdminGuard],
})
export class CategoriesModule {}
