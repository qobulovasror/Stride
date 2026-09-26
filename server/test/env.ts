process.env.NODE_ENV = 'test';
process.env.DATABASE_URL = process.env.TEST_DATABASE_URL ?? 'postgres://stride:stride@localhost:55432/stride_test';
process.env.TOKEN_PEPPER = 'test-pepper';
process.env.AI_PROVIDER = 'mock';
process.env.DEMO_MODE = 'true';
process.env.AUTH_RATE_LIMIT = '100000';
