// A small in-memory stand-in for the part of Firestore that the backend uses, so the test-suite can run
// anywhere. It copies the behaviours the code depends on:
//  - transactions are optimistic: a commit fails with ABORTED (code 10) if anything the transaction read
//    (a document, or the result of a query) changed in the meantime, and the SDK-style retry then re-runs it
//  - reads must come before writes in a transaction; at most 500 writes per transaction or batch
//  - update() on a missing document fails; documents without a field are left out of orderBy() queries
//  - Dates are stored as Timestamps (read back with .toDate())
// It does NOT prove Google's servers behave the same. Run `npm run test:emulator` against the real
// Firestore emulator for that (see README).
import crypto from 'node:crypto';

export class Timestamp {
  constructor(ms) { this.ms = ms; }
  toDate() { return new Date(this.ms); }
  toMillis() { return this.ms; }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const err = (code, message) => Object.assign(new Error(message), { code });
const autoId = () => crypto.randomBytes(15).toString('base64url').slice(0, 20);

function toStored(v) {
  if (v instanceof Date) return new Timestamp(v.getTime());
  if (Array.isArray(v)) return v.map(toStored);
  if (v && typeof v === 'object' && !(v instanceof Timestamp)) {
    const o = {};
    for (const [k, x] of Object.entries(v)) if (x !== undefined) o[k] = toStored(x);
    return o;
  }
  return v;
}
const clone = (v) => {
  if (Array.isArray(v)) return v.map(clone);
  if (v && typeof v === 'object' && !(v instanceof Timestamp)) return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, clone(x)]));
  return v;
};
const cmpVal = (v) => (v instanceof Timestamp ? v.ms : v instanceof Date ? v.getTime() : v);

class DocSnap {
  constructor(ref, stored) { this.ref = ref; this.id = ref.id; this._d = stored; }
  get exists() { return this._d !== undefined; }
  data() { return this._d === undefined ? undefined : clone(this._d); }
}
class QuerySnap {
  constructor(docs) { this.docs = docs; }
  get empty() { return this.docs.length === 0; }
  get size() { return this.docs.length; }
}

class Query {
  constructor(db, path, filters = [], order = null, lim = null) { this.db = db; this.path = path; this.filters = filters; this.order = order; this.lim = lim; }
  where(f, op, v) { return new Query(this.db, this.path, [...this.filters, [f, op, v]], this.order, this.lim); }
  orderBy(f, dir = 'asc') { return new Query(this.db, this.path, this.filters, [f, dir], this.lim); }
  limit(n) { return new Query(this.db, this.path, this.filters, this.order, n); }
  _run() {
    let rows = [];
    for (const [p, doc] of this.db._docs) {
      if (doc.data === undefined || !p.startsWith(this.path + '/') || p.slice(this.path.length + 1).includes('/')) continue;
      const ok = this.filters.every(([f, op, v]) => {
        if (!(f in doc.data)) return false;
        const a = cmpVal(doc.data[f]), b = cmpVal(v);
        switch (op) {
          case '==': return a === b;
          case '<': return a < b;
          case '<=': return a <= b;
          case '>': return a > b;
          case '>=': return a >= b;
          case 'in': return v.map(cmpVal).includes(a);
          default: throw new Error('fake firestore: unsupported operator ' + op);
        }
      });
      if (ok && (!this.order || this.order[0] in doc.data)) rows.push([p, doc]);
    }
    if (this.order) {
      const [f, dir] = this.order;
      rows.sort((x, y) => (cmpVal(x[1].data[f]) < cmpVal(y[1].data[f]) ? -1 : cmpVal(x[1].data[f]) > cmpVal(y[1].data[f]) ? 1 : 0) * (dir === 'desc' ? -1 : 1));
    } else rows.sort((x, y) => (x[0] < y[0] ? -1 : 1));
    if (this.lim !== null) rows = rows.slice(0, this.lim);
    return rows;
  }
  async get() {
    await sleep(Math.random() * 2);
    return new QuerySnap(this._run().map(([p, d]) => new DocSnap(this.db._ref(p), d.data)));
  }
}

class CollectionRef extends Query {
  doc(id) { return this.db._ref(`${this.path}/${id ?? autoId()}`); }
}

class DocRef {
  constructor(db, path) { this.db = db; this.path = path; this.id = path.split('/').at(-1); }
  collection(name) { return new CollectionRef(this.db, `${this.path}/${name}`); }
  async get() { await sleep(Math.random() * 2); return this.db._snap(this); }
  async set(data) { this.db._commitWrites([['set', this, data]]); }
  async update(data) { this.db._commitWrites([['update', this, data]]); }
  async delete() { this.db._commitWrites([['delete', this]]); }
}

class Tx {
  constructor(db) { this.db = db; this.reads = []; this.writes = []; }
  async get(x) {
    if (this.writes.length) throw err(3, 'Firestore transactions require all reads to be executed before all writes.');
    await sleep(Math.random() * 3);
    if (x instanceof DocRef) {
      this.reads.push({ kind: 'doc', path: x.path, v: this.db._docs.get(x.path)?.v ?? 0 });
      return this.db._snap(x);
    }
    const rows = x._run();
    this.reads.push({ kind: 'query', query: x, paths: new Set(rows.map(([p]) => p)), sig: sig(rows) });
    return new QuerySnap(rows.map(([p, d]) => new DocSnap(this.db._ref(p), d.data)));
  }
  set(ref, data) { this.writes.push(['set', ref, data]); return this; }
  update(ref, data) { this.writes.push(['update', ref, data]); return this; }
  delete(ref) { this.writes.push(['delete', ref]); return this; }
}
// Strict on purpose: a query only protects the documents it returned. A NEW document appearing inside the
// queried range is NOT detected (no phantom protection), so the code must not rely on it; the lot-level write does.
const sigOfExisting = (r) => sig(r.query._run().filter(([p]) => r.paths.has(p)));
const sig = (rows) => rows.map(([p, d]) => p + '@' + d.v).join('|');

class Batch {
  constructor(db) { this.db = db; this.writes = []; }
  set(ref, data) { this.writes.push(['set', ref, data]); return this; }
  update(ref, data) { this.writes.push(['update', ref, data]); return this; }
  delete(ref) { this.writes.push(['delete', ref]); return this; }
  async commit() { this.db._commitWrites(this.writes); }
}

export class FakeFirestore {
  constructor() { this._docs = new Map(); this.aborts = 0; }
  _ref(path) { return new DocRef(this, path); }
  _snap(ref) { return new DocSnap(ref, this._docs.get(ref.path)?.data); }
  collection(name) { return new CollectionRef(this, name); }
  batch() { return new Batch(this); }
  async getAll(...refs) { return refs.map((r) => this._snap(r)); }
  async terminate() {}

  // Applies writes all-or-nothing. Synchronous, so nothing can interleave with a commit.
  _commitWrites(writes, reads = []) {
    if (writes.length > 500) throw err(3, 'maximum 500 writes allowed per request');
    for (const r of reads) {
      if (r.kind === 'doc') { if ((this._docs.get(r.path)?.v ?? 0) !== r.v) { this.aborts++; throw err(10, 'ABORTED: too much contention on these documents'); } }
      else if (sigOfExisting(r) !== r.sig) { this.aborts++; throw err(10, 'ABORTED: too much contention on these documents'); }
    }
    const staged = new Map(); // path -> data | null (deleted)
    const view = (p) => (staged.has(p) ? staged.get(p) : this._docs.get(p)?.data ?? null);
    for (const [op, ref, data] of writes) {
      const cur = view(ref.path);
      if (op === 'set') staged.set(ref.path, toStored(data));
      else if (op === 'update') {
        if (cur === null) throw err(5, `NOT_FOUND: No document to update: ${ref.path}`);
        staged.set(ref.path, { ...cur, ...toStored(data) });
      } else staged.set(ref.path, null);
    }
    for (const [p, data] of staged) {
      const v = (this._docs.get(p)?.v ?? 0) + 1;
      // a deleted document keeps its version (data undefined) so transactions that read it see a change
      this._docs.set(p, { data: data === null ? undefined : data, v });
    }
  }

  async runTransaction(fn, { maxAttempts = 5 } = {}) {
    for (let attempt = 1; ; attempt++) {
      const tx = new Tx(this);
      const result = await fn(tx); // errors thrown by fn abort without retry, like the real SDK
      try {
        this._commitWrites(tx.writes, tx.reads);
        return result;
      } catch (e) {
        if (e.code !== 10 || attempt >= maxAttempts) throw e;
        await sleep(Math.random() * 10);
      }
    }
  }
}
