import { BadRequestException, ValidationPipe } from '@nestjs/common';
import type { ValidationError } from 'class-validator';

// Một lỗi validate của một field, trả về trong `details`
export interface FieldError {
  field: string; // vd: "title", hoặc "address.city" nếu DTO lồng nhau
  errors: string[]; // vd: ["title should not be empty"]
}

// class-validator trả lỗi dạng cây (DTO lồng DTO có `children`).
// Hàm này "duỗi" cây thành mảng phẳng để client dễ đọc.
function flattenErrors(errors: ValidationError[], parentPath = ''): FieldError[] {
  const result: FieldError[] = [];

  for (const error of errors) {
    const path = parentPath ? `${parentPath}.${error.property}` : error.property;

    if (error.constraints) {
      result.push({ field: path, errors: Object.values(error.constraints) });
    }

    if (error.children && error.children.length > 0) {
      result.push(...flattenErrors(error.children, path));
    }
  }

  return result;
}

// ValidationPipe dùng cho toàn app, đã cấu hình sẵn.
// Kế thừa ValidationPipe gốc của Nest, chỉ truyền option vào constructor.
export class GlobalValidationPipe extends ValidationPipe {
  constructor() {
    super({
      whitelist: true, // tự bỏ field không khai báo trong DTO
      forbidNonWhitelisted: true, // gửi field lạ -> báo lỗi 400 thay vì lặng lẽ bỏ
      transform: true, // biến body thành instance của class DTO, ép kiểu param/query
      transformOptions: {
        enableImplicitConversion: true, // "10" trong query -> number 10 nếu DTO khai báo number
      },
      // Thay format lỗi mặc định của Nest bằng format chuẩn của mình.
      // AllExceptionsFilter sẽ đọc code/message/details từ đây.
      exceptionFactory: (errors: ValidationError[]) =>
        new BadRequestException({
          code: 'VALIDATION_ERROR',
          message: 'Invalid input',
          details: flattenErrors(errors),
        }),
    });
  }
}