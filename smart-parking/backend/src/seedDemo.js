// Demo data only: the lots below are made up for testing and do not exist.
import { colOf, recs } from '../src/store.js';
import { createLots } from '../src/services/lots.js';

export async function seedDemoLots(db, config) {
  const lots = createLots({ db, config });
  const demo = [
    ['Demo Lot - Gulshan 1', 'Near Gulshan 1 circle', 23.7806, 90.4163, 12],
    ['Demo Lot - Banani 11', 'Banani Road 11', 23.7937, 90.4066, 8],
    ['Demo Lot - Dhanmondi 27', 'Dhanmondi Road 27', 23.7561, 90.3742, 10],
    ['Demo Lot - Motijheel', 'Motijheel commercial area', 23.7330, 90.4172, 20],
    ['Demo Lot - Farmgate', 'Farmgate', 23.7561, 90.3872, 6],
    ['Demo Lot - Uttara Sector 7', 'Uttara Sector 7', 23.8759, 90.3795, 15],
  ];
  const have = new Set(recs(await colOf(db)('parking_lots').get()).map((l) => l.name));
  let added = 0;
  for (const [name, address, lat, lng, total_slots] of demo) {
    if (have.has(name)) continue;
    await lots.create({ name, address, lat, lng, total_slots });
    added++;
  }
  return { added, existing: demo.length - added };
}
