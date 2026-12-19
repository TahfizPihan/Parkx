// All business rules live here so they can be changed without touching logic.
export function loadConfig(env = process.env) {
  const production = env.NODE_ENV === 'production';
  const num = (v, d) => (v === undefined || v === '' ? d : Number(v));
  return {
    production,
    port: num(env.PORT, 3000),
    databaseUrl: env.DATABASE_URL || 'postgres://postgres:postgres@localhost:5432/smartparking',
    publicBaseUrl: env.PUBLIC_BASE_URL || 'http://localhost:3000',
    internalSecret: env.INTERNAL_SECRET || '',
    otp: {
      length: 6,
      ttlSec: 300,
      maxAttempts: 5,
      cooldownSec: num(env.OTP_COOLDOWN_SEC, 60),
      maxPerHour: 5,
      pepper: env.OTP_PEPPER || 'dev-pepper',
      devFixed: production ? '' : env.DEV_FIXED_OTP || '',
    },
    sessionDays: 30,
    parking: {
      ratePerBlock: 20, // Taka
      blockMinutes: 30,
      holdMinutes: 15, // arrival window
      prebookMinMinutesAhead: 5,
      prebookMaxMinutesAhead: 120,
      freeCancelBeforeMinutes: 30, // pre-booking
      cancelGraceMinutes: 5, // always free this soon after booking
      cancelFee: 20, // one block
      checkinRadiusM: num(env.CHECKIN_RADIUS_M, 150),
    },
    sms: {
      provider: env.SMS_PROVIDER || 'console',
      url: env.SMS_HTTP_URL || '',
      headers: env.SMS_HTTP_HEADERS || '{}',
      body: env.SMS_HTTP_BODY || '{"to":"{to}","message":"{message}"}',
    },
    payment: {
      provider: env.PAYMENT_PROVIDER || 'mock',
      sslcommerz: {
        storeId: env.SSLCOMMERZ_STORE_ID || '',
        storePassword: env.SSLCOMMERZ_STORE_PASSWORD || '',
        sandbox: env.SSLCOMMERZ_SANDBOX !== 'false',
      },
    },
  };
}

export function assertProductionSafe(config) {
  if (!config.production) return;
  const problems = [];
  if (config.sms.provider === 'console') problems.push('SMS_PROVIDER=console would print OTPs to logs');
  if (config.payment.provider === 'mock') problems.push('PAYMENT_PROVIDER=mock would accept fake payments');
  if (config.otp.pepper === 'dev-pepper') problems.push('OTP_PEPPER is not set');
  if (!config.internalSecret) problems.push('INTERNAL_SECRET is not set');
  if (problems.length) throw new Error('Unsafe production config: ' + problems.join('; '));
}
