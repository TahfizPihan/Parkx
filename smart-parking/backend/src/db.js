import pg from 'pg';

// Both the pool and a transaction handle expose query(text, params).
export function createDb(connectionString, { max = 10 } = {}) {
  const pool = new pg.Pool({ connectionString, max });
  // Idle connections can be closed by the database (restart, scale-to-zero on free hosts such as Neon).
  // Without this handler that event would crash the whole server. The pool simply opens a new connection.
  pool.on('error', (err) => console.warn('[db] idle connection dropped:', err.message));
  return {
    query: (text, params) => pool.query(text, params),
    async tx(fn) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const result = await fn({ query: (t, p) => client.query(t, p) });
        await client.query('COMMIT');
        return result;
      } catch (e) {
        try { await client.query('ROLLBACK'); } catch { /* ignore */ }
        throw e;
      } finally {
        client.release();
      }
    },
    close: () => pool.end(),
  };
}
