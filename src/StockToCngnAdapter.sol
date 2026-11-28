// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ISwapAdapter} from "./Float.sol";

/// Minimal ABI-compatible slices of Uniswap v4 PoolManager and Aerodrome Slipstream SwapRouter.
/// Currency is `type Currency is address` in v4, which is ABI-identical to `address`.
interface IPoolManagerLite {
    struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }
    struct SwapParams { bool zeroForOne; int256 amountSpecified; uint160 sqrtPriceLimitX96; }
    function unlock(bytes calldata data) external returns (bytes memory);
    function swap(PoolKey memory key, SwapParams memory params, bytes calldata hookData) external returns (int256);
    function take(address currency, address to, uint256 amount) external;
    function sync(address currency) external;
    function settle() external payable returns (uint256);
}

interface IAeroRouter {
    struct ExactOutputSingleParams {
        address tokenIn; address tokenOut; int24 tickSpacing; address recipient;
        uint256 deadline; uint256 amountOut; uint256 amountInMaximum; uint160 sqrtPriceLimitX96;
    }
    function exactOutputSingle(ExactOutputSingleParams calldata p) external payable returns (uint256 amountIn);
}

/// Stock -> USDC (Aerodrome Slipstream) -> cNGN (Uniswap v4 cNGN/USDC 0.15%), exact output, one transaction.
/// Inside the v4 unlock: swap for exactly `out` cNGN, take it to the recipient, buy the USDC owed with
/// the stock, then settle. Unused stock goes back to the caller. UNTESTED: run the fork test first.
contract StockToCngnAdapter is ISwapAdapter {
    using SafeERC20 for IERC20;

    uint160 private constant MAX_SQRT_PRICE_MINUS_1 = 1461446703485210103287273052203988822378723970341;
    uint24 public constant V4_FEE = 1500;
    int24 public constant V4_TICK_SPACING = 30;

    address public immutable POOL_MANAGER;
    address public immutable AERO_ROUTER;
    address public immutable USDC;
    address public immutable CNGN;
    address public owner;
    mapping(address stock => int24) public aeroTickSpacing; // NVDAc/USDC pool uses 10

    constructor(address poolManager, address aeroRouter, address usdc, address cngn) {
        POOL_MANAGER = poolManager; AERO_ROUTER = aeroRouter; USDC = usdc; CNGN = cngn; owner = msg.sender;
    }

    function setStock(address stock, int24 tickSpacing) external {
        require(msg.sender == owner, "owner");
        aeroTickSpacing[stock] = tickSpacing;
    }

    function swapExactOut(address tokenIn, address tokenOut, uint256 amountOut, uint256 maxIn, address to)
        external
        returns (uint256 amountIn)
    {
        require(tokenOut == CNGN, "cNGN only");
        int24 ts = aeroTickSpacing[tokenIn];
        require(ts != 0, "stock unsupported");
        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), maxIn);
        bytes memory r = IPoolManagerLite(POOL_MANAGER).unlock(abi.encode(tokenIn, ts, amountOut, maxIn, to));
        amountIn = abi.decode(r, (uint256));
        uint256 left = maxIn - amountIn;
        if (left > 0) IERC20(tokenIn).safeTransfer(msg.sender, left);
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        require(msg.sender == POOL_MANAGER, "not pool manager");
        (address stock, int24 ts, uint256 out, uint256 maxIn, address to) =
            abi.decode(data, (address, int24, uint256, uint256, address));
        IPoolManagerLite pm = IPoolManagerLite(POOL_MANAGER);

        // 1) exact-out cNGN (currency0) paying USDC (currency1): zeroForOne = false, positive amount = exact output
        int256 d = pm.swap(
            IPoolManagerLite.PoolKey(CNGN, USDC, V4_FEE, V4_TICK_SPACING, address(0)),
            IPoolManagerLite.SwapParams(false, int256(out), MAX_SQRT_PRICE_MINUS_1),
            ""
        );
        int128 a0 = int128(d >> 128);
        int128 a1 = int128(d);
        require(a0 > 0 && a1 < 0, "bad delta");
        require(uint256(uint128(a0)) >= out, "short");
        uint256 usdcOwed = uint256(uint128(-a1));
        pm.take(CNGN, to, uint256(uint128(a0)));

        // 2) buy exactly the USDC owed with the stock
        IERC20(stock).forceApprove(AERO_ROUTER, maxIn);
        uint256 used = IAeroRouter(AERO_ROUTER).exactOutputSingle(
            IAeroRouter.ExactOutputSingleParams(stock, USDC, ts, address(this), block.timestamp, usdcOwed, maxIn, 0)
        );
        IERC20(stock).forceApprove(AERO_ROUTER, 0);

        // 3) settle the USDC debt
        pm.sync(USDC);
        IERC20(USDC).safeTransfer(POOL_MANAGER, usdcOwed);
        pm.settle();
        return abi.encode(used);
    }
}
