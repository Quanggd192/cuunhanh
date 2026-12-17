import { ConfigService } from '@nestjs/config';
import { NestFactory } from '@nestjs/core';
import { AppModule, ObserveInstrument } from './app.module.js';
import { AllExceptionsFilter, LoggingInterceptor, GlobalValidationPipe } from './common/index';

async function bootstrap() {
  const app = await NestFactory.create(AppModule, {
    instrument: ObserveInstrument,
  });
  const config = app.get(ConfigService);
  app.useGlobalPipes(new GlobalValidationPipe());
  app.useGlobalFilters(new AllExceptionsFilter()) 
  app.useGlobalInterceptors(new LoggingInterceptor())
  await app.listen(config.get('PORT') ?? 3000);
}
bootstrap();
