import { Test } from '@nestjs/testing';
import type { INestApplication } from '@nestjs/common';
import { JwtModule, JwtService } from '@nestjs/jwt';
import request from 'supertest';
import type { App } from 'supertest/types';
import { BrandsModule } from '../brands/brands.module';
import { BrandsService } from '../brands/brands.service';
import { CategoriesModule } from '../categories/categories.module';
import { CategoriesService } from '../categories/categories.service';
import { UploadsModule } from '../uploads/uploads.module';
import { UploadsService } from '../uploads/uploads.service';

jest.mock('../prisma/prisma.service', () => ({ PrismaService: class {} }));

// API mở ra Internet: mọi thao tác ghi vào danh mục, thương hiệu, kho ảnh phải có token quản trị.
describe('catalog and upload write authorization', () => {
  let app: INestApplication<App>;
  let jwt: JwtService;
  const catalog = () => ({
    findAll: jest.fn().mockResolvedValue([]),
    findTree: jest.fn().mockResolvedValue([]),
    create: jest.fn().mockResolvedValue({ id: 'new' }),
    update: jest.fn().mockResolvedValue({ id: 'id' }),
    softDelete: jest.fn().mockResolvedValue({ id: 'id' }),
  });
  const brands = catalog();
  const categories = catalog();
  const uploads = { uploadImage: jest.fn().mockResolvedValue({ url: 'u' }) };

  const writes = [
    ['post', '/brands', brands.create],
    ['patch', '/brands/id', brands.update],
    ['delete', '/brands/id', brands.softDelete],
    ['post', '/categories', categories.create],
    ['patch', '/categories/id', categories.update],
    ['delete', '/categories/id', categories.softDelete],
    ['post', '/uploads/image', uploads.uploadImage],
  ] as const;

  const send = (method: 'post' | 'patch' | 'delete', path: string) => {
    const call = request(app.getHttpServer())[method](path);
    return path === '/uploads/image'
      ? call.attach('file', Buffer.from('png'), {
          filename: 'a.png',
          contentType: 'image/png',
        })
      : call.send({ name: 'Test', slug: 'test' });
  };

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      imports: [
        JwtModule.register({ global: true, secret: 'local-write-test-key' }),
        BrandsModule,
        CategoriesModule,
        UploadsModule,
      ],
    })
      .overrideProvider(BrandsService)
      .useValue(brands)
      .overrideProvider(CategoriesService)
      .useValue(categories)
      .overrideProvider(UploadsService)
      .useValue(uploads)
      .compile();
    app = module.createNestApplication();
    await app.init();
    jwt = module.get(JwtService);
  });

  beforeEach(() => jest.clearAllMocks());
  afterAll(async () => {
    await app.close();
  });

  it.each(writes)(
    'blocks %s %s without an admin token',
    async (method, path, handler) => {
      await send(method, path).expect(401);
      const customer = jwt.sign({ sub: 'customer', typ: 'customer' });
      await send(method, path)
        .set('Authorization', `Bearer ${customer}`)
        .expect(401);
      expect(handler).not.toHaveBeenCalled();
    },
  );

  it.each(writes)(
    'allows %s %s for an admin',
    async (method, path, handler) => {
      const admin = jwt.sign({ sub: 'admin', name: 'Test', typ: 'admin' });
      const res = await send(method, path).set(
        'Authorization',
        `Bearer ${admin}`,
      );
      expect(res.status).toBeLessThan(300);
      expect(handler).toHaveBeenCalledTimes(1);
    },
  );

  it.each(['/brands', '/categories'])('keeps GET %s public', async (path) => {
    await request(app.getHttpServer()).get(path).expect(200);
  });
});
