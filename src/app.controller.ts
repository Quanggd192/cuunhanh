import { Controller, Get, Post, Body, NotFoundException } from '@nestjs/common';
import { AppService } from './app.service.js';
import { IsNotEmpty, IsNumber, IsString, Min } from 'class-validator'
class CreateListingDto {
  @IsString()
  @IsNotEmpty()
  title: string;

  @IsNumber()
  @Min(0)
  price: number;
}
@Controller()
export class AppController {
  [x: string]: any;
  constructor(private readonly appService: AppService) {}

  @Get('ok')
  ok() {
    return { status: 'ok' }
  }

  @Get('not-found')
  notFound() {
    throw new NotFoundException('Listing not found')
  }
  
  @Get('crash')
  crash() {
    throw new Error('DB connection lost'); // Simulate unexpected error
  }

  @Post('listing')
  create(@Body() dto: CreateListingDto) {
    return dto;
  }
}
