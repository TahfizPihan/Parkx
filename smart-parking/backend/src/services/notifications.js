// In-app notifications are stored in the database (the app polls GET /notifications).
// Push (FCM) is NOT wired: push() below is the single place to add it, using users.push_token.
export async function notify(q, userId, bookingId, type, title, body) {
  await q.query(
    `INSERT INTO notifications (user_id, booking_id, type, title, body) VALUES ($1,$2,$3,$4,$5)`,
    [userId, bookingId, type, title, body],
  );
}

export function createNotifications({ db }) {
  return {
    async list(userId) {
      const { rows } = await db.query(
        `SELECT id, booking_id, type, title, body, read_at, created_at
           FROM notifications WHERE user_id=$1 ORDER BY created_at DESC LIMIT 50`, [userId]);
      return rows;
    },
    async markAllRead(userId) {
      await db.query(`UPDATE notifications SET read_at=now() WHERE user_id=$1 AND read_at IS NULL`, [userId]);
    },
  };
}
