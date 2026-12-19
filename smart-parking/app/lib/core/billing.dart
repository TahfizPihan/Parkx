/// Same rule as the server: rate per block, rounded UP to the next block, minimum one block.
/// 1-30 min = 20, 31-60 = 40, 61-90 = 60 (the server is the source of truth; this drives the live display).
int billBlocks(int seconds, {int blockMinutes = 30}) {
  final s = seconds < 0 ? 0 : seconds;
  final size = blockMinutes * 60;
  final blocks = (s + size - 1) ~/ size;
  return blocks < 1 ? 1 : blocks;
}

int billAmount(int seconds, {int ratePerBlock = 20, int blockMinutes = 30}) =>
    billBlocks(seconds, blockMinutes: blockMinutes) * ratePerBlock;
