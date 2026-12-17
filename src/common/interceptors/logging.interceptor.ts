import {
  CallHandler,
  ExecutionContext,
  Injectable,
  Logger,
  NestInterceptor,
} from '@nestjs/common';
import type { Request, Response } from 'express';
import { Observable, tap } from 'rxjs';
import { REQUEST_ID_HEADER } from '../middleware/request-id.middleware';

@Injectable()
export class LoggingInterceptor implements NestInterceptor {
  private readonly logger = new Logger('HTTP');

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const http = context.switchToHttp();
    const request = http.getRequest<Request>();
    const response = http.getResponse<Response>();
    const { method, originalUrl } = request;
    const requestId = request.headers[REQUEST_ID_HEADER] as string | undefined;
    const start = Date.now(); // mốc thời gian TRƯỚC khi vào handler

    return next.handle().pipe(
      tap({
        // handler chạy xong thành công
        next: () => {
          const ms = Date.now() - start;
          this.logger.log(
            `[${requestId}] ${method} ${originalUrl} ${response.statusCode} - ${ms}ms`,
          );
        },
        // handler ném lỗi
        error: (err: Error) => {
          const ms = Date.now() - start;
          this.logger.warn(
            `[${requestId}] ${method} ${originalUrl} FAILED (${err.message}) - ${ms}ms`,
          );
        },
      }),
    );
  }
}