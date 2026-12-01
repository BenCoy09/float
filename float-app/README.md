# Float web app

Two files, no build step:
- `index.html` is the landing page (with a simulated calculator).
- `app.html` is the real app (wallet, live quotes, pay, requests, split bills, receipts, activity).

## 1. Deploy the contracts (from ~/float)
```
export POOL_MANAGER=0x498581ff718922c3f8e6a244956af099b2652b2b
export USDC=0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
export CNGN=0x46C85152bFe9f96829aA94755D9f915F9B10EF5F
export STOCK=0xb20000000000000000000078ee7ce2fE4908108C
export STOCK_POOL=0xf668e21993f0acd7ab00bb1cfbaed0df28a3c8ec
forge script script/DeployLite.s.sol --rpc-url https://mainnet.base.org --account floatdeployer --broadcast
```
Note the FloatLite address and the block number it was deployed in (shown in the broadcast output).

## 2. Configure
In app.html, find `const CFG` and set `float:"0xYourFloatLite"` and `deployBlock:12345678`.

## 3. Host free
Cloudflare Pages or Vercel: create a project and upload this folder. Or `npx vercel` inside it.

## Notes
- Quotes read live pool prices from Base, and work before deploy. Payments switch on once `float` is set.
- Approves only the maximum for each payment, never unlimited.
- One-tap pay: wallets that support EIP-5792 atomic batching (Base Account / Coinbase Smart Wallet) confirm approve and pay once. Other wallets get two prompts, with a dry-run before the second.
- Builder Code: register at base.dev, copy the Encoded String, and paste it into `builderSuffix` in app.html so Base can attribute your activity.
- The batched path cannot dry-run the payment first, because the approval is not yet on chain. The wallet's own simulation covers it.
- Replace the ethers CDN link with a local copy of ethers.umd.min.js if you want zero third-party dependencies.
- Not audited. Keep amounts small.
