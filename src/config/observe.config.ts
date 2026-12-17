import { registerAs } from '@nestjs/config';

export default registerAs('observe', () => ({
  key: process.env.OBSERVE_APP_KEY,
  app_secret: process.env.OBSERVE_APP_SECRET,
}));