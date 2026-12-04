<p align="center"><img src="docs/banner.png" alt="Float" width="100%"></p>

<p align="center"><b>Pay an exact naira amount straight from your tokenized stocks on Base.</b><br>One transaction. Non-custodial. No token.</p>

<p align="center">
  <img alt="tests" src="https://img.shields.io/badge/tests-11%20passing-0f7b55">
  <img alt="built on Base" src="https://img.shields.io/badge/built%20on-Base-0052FF">
  <img alt="foundry" src="https://img.shields.io/badge/tested%20with-Foundry-f5b400">
  <img alt="track" src="https://img.shields.io/badge/Stocks%20Maxxing-Programmable%20Stock%20Markets-0b1f3a">
</p>

<p align="center">
  <a href="https://float-one-tau.vercel.app"><b>Live app</b></a> |
  <a href="#proof">Proof</a> |
  <a href="THREAT_MODEL.md">Threat model</a> |
  <a href="DEVLOG.md">Devlog</a>
</p>

---

## The problem

Someone in Nigeria holds tokenized stocks because the naira keeps losing value. Rent, school fees and suppliers are still due in naira.

| Today | With Float |
|---|---|
| Sell the stock | Type the naira amount |
| Swap to a stablecoin | One transaction does the rest |
| Off-ramp and guess the rate | The recipient gets the exact amount |
| Usually sell more than you need | Only what is needed is sold, the rest comes back |

## What happens in one transaction

```mermaid
sequenceDiagram
  participant U as Payer wallet
  participant F as FloatLite
  participant A as Adapter
  participant V as Uniswap v4 (cNGN/USDC)
  participant P as Aerodrome pool (stock/USDC)
  U->>F: pay(stock, recipient, naira amount, max stock)
  F->>A: swapExactOut
  A->>V: buy the exact cNGN for the recipient (USDC owed)
  A->>P: sell stock for exactly that USDC
  A->>V: settle the USDC
  A-->>F: unused stock
  F-->>U: refund and receipt
```

If the price moves past your limit, the transaction reverts and nothing is sold.

## Proof

<p align="center"><img src="docs/proof.png" alt="N50,000 paid from about 0.2354 NVDAc on a Base fork" width="85%"></p>

| What | Result |
|---|---|
| Unit tests | 11 passing (`forge test`) |
| Full path on a Base mainnet fork | N50,000 paid in one transaction |
| Stock sold | about 0.2354 NVDAc of a 0.5 maximum, the rest returned |
| Gas on the fork | about 534K |
| Route liquidity when tested | NVDAc/USDC about $1.9M, cNGN/USDC about $81K |

Mainnet payments and receipts: see the Activity tab in the app and the [devlog](DEVLOG.md).

## The app

<p align="center"><img src="docs/landing.png" alt="Float landing page and simulator" width="90%"></p>

| Feature | What it does |
|---|---|
| Live quotes | Reads pool prices straight from Base, no backend |
| Payment requests | Share a link with an amount, the payer opens it and pays |
| Split a bill | One total, several links, a progress bar that fills as people pay |
| Weekend guard | US markets close while these tokens keep trading, so the price limit widens and the app says why |
| Receipts | A page per payment that reads from Base and is checked against the Float contract |
| Activity feed | Public counts of payments, wallets and naira paid |
| One-tap pay | Approve and pay in one confirmation in wallets that support batched calls |

<details>
<summary><b>Under the hood</b></summary>

| Contract | Role |
|---|---|
| `src/FloatLite.sol` | Entry point. Pulls stock, calls the adapter, checks delivery, refunds, emits the receipt. |
| `src/StockToCngnAdapter.sol` | Exact-output route: stock to USDC (Aerodrome pool) to cNGN (Uniswap v4). |
| `src/Float.sol` | Earlier spend-permission design, kept for recurring payments later. |

Safety properties: the payer sets a maximum stock amount, the contract measures what the recipient actually received and reverts on any shortfall, unused stock is refunded, approvals are limited to the current payment, and the adapter owner renounces control after registering the stock pool. Details in the [threat model](THREAT_MODEL.md).

</details>

## Run it

```bash
git clone --recurse-submodules https://github.com/BenCoy09/float
cd float
forge test -vv
node model/check.js
```

Fork test: run `anvil --fork-url https://mainnet.base.org --port 8545` in one terminal, then `bash script/fork.sh` in another.

## Honest limits

- Not audited. Use small amounts.
- Only NVDAc is wired up. Each stock needs its own pool registered.
- The cNGN pool is thin, so payments are capped at N150,000 in the app.
- Stock and cNGN issuers can freeze or blacklist addresses, and Float cannot override that.
- Tokenized stocks are not for US persons. The app asks users to confirm eligibility.

## Roadmap

Recurring payments with spend permissions, gas sponsorship, more stocks, a Base Mini App.

<p align="center"><sub>Built in Nigeria for Base's Stocks Maxxing Season.</sub></p>
