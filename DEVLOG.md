# Float devlog

## 2026-12-04
- Hosted the landing page and app on Vercel.
- Fixed wallet connect: clear message and deep links when no wallet is found, and the Base network is added automatically.
- Added the threat model and a design pass on the README.
- Adapter owner can now renounce control after registering the stock pool.

## Early December
- Live quote check on a phone: N5,000 showed about 0.02295 NVDAc (about $3.46), matching the offline estimate.
- Added split bills, payment requests, a weekend price guard, receipt pages, one-tap pay and a Builder Code hook.

## 2026-11-28
- Entered Stocks Maxxing, Programmable Stock Markets track. Idea: pay an exact naira amount (cNGN) from tokenized stocks.
- Checked the route: NVDAc/USDC on Aerodrome about $1.9M liquidity, cNGN/USDC on Uniswap v4 about $81K.
- Fork test 1 failed: the Aerodrome router computed a pool address from a different factory. Fix: call the pool directly.
- Fork test 2 passed: N50,000 paid in one transaction from about 0.2354 NVDAc, unused stock returned.
- Repo made public.
