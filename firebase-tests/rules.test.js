// Run with:  cd firebase-tests && npm install && npx firebase emulators:exec --only firestore --project parkx-test "npm test"
const { test, before, after, beforeEach } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, serverTimestamp, writeBatch, GeoPoint,
  collection, getDocs, query, where, Timestamp,
} = require('firebase/firestore');

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'parkx-test',
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});
after(async () => env && (await env.cleanup()));

const profile = (role, extra = {}) => ({
  name: 'Test', email: 't@example.com', phone: '017', role,
  isActive: true, createdAt: new Date(), ...extra,
});

const spotData = (ownerId, extra = {}) => ({
  ownerId, ownerName: 'Owner', name: 'Gulshan Hub', address: 'Gulshan 1, Dhaka',
  location: new GeoPoint(23.78, 90.41), pricePerHour: 50, totalSlots: 10,
  availableSlots: 10, status: 'approved', isOpen: true, amenities: [],
  createdAt: new Date(), ...extra,
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/driver1'), profile('user'));
    await setDoc(doc(db, 'users/driver2'), profile('user'));
    await setDoc(doc(db, 'users/owner1'), profile('owner'));
    await setDoc(doc(db, 'users/admin1'), profile('admin'));
    await setDoc(doc(db, 'parking_spots/spotA'), spotData('owner1'));
    await setDoc(doc(db, 'parking_spots/spotPending'), spotData('owner1', { status: 'pending' }));
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();

function bookingFields(over = {}) {
  return {
    userId: 'driver1', userName: 'Test', userPhone: '017', ownerId: 'owner1',
    spotId: 'spotA', spotName: 'Gulshan Hub', spotAddress: 'Gulshan 1, Dhaka',
    startTime: Timestamp.now(), endTime: Timestamp.now(), durationHours: 2,
    totalAmount: 100, status: 'confirmed', paymentMethod: 'bKash',
    paymentStatus: 'paid', vehicleNumber: 'GA 11', createdAt: serverTimestamp(), ...over,
  };
}

function paymentFields(bookingId, over = {}) {
  return {
    bookingId, userId: 'driver1', ownerId: 'owner1', amount: 100,
    method: 'bKash', status: 'paid', transactionId: 'MOCK-1',
    createdAt: serverTimestamp(), ...over,
  };
}

async function book(db, bookingOver = {}, slots = 9) {
  const batch = writeBatch(db);
  batch.set(doc(db, 'bookings/b1'), bookingFields(bookingOver));
  batch.set(doc(db, 'payments/p1'), paymentFields('b1'));
  batch.update(doc(db, 'parking_spots/spotA'), { availableSlots: slots });
  return batch.commit();
}

// ── users ──
test('can register as driver or owner', async () => {
  const db = env.authenticatedContext('new1').firestore();
  await assertSucceeds(setDoc(doc(db, 'users/new1'), { ...profile('user'), createdAt: serverTimestamp() }));
});

test('cannot register as admin', async () => {
  const db = env.authenticatedContext('new2').firestore();
  await assertFails(setDoc(doc(db, 'users/new2'), { ...profile('admin'), createdAt: serverTimestamp() }));
});

test('cannot register for someone else', async () => {
  const db = env.authenticatedContext('new3').firestore();
  await assertFails(setDoc(doc(db, 'users/other'), { ...profile('user'), createdAt: serverTimestamp() }));
});

test('cannot promote yourself to admin', async () => {
  await assertFails(updateDoc(doc(as('driver1'), 'users/driver1'), { role: 'admin' }));
});

test('can edit own name and phone', async () => {
  await assertSucceeds(updateDoc(doc(as('driver1'), 'users/driver1'), { name: 'New Name', phone: '018' }));
});

test('driver cannot read other profiles; admin can', async () => {
  await assertFails(getDoc(doc(as('driver1'), 'users/driver2')));
  await assertSucceeds(getDoc(doc(as('admin1'), 'users/driver2')));
});

test('admin can suspend a user; a driver cannot', async () => {
  await assertSucceeds(updateDoc(doc(as('admin1'), 'users/driver1'), { isActive: false }));
  await assertFails(updateDoc(doc(as('driver2'), 'users/driver1'), { isActive: false }));
});

// ── spots ──
test('drivers see approved spots only', async () => {
  const db = as('driver1');
  await assertSucceeds(getDocs(query(collection(db, 'parking_spots'), where('status', '==', 'approved'))));
  await assertFails(getDoc(doc(db, 'parking_spots/spotPending')));
  await assertFails(getDocs(collection(db, 'parking_spots')));
});

test('owner can list own spots; admin can list all', async () => {
  await assertSucceeds(getDocs(query(collection(as('owner1'), 'parking_spots'), where('ownerId', '==', 'owner1'))));
  await assertSucceeds(getDocs(collection(as('admin1'), 'parking_spots')));
});

test('owner creates a pending spot but cannot self-approve', async () => {
  const db = as('owner1');
  const data = spotData('owner1', { status: 'pending', createdAt: serverTimestamp() });
  await assertSucceeds(setDoc(doc(db, 'parking_spots/new'), data));
  await assertFails(setDoc(doc(db, 'parking_spots/new2'), { ...data, status: 'approved' }));
});

test('driver cannot create a spot', async () => {
  const data = spotData('driver1', { status: 'pending', createdAt: serverTimestamp() });
  await assertFails(setDoc(doc(as('driver1'), 'parking_spots/x'), data));
});

test('owner edits price/slots/open but not status', async () => {
  const ref = doc(as('owner1'), 'parking_spots/spotA');
  await assertSucceeds(updateDoc(ref, { pricePerHour: 80, isOpen: false, availableSlots: 5 }));
  await assertFails(updateDoc(ref, { status: 'suspended' }));
  await assertFails(updateDoc(ref, { availableSlots: 11 }));
});

test('another owner cannot edit the spot', async () => {
  await env.withSecurityRulesDisabled(async (c) => setDoc(doc(c.firestore(), 'users/owner2'), profile('owner')));
  await assertFails(updateDoc(doc(as('owner2'), 'parking_spots/spotA'), { pricePerHour: 1 }));
});

test('only admin changes spot status', async () => {
  await assertSucceeds(updateDoc(doc(as('admin1'), 'parking_spots/spotPending'), { status: 'approved' }));
  await assertFails(updateDoc(doc(as('driver1'), 'parking_spots/spotPending'), { status: 'approved' }));
});

// ── bookings ──
test('driver books a spot (booking + payment + slot, atomically)', async () => {
  await assertSucceeds(book(as('driver1')));
});

test('booking with a tampered price is rejected', async () => {
  await assertFails(book(as('driver1'), { totalAmount: 1 }));
});

test('booking with a wrong owner is rejected', async () => {
  await assertFails(book(as('driver1'), { ownerId: 'driver2' }));
});

test('cannot book a pending spot', async () => {
  await assertFails(book(as('driver1'), { spotId: 'spotPending' }));
});

test('cannot take two slots at once', async () => {
  await assertFails(book(as('driver1'), {}, 8));
});

test('cannot book for another user', async () => {
  await assertFails(book(as('driver2'), { userId: 'driver1' }));
});

test('cash booking must be cash_due', async () => {
  await assertFails(book(as('driver1'), { paymentMethod: 'Cash', paymentStatus: 'paid' }));
});

test('booking visibility: driver, owner and admin only', async () => {
  await assertSucceeds(book(as('driver1')));
  await assertSucceeds(getDoc(doc(as('driver1'), 'bookings/b1')));
  await assertSucceeds(getDoc(doc(as('owner1'), 'bookings/b1')));
  await assertSucceeds(getDoc(doc(as('admin1'), 'bookings/b1')));
  await assertFails(getDoc(doc(as('driver2'), 'bookings/b1')));
});

test('driver cancels own booking, but cannot edit other fields', async () => {
  await assertSucceeds(book(as('driver1')));
  const ref = doc(as('driver1'), 'bookings/b1');
  await assertFails(updateDoc(ref, { totalAmount: 0 }));
  await assertSucceeds(updateDoc(ref, { status: 'cancelled' }));
});

test('owner completes a booking; a stranger cannot', async () => {
  await assertSucceeds(book(as('driver1')));
  await assertFails(updateDoc(doc(as('driver2'), 'bookings/b1'), { status: 'completed', paymentStatus: 'paid' }));
  await assertSucceeds(updateDoc(doc(as('owner1'), 'bookings/b1'), { status: 'completed', paymentStatus: 'paid' }));
});

// ── disputes ──
test('driver reports own booking; admin resolves', async () => {
  await assertSucceeds(book(as('driver1')));
  const d = {
    bookingId: 'b1', userId: 'driver1', userName: 'Test', spotName: 'Gulshan Hub',
    message: 'Gate was locked', status: 'open', adminNote: '', createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(as('driver1'), 'disputes/d1'), d));
  await assertFails(setDoc(doc(as('driver2'), 'disputes/d2'), { ...d, userId: 'driver2' }));
  await assertFails(updateDoc(doc(as('driver1'), 'disputes/d1'), { status: 'resolved' }));
  await assertSucceeds(updateDoc(doc(as('admin1'), 'disputes/d1'), { status: 'resolved', adminNote: 'refunded' }));
});

// ── suspended users ──
test('suspended user loses write access', async () => {
  await env.withSecurityRulesDisabled(async (c) =>
    updateDoc(doc(c.firestore(), 'users/driver1'), { isActive: false }));
  await assertFails(book(as('driver1')));
});
