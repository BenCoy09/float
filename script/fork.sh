#!/usr/bin/env bash
# Fork test. In another terminal first run: anvil --fork-url https://mainnet.base.org --port 8545
# The key below is Anvil's PUBLIC test key. Fork only. Never put real money in it.
cd "$(dirname "$0")/.."
RPC=${RPC:-http://127.0.0.1:8545}
PK=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
ME=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
PM=0x498581ff718922c3f8e6a244956af099b2652b2b
USDC=0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
CNGN=0x46C85152bFe9f96829aA94755D9f915F9B10EF5F
NVDA=0xb20000000000000000000078ee7ce2fE4908108C
POOL=0xf668e21993f0acd7ab00bb1cfbaed0df28a3c8ec
RECIP=0x00000000000000000000000000000000000B0B01
OUT=50000000000   # 50,000 cNGN, 6 decimals = N50,000
MAXIN=50000000    # 0.5 NVDAc, 8 decimals: the most the payment may pull

ADP=$(forge create src/StockToCngnAdapter.sol:StockToCngnAdapter --rpc-url $RPC --private-key $PK --broadcast --constructor-args $PM $USDC $CNGN | awk '/Deployed to/{print $3}')
echo "adapter  $ADP"
cast send $ADP "setStock(address,address)" $NVDA $POOL --rpc-url $RPC --private-key $PK 2>&1 | grep -E "status|Error|revert"
FL=$(forge create src/FloatLite.sol:FloatLite --rpc-url $RPC --private-key $PK --broadcast --constructor-args $ADP $CNGN | awk '/Deployed to/{print $3}')
echo "floatlite $FL"
cast rpc anvil_impersonateAccount $POOL --rpc-url $RPC >/dev/null
cast rpc anvil_setBalance $POOL 0x56BC75E2D63100000 --rpc-url $RPC >/dev/null
cast send $NVDA "transfer(address,uint256)" $ME 100000000 --from $POOL --unlocked --rpc-url $RPC >/dev/null
cast send $NVDA "approve(address,uint256)" $FL $MAXIN --rpc-url $RPC --private-key $PK >/dev/null
DL=$(( $(date +%s) + 86400 ))
REF=$(cast format-bytes32-string rent)
echo "--- simulated call with trace (shows where it reverts, if it does) ---"
cast call $FL "pay(address,address,uint256,uint256,uint256,bytes32)" $NVDA $RECIP $OUT $MAXIN $DL $REF --from $ME --trace --rpc-url $RPC 2>&1 | tail -45
echo "--- real send ---"
cast send $FL "pay(address,address,uint256,uint256,uint256,bytes32)" $NVDA $RECIP $OUT $MAXIN $DL $REF --rpc-url $RPC --private-key $PK 2>&1 | grep -E "status|Error|revert"
echo "recipient cNGN (want $OUT): $(cast call $CNGN 'balanceOf(address)(uint256)' $RECIP --rpc-url $RPC)"
echo "my NVDAc (started 100000000): $(cast call $NVDA 'balanceOf(address)(uint256)' $ME --rpc-url $RPC)"
