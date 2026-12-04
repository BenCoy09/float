# Float

**Pay an exact naira amount straight from your tokenized stocks on Base.**

Built for Base's Stocks Maxxing Season, Programmable Stock Markets track.
Live app: https://float-one-tau.vercel.app

## The problem
Someone in Nigeria holds tokenized stocks because the naira keeps losing value. Rent, school fees and suppliers are still due in naira.
Today that means selling, swapping, off-ramping and guessing the exchange rate, usually selling more than needed.

## What Float does
You type the naira amount. One transaction:
1. pulls up to a maximum amount of your stock (your price limit),
2. buys exactly the naira amount in cNGN (a naira stablecoin) for the recipient,
3. pays for it by selling just enough stock,
4. returns every unused token to you and logs a receipt.

It is non-custodial. Float holds nothing between transactions and has no token.

```mermaid
sequenceDiagram
  participant U as Payer wallet
  participant F as FloatLite
  participant A as Adapter
  participant V as Uniswap v4 (cNGN/USDC)
  participant P as Aerodrome pool (stock/USDC)
  U->>F: pay(stock, recipient, naira amount, max stock)
  F->>A: swapExactOut
  A->>V: buy exact cNGN for the recipient (USDC owed)
  A->>P: sell stock for exactly that USDC
  A->>V: settle the USDC
  A-->>F: unused stock
  F-->>U: refund and receipt
```

## What is in the app
- Live quotes read from onchain pool prices, no backend.
- Payment requests: share a link with an amount, the payer opens it and pays.
- Split a bill: one total, several links, a progress bar that fills as people pay.
- Weekend guard: US markets close while these tokens keep trading, so the price limit widens and the app says why.
- Receipt pages that read straight from Base, checked against the Float contract.
- Public activity feed with payment, wallet and total counts.
- One-tap approve and pay in wallets that support batched calls, and a Builder Code hook for attribution.

## Proof so far
- 11 unit tests pass (`forge test`).
- Full path tested on a Base mainnet fork: N50,000 paid in one transaction from about 0.2354 NVDAc, with the unused 0.2646 NVDAc returned. Gas about 534K.
- Route liquidity at the time of testing: NVDAc/USDC on Aerodrome about $1.9M, cNGN/USDC on Uniswap v4 about $81K.
- Mainnet deployment and real payments: see the Activity tab in the app and the devlog for dated entries.

## Contracts
| Contract | Role |
|---|---|
| `src/FloatLite.sol` | Entry point. Pulls stock, calls the adapter, checks delivery, refunds, emits the receipt. |
| `src/StockToCngnAdapter.sol` | Exact-output route: stock to USDC (Aerodrome pool) to cNGN (Uniswap v4). |
| `src/Float.sol` | Earlier spend-permission design, kept for recurring payments later. |

Addresses are listed here after deployment: FloatLite (pending), Adapter (pending).

## Run it
```
git clone --recurse-submodules https://github.com/BenCoy09/float
cd float && forge test -vv && node model/check.js
```
Fork test (needs Foundry): run `anvil --fork-url https://mainnet.base.org --port 8545`, then `bash script/fork.sh`.

## Honest limits
- Not audited. Use small amounts.
- Only NVDAc is wired up. Each stock needs its own pool registered.
- The cNGN pool is thin, so payments are capped at N150,000 in the app.
- Stock and cNGN issuers can freeze or blacklist addresses, and Float cannot override that.
- Tokenized stocks are not for US persons. The app asks users to confirm eligibility.
See `THREAT_MODEL.md`.

## Roadmap
Recurring payments with spend permissions, gas sponsorship, more stocks, a Base Mini App.

## Devlog
See `DEVLOG.md`.
