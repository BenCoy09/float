# Float

**Plan: build `FloatLite` first** (src/FloatLite.sol, the payer signs each payment). `Float.sol` (spend permissions + stored policy) is the stretch goal for recurring payments.

Pay an exact naira (cNGN) amount straight from a tokenized stock on Base. Non-custodial, no token.

## How it works
1. The account owner calls `setPolicy` (max rate, period cap and per-payment cap in cNGN, period) and `setPayee` on `Float`.
2. The owner signs a Coinbase Spend Permission whose `spender` is the `Float` contract.
3. Anyone can call `pay(permission, recipient, cngnOut, deadline)`. In one transaction it checks the policy,
   pulls up to `maxIn` stock, swaps exactly `cngnOut` cNGN to the recipient, refunds the unused stock, and emits `Paid`.

## Pre-commit checks (revert before funds move)
deadline, spender, policy exists, payee allowlisted, token not paused, per-payment cap and period cap in naira, max rate (stock per naira). `previewPay` gives UIs the worst-case pull and remaining cap.
Post-swap: stock used <= maxIn, recipient balance rose by >= cngnOut.

## Status
- Ran: `node model/check.js` (offline model of the cap/rate math) passes.
- NOT run: `forge build` / `forge test` / deploy. Written without network access, so treat the Solidity as a first draft.

## Setup
```
git init && forge install OpenZeppelin/openzeppelin-contracts foundry-rs/forge-std
forge test -vv
node model/check.js
```

## Kill tests (do first, on an anvil fork of Base)
1. Does `SpendPermissionManager` (0xf85210B21cC50302F477BA56686d2019dC9b67Ad per CDP docs) pull a B20 stock from a Base Account?
2. Confirm the `spend` ABI (recipient vs msg.sender) against the deployed contract.
3. Confirm the B20 pause/policy interface; `IB20Pausable` is an assumption.
4. Find a real stock -> USDC -> cNGN route with depth at $5-$50, then write the `ISwapAdapter` for it.
5. Check B20 multiplier handling so `maxRate` and balances reflect shares correctly.
6. Check Nigeria eligibility for Coinbase tokenized stocks.

## Still to build
Swap adapter (after test 4), front end (Base Account SDK), Builder Code on every tx, threat model.

## Known limits
- The permission allowance is consumed by `maxIn`, not by the amount actually used (the rest is refunded).
- `maxRate` goes stale as price moves, so the UI must prompt a refresh.
- Anyone can trigger a payment, but only to payees the account allowlisted and within its caps.
- Block US users in the front end (contest rules).
