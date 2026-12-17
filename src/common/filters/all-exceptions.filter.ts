import {
    ArgumentsHost,
    Catch,
    ExceptionFilter,
    HttpException,
    HttpStatus,
    Logger,
  } from '@nestjs/common';
  import type { Request, Response } from 'express';
  
  // Định dạng lỗi chuẩn mà mọi API trả về
  export interface ErrorResponse {
    code: string;
    message: string;
    details: unknown;
  }
  
  @Catch() // để trống = bắt MỌI loại lỗi
  export class AllExceptionsFilter implements ExceptionFilter {
    private readonly logger = new Logger(AllExceptionsFilter.name);
  
    catch(exception: unknown, host: ArgumentsHost): void {
      const ctx = host.switchToHttp();
      const response = ctx.getResponse<Response>();
      const request = ctx.getRequest<Request>();
  
      // Mặc định: lỗi không lường trước -> 500
      let status = HttpStatus.INTERNAL_SERVER_ERROR;
      let body: ErrorResponse = {
        code: 'INTERNAL_ERROR',
        message: 'Internal server error',
        details: null,
      };
  
      if (exception instanceof HttpException) {
        // Lỗi HTTP có chủ đích: NotFoundException, BadRequestException...
        status = exception.getStatus();
        const res = exception.getResponse();
  
        if (typeof res === 'string') {
          // vd: throw new NotFoundException('Listing not found')
          body = { code: HttpStatus[status], message: res, details: null };
        } else {
          // vd: throw new BadRequestException({ code, message, details })
          const r = res as Record<string, any>;
          body = {
            code: r.code ?? HttpStatus[status],
            message: Array.isArray(r.message)
              ? r.message.join(', ')
              : (r.message ?? exception.message),
            details: r.details ?? null,
          };
        }
      } else {
        // Lỗi bất ngờ (bug, DB sập...) -> log stack để debug, không lộ ra client
        const err = exception as Error;
        this.logger.error(
          `${request.method} ${request.url} -> ${err?.message}`,
          err?.stack,
        );
      }
  
      response.status(status).json(body);
    }
  }