// Offline reference model of Float's pre-commit math. Run: node model/check.js
const assert = require("assert");
const E18 = 10n ** 18n;
const ceilMaxIn = (out, rate) => (out * rate + E18 - 1n) / E18;
const mk = (cap, per, period) => ({ cap, per, period, windowStart: 0n, spent: 0n });
function pay(pol, now, out) {
  if (out <= 0n) throw new Error("zero amount");
  if (out > pol.per) throw new Error("per-payment cap");
  if (now >= pol.windowStart + pol.period) { pol.windowStart = now; pol.spent = 0n; }
  if (pol.spent + out > pol.cap) throw new Error("period cap");
  pol.spent += out;
}
const RATE = 1050000000n * E18, OUT = 50_000n * 10n ** 6n;
assert.strictEqual(ceilMaxIn(OUT, RATE), 52_500n * 10n ** 15n);          // 52.5 stock pulled at most
assert.strictEqual(ceilMaxIn(1n, 1n), 1n);                                 // rounds up, never to zero
assert.strictEqual(ceilMaxIn(3n, E18 / 2n), 2n);                           // 1.5 -> 2
const pol = mk(100_000n * 10n ** 6n, 60_000n * 10n ** 6n, 604800n);
pay(pol, 1000n, 60_000n * 10n ** 6n); pay(pol, 1001n, 40_000n * 10n ** 6n);
assert.throws(() => pay(pol, 1002n, 1n), /period cap/);
assert.throws(() => pay(pol, 1002n, 60_001n * 10n ** 6n), /per-payment cap/);
pay(pol, 1000n + 604800n, 60_000n * 10n ** 6n);                            // window resets
// rate staleness: stock halves, adapter needs 2x maxIn, so the swap must fail
const needed = OUT * 2_000_000_000n, maxIn = ceilMaxIn(OUT, RATE);
assert.ok(needed > maxIn, "stale rate must block, not overpay");
console.log("model checks passed");
