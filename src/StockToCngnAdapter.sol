// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ISwapAdapter} from "./Float.sol";

/// Minimal ABI slices. Currency is `type Currency is address` in v4, ABI-identical to `address`.
interface IPoolManagerLite {
    struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }
    struct SwapParams { bool zeroForOne; int256 amountSpecified; uint160 sqrtPriceLimitX96; }
    function unlock(bytes calldata data) external returns (bytes memory);
    function swap(PoolKey memory key, SwapParams memory params, bytes calldata hookData) external returns (int256);
    function take(address currency, address to, uint256 amount) external;
    function sync(address currency) external;
    function settle() external payable returns (uint256);
}

/// Aerodrome Slipstream CL pool (Uniswap V3 style). We call the pool directly, so no router has to match its factory.
interface IClPool {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function swap(address recipient, bool zeroForOne, int256 amountSpecified, uint160 sqrtPriceLimitX96, bytes calldata data)
        external
        returns (int256 amount0, int256 amount1);
}

/// Stock -> USDC (Aerodrome Slipstream pool, direct) -> cNGN (Uniswap v4 cNGN/USDC 0.15%), exact output, one tx.
/// Inside the v4 unlock: swap for exactly `out` cNGN, take it to the recipient, buy the USDC owed with the stock,
/// then settle. Unused stock goes back to the caller. Fork-tested piece by piece; see README.
contract StockToCngnAdapter is ISwapAdapter {
    using SafeERC20 for IERC20;

    uint160 private constant MAX_SQRT_MINUS_1 = 1461446703485210103287273052203988822378723970341;
    uint160 private constant MIN_SQRT_PLUS_1 = 4295128740;
    uint24 public constant V4_FEE = 1500;
    int24 public constant V4_TICK_SPACING = 30;

    address public immutable POOL_MANAGER;
    address public immutable USDC;
    address public immutable CNGN;
    address public owner;
    mapping(address stock => address pool) public aeroPool; // stock/USDC Slipstream pool

    constructor(address poolManager, address usdc, address cngn) {
        POOL_MANAGER = poolManager; USDC = usdc; CNGN = cngn; owner = msg.sender;
    }

    function setStock(address stock, address pool) external {
        require(msg.sender == owner, "owner");
        address t0 = IClPool(pool).token0();
        address t1 = IClPool(pool).token1();
        require((t0 == stock && t1 == USDC) || (t0 == USDC && t1 == stock), "pool mismatch");
        aeroPool[stock] = pool;
    }

    /// Give up control for good once the stock pools are registered. After this nobody can change them.
    function renounceOwner() external {
        require(msg.sender == owner, "owner");
        owner = address(0);
    }

    struct Ctx { address stock; uint256 out; uint256 maxIn; address to; }

    function swapExactOut(address tokenIn, address tokenOut, uint256 amountOut, uint256 maxIn, address to)
        external
        returns (uint256 amountIn)
    {
        require(tokenOut == CNGN, "cNGN only");
        require(aeroPool[tokenIn] != address(0), "stock unsupported");
        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), maxIn);
        bytes memory r = IPoolManagerLite(POOL_MANAGER).unlock(abi.encode(Ctx(tokenIn, amountOut, maxIn, to)));
        amountIn = abi.decode(r, (uint256));
        uint256 left = maxIn - amountIn;
        if (left > 0) IERC20(tokenIn).safeTransfer(msg.sender, left);
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        require(msg.sender == POOL_MANAGER, "not pool manager");
        Ctx memory c = abi.decode(data, (Ctx));
        uint256 usdcOwed = _buyCngn(c); // 1) exact-out cNGN to the recipient, USDC debt recorded
        uint256 used = _payUsdc(c, usdcOwed); // 2) buy that USDC with the stock
        _settle(usdcOwed); // 3) pay the debt
        return abi.encode(used);
    }

    /// v4 exact-out: cNGN (currency0) out, USDC (currency1) in. zeroForOne=false, positive amount = exact output.
    function _buyCngn(Ctx memory c) private returns (uint256 usdcOwed) {
        IPoolManagerLite pm = IPoolManagerLite(POOL_MANAGER);
        int256 d = pm.swap(
            IPoolManagerLite.PoolKey(CNGN, USDC, V4_FEE, V4_TICK_SPACING, address(0)),
            IPoolManagerLite.SwapParams(false, int256(c.out), MAX_SQRT_MINUS_1),
            ""
        );
        int128 a0 = int128(d >> 128);
        int128 a1 = int128(d);
        require(a0 > 0 && a1 < 0, "bad delta");
        require(uint256(uint128(a0)) >= c.out, "short");
        usdcOwed = uint256(uint128(-a1));
        pm.take(CNGN, c.to, uint256(uint128(a0)));
    }

    /// Buy exactly usdcOwed USDC from the stock/USDC pool; the pool calls back for the stock payment.
    function _payUsdc(Ctx memory c, uint256 usdcOwed) private returns (uint256 used) {
        bool stockIsToken0 = c.stock < USDC;
        (int256 p0, int256 p1) = IClPool(aeroPool[c.stock]).swap(
            address(this),
            stockIsToken0, // paying token0 means zeroForOne
            -int256(usdcOwed), // negative = exact output
            stockIsToken0 ? MIN_SQRT_PLUS_1 : MAX_SQRT_MINUS_1,
            abi.encode(c.stock)
        );
        used = stockIsToken0 ? uint256(p0) : uint256(p1);
        require(used <= c.maxIn, "over max");
    }

    function _settle(uint256 usdcOwed) private {
        IPoolManagerLite pm = IPoolManagerLite(POOL_MANAGER);
        pm.sync(USDC);
        IERC20(USDC).safeTransfer(POOL_MANAGER, usdcOwed);
        pm.settle();
    }

    /// Slipstream pools call this to collect the stock owed for the swap.
    function uniswapV3SwapCallback(int256 amount0Delta, int256 amount1Delta, bytes calldata data) external {
        address stock = abi.decode(data, (address));
        require(msg.sender == aeroPool[stock], "bad pool");
        uint256 owed = amount0Delta > 0 ? uint256(amount0Delta) : uint256(amount1Delta);
        IERC20(stock).safeTransfer(msg.sender, owed);
    }
}
