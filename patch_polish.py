#!/usr/bin/env python3
"""Polish pass. Run from the repo root:  python3 patch_polish.py
Writes README.md and THREAT_MODEL.md, adds renounceOwner() to the adapter and the deploy script,
and shows the contract link in the app footer. Safe to run twice."""
import os, sys

def read(p):
    return open(p).read() if os.path.exists(p) else None

def patch(path, anchor, add, marker, after=True):
    s = read(path)
    if s is None: print("skip (missing):", path); return
    if marker in s: print("already done:", path); return
    if anchor not in s: print("anchor not found, skipped:", path); return
    s = s.replace(anchor, anchor + add if after else add + anchor, 1)
    open(path, "w").write(s); print("patched:", path)

# 1. adapter: let the deployer give up control after setup
patch("src/StockToCngnAdapter.sol",
      "        aeroPool[stock] = pool;\n    }\n",
      "\n    /// Give up control for good once the stock pools are registered. After this nobody can change them.\n    function renounceOwner() external {\n        require(msg.sender == owner, \"owner\");\n        owner = address(0);\n    }\n",
      "function renounceOwner")
patch("script/DeployLite.s.sol", "        a.setStock(stock, pool);\n", "        a.renounceOwner();\n", "a.renounceOwner")

# 2. app footer: link to the deployed contract (appears once CFG.float is set)
patch("float-app/app.html",
      "const rm=location.hash.match(/^#r=(0x[0-9a-fA-F]{64})$/);",
      "/* contract link */\nif(CFG.float){const ft=document.querySelector(\"footer\"),cp=el(\"p\",\"Contract: \");cp.append(Object.assign(el(\"a\",short(CFG.float)),{href:CFG.explorer+\"/address/\"+CFG.float,target:\"_blank\",rel:\"noopener\"}));ft.prepend(cp)}\n",
      "/* contract link */", after=False)

# 3. keep the old notes, write the new README
if os.path.exists("README.md") and "Float turns tokenized" not in read("README.md"):
    os.makedirs("docs", exist_ok=True)
    if not os.path.exists("docs/permissions-version-notes.md"):
        os.rename("README.md", "docs/permissions-version-notes.md")

README = r'''# Float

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
'''
open("README.md", "w").write(README); print("wrote: README.md")

THREAT = r'''# Threat model

Float moves a user's tokenized stock and swaps it for naira stablecoin. This is what can go wrong and what limits the damage.
It is not audited.

## What Float holds
Nothing between transactions. Everything pulled is spent, delivered or returned in the same transaction.

## Trust assumptions
- **Stock issuer (Coinbase tokenized stocks):** can pause, freeze or restrict transfers. If it does, the payment reverts.
- **cNGN issuer:** can blacklist addresses. The app checks the recipient before sending, and the contract reverts if delivery fails.
- **Uniswap v4 and Aerodrome pools:** prices come from the pools themselves.
- **Adapter owner:** can only register stock and pool pairs, and the contract checks that the pool really holds the stock and USDC. The deployer renounces ownership after setup (`renounceOwner`), so the pairs cannot change afterwards.

## Attacks and limits
| Risk | Limit |
|---|---|
| Price moves or is manipulated during the payment | The payer sets a maximum stock amount. The transaction reverts if the swap needs more, and unused stock is refunded. |
| Recipient gets less than promised | The contract measures the recipient's cNGN balance before and after and reverts on any shortfall. |
| Malicious caller of the adapter | The adapter only pulls tokens from the caller. The callbacks accept calls only from the pool manager or the registered pool. |
| Reentrancy | `FloatLite.pay` is non-reentrant and keeps no balances. |
| Unlimited approvals | The app approves only the maximum for the current payment. |
| Wrong or fake token | The app is wired to one token address. Always check token addresses, never names. |
| Thin cNGN liquidity | Payments are capped at N150,000 in the app. |

## Front end
Static page, no backend, no keys. It reads public RPC data. The wallet library loads from a pinned CDN version (consider a local copy). Connecting a wallet shares only the public address.

## Not covered
Professional audit, MEV and sandwich analysis on mainnet, long-run behaviour of the cNGN pool, legal review of payments in any jurisdiction.
Users must not be US persons. This is not legal or financial advice.

## Testing done
Unit tests with mocks (11 passing), a full mainnet fork run of the payment path, and offline checks of the quote math.
'''
open("THREAT_MODEL.md", "w").write(THREAT); print("wrote: THREAT_MODEL.md")
