# Threat model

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
