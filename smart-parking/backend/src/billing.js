// Billing rule: rate per block, always rounded UP to the next block, minimum one block.
//   1-30 min = 20, 31-60 = 40, 61-90 = 60 ...  (30:00 exactly is still one block, 30:01 is two)
export function billBlocks(seconds, blockMinutes = 30) {
  const s = Math.max(0, Math.floor(seconds));
  return Math.max(1, Math.ceil(s / (blockMinutes * 60)));
}

export function billAmount(seconds, ratePerBlock = 20, blockMinutes = 30) {
  return billBlocks(seconds, blockMinutes) * ratePerBlock;
}
