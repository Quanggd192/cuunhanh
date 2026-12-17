import { Injectable, NestMiddleware } from '@nestjs/common';
import type { NextFunction, Request, Response } from 'express';
import { randomUUID } from 'node:crypto';

export const REQUEST_ID_HEADER = 'x-request-id';

// Middleware chạy ĐẦU TIÊN trong lifecycle, trước cả guard.
// Nó chỉ thấy req/res thô của Express, không biết controller nào sẽ xử lý.
@Injectable()
export class RequestIdMiddleware implements NestMiddleware {
  use(req: Request, res: Response, next: NextFunction): void {
    // Client (hoặc gateway phía trước) gửi sẵn ID thì dùng lại, không thì tự tạo
    const incoming = req.header(REQUEST_ID_HEADER);
    const requestId =
      incoming && incoming.length <= 100 ? incoming : randomUUID();

    req.headers[REQUEST_ID_HEADER] = requestId; // để các lớp sau đọc được
    res.setHeader(REQUEST_ID_HEADER, requestId); // trả về cho client

    next(); // BẮT BUỘC gọi, không thì request bị treo
  }
}