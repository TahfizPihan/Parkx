import { colOf, recs } from '../store.js';

// In-app notifications are stored under users/{id}/notifications (the app polls GET /notifications).
// Push (FCM) is NOT wired: this is the single place to add it, using users.push_token.
// `w` is a transaction or a batch (anything with .set()).
export function notify(db, w, userId, bookingId, type, title, body) {
  const ref = colOf(db)('users').doc(userId).collection('notifications').doc();
  w.set(ref, { booking_id: bookingId, type, title, body, read_at: null, created_at: new Date() });
}

export function createNotifications({ db }) {
  const col = colOf(db);
  return {
    async list(userId) {
      const qs = await col('users').doc(userId).collection('notifications').orderBy('created_at', 'desc').limit(50).get();
      return recs(qs);
    },
    async markAllRead(userId) {
      const qs = await col('users').doc(userId).collection('notifications').where('read_at', '==', null).get();
      const now = new Date();
      for (let i = 0; i < qs.docs.length; i += 400) {
        const batch = db.batch();
        for (const d of qs.docs.slice(i, i + 400)) batch.update(d.ref, { read_at: now });
        await batch.commit();
      }
    },
  };
}
