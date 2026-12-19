// SMS sender. "console" prints the message (development). "http" posts JSON to your SMS gateway.
//
// UNVERIFIED against any real gateway: every provider has its own URL and field names.
// Fill SMS_HTTP_URL / SMS_HTTP_HEADERS / SMS_HTTP_BODY from your provider's API page.
export function createSms(config) {
  if (config.sms.provider === 'http') {
    return {
      name: 'http',
      async send(to, message) {
        if (!config.sms.url) throw new Error('SMS_HTTP_URL is not set');
        const fill = (s) => s.replaceAll('{to}', to).replaceAll('{message}', JSON.stringify(message).slice(1, -1));
        const res = await fetch(config.sms.url, {
          method: 'POST',
          headers: { 'content-type': 'application/json', ...JSON.parse(config.sms.headers) },
          body: fill(config.sms.body),
        });
        if (!res.ok) throw new Error(`SMS gateway returned ${res.status}`);
      },
    };
  }
  return {
    name: 'console',
    async send(to, message) {
      console.log(`[sms:console] to=${to} message="${message}"`);
    },
  };
}
