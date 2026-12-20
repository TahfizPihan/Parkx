import { Firestore } from '@google-cloud/firestore';

// Plain Firestore client using a service-account key (server side, so it bypasses security rules).
// With FIRESTORE_EMULATOR_HOST set, the same client talks to the local emulator instead.
export async function createDb(config) {
  // Local try-out only: DEV_MEMORY_DB=1 keeps everything in memory (lost on restart). Never allowed in production.
  if (process.env.DEV_MEMORY_DB === '1') {
    if (process.env.NODE_ENV === 'production') throw new Error('DEV_MEMORY_DB is not allowed in production.');
    const { FakeFirestore } = await import('../test/fakeFirestore.js');
    console.warn('[dev] using the in-memory database; data is lost when the server stops.');
    return new FakeFirestore();
  }
  const f = config.firebase;
  const opts = { projectId: f.projectId || undefined, ignoreUndefinedProperties: true };
  if (f.serviceAccount) {
    opts.credentials = { client_email: f.serviceAccount.client_email, private_key: f.serviceAccount.private_key };
    opts.projectId = opts.projectId || f.serviceAccount.project_id;
  }
  return new Firestore(opts);
}
