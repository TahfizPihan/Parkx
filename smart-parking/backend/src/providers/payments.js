// Payment providers. initiate() returns either
//   { status: 'succeeded', providerRef }                 (mock: money "moves" instantly)
//   { status: 'redirect', url, providerRef }             (gateway: open url, gateway calls our IPN)
//   { status: 'failed', reason }
export function createPaymentProvider(config) {
  if (config.payment.provider === 'sslcommerz') return sslcommerz(config);
  return mock();
}

function mock() {
  return {
    name: 'mock',
    async initiate({ payment, simulate }) {
      if (simulate === 'fail') return { status: 'failed', reason: 'Simulated payment failure' };
      return { status: 'succeeded', providerRef: 'MOCK-' + payment.id.slice(0, 8).toUpperCase() };
    },
    async verifyIpn() {
      return { ok: false };
    },
  };
}

// SSLCommerz hosted checkout (cards, bKash and other wallets on their gateway page).
// Written from their public v4 documentation; NOT tested against the sandbox from this build
// environment. Test it with your sandbox keys before going live. Confirm Nagad availability with them.
function sslcommerz(config) {
  const c = config.payment.sslcommerz;
  const base = c.sandbox ? 'https://sandbox.sslcommerz.com' : 'https://securepay.sslcommerz.com';
  const channels = { bkash: 'bkash', nagad: 'nagad', card: 'visacard,mastercard,amexcard' };
  return {
    name: 'sslcommerz',
    async initiate({ payment, booking, user, lot }) {
      const form = new URLSearchParams({
        store_id: c.storeId,
        store_passwd: c.storePassword,
        total_amount: String(payment.amount),
        currency: 'BDT',
        tran_id: payment.id,
        success_url: `${config.publicBaseUrl}/payments/sslcommerz/return?result=success`,
        fail_url: `${config.publicBaseUrl}/payments/sslcommerz/return?result=fail`,
        cancel_url: `${config.publicBaseUrl}/payments/sslcommerz/return?result=cancel`,
        ipn_url: `${config.publicBaseUrl}/payments/sslcommerz/ipn`,
        shipping_method: 'NO',
        product_name: `Parking at ${lot?.name ?? 'lot'}`,
        product_category: 'Parking',
        product_profile: 'general',
        cus_name: user.full_name,
        cus_email: 'noreply@example.com',
        cus_add1: 'Dhaka',
        cus_city: 'Dhaka',
        cus_country: 'Bangladesh',
        cus_phone: user.phone,
        value_a: booking.id,
        multi_card_name: channels[payment.method] ?? '',
      });
      const res = await fetch(`${base}/gwprocess/v4/api.php`, { method: 'POST', body: form });
      const json = await res.json().catch(() => ({}));
      if (json.status !== 'SUCCESS' || !json.GatewayPageURL) {
        return { status: 'failed', reason: json.failedreason || 'Gateway rejected the request' };
      }
      return { status: 'redirect', url: json.GatewayPageURL, providerRef: json.sessionkey };
    },
    // Called from the IPN: never trust the posted body, ask SSLCommerz to confirm val_id.
    async verifyIpn(body) {
      if (!body?.val_id) return { ok: false };
      const url = `${base}/validator/api/validationserverAPI.php?val_id=${encodeURIComponent(body.val_id)}` +
        `&store_id=${encodeURIComponent(c.storeId)}&store_passwd=${encodeURIComponent(c.storePassword)}&format=json`;
      const res = await fetch(url);
      const json = await res.json().catch(() => ({}));
      const valid = json.status === 'VALID' || json.status === 'VALIDATED';
      return { ok: valid, tranId: json.tran_id, amount: Number(json.amount), currency: json.currency, providerRef: json.bank_tran_id };
    },
  };
}
