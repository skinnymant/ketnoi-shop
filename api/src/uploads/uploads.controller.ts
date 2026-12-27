import {
  BadRequestException,
  Controller,
  Post,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { UploadsService } from './uploads.service';
import type { UploadedImageFile } from './uploads.service';
import { AdminGuard } from '../admin/admin.guard';

@Controller('uploads')
export class UploadsController {
  constructor(private readonly service: UploadsService) {}

  // POST /uploads/image  (multipart/form-data, field name: "file", chỉ admin)
  @Post('image')
  @UseGuards(AdminGuard)
  @UseInterceptors(
    FileInterceptor('file', {
      limits: { fileSize: 5 * 1024 * 1024 }, // tối đa 5MB
    }),
  )
  async uploadImage(@UploadedFile() file: UploadedImageFile) {
    if (!file) {
      throw new BadRequestException(
        'Chưa nhận được file — field name phải là "file"',
      );
    }
    if (!file.mimetype?.startsWith('image/')) {
      throw new BadRequestException('Chỉ chấp nhận file ảnh (image/*)');
    }
    return this.service.uploadImage(file);
  }
}
