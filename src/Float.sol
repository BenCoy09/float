// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// Mirrors coinbase/spend-permissions. VERIFY against the deployed ABI before mainnet.
struct SpendPermission {
    address account;
    address spender;
    address token;
    uint160 allowance;
    uint48 period;
    uint48 start;
    uint48 end;
    uint256 salt;
    bytes extraData;
}

interface ISpendPermissionManager {
    /// Assumed v1 shape: pulls `value` of p.token from p.account to msg.sender.
    function spend(SpendPermission calldata p, uint160 value) external;
}

interface ISwapAdapter {
    /// Pull up to maxIn of tokenIn from msg.sender, send exactly amountOut of tokenOut to `to`.
    function swapExactOut(address tokenIn, address tokenOut, uint256 amountOut, uint256 maxIn, address to)
        external
        returns (uint256 amountIn);
}

/// ASSUMED B20 surface. VERIFY against docs.base.org B20 spec.
interface IB20Pausable {
    function isPaused() external view returns (bool);
}

/// Tolerant pause probe. B20 tokens are precompiles whose pause interface may differ from my assumption,
/// so a missing or odd response never blocks a payment. Only a clear `true` does.
function assertNotPaused(address token) view {
    (bool ok, bytes memory ret) = token.staticcall(abi.encodeWithSelector(IB20Pausable.isPaused.selector));
    if (ok && ret.length == 32 && abi.decode(ret, (bool))) revert("token paused");
}

/// Float: pay an exact cNGN (naira) amount from a tokenized stock, non-custodially.
/// The account owner sets the policy on-chain; the spend permission only bounds the pull.
contract Float is ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Policy {
        uint128 maxRate; // max stock base units per cNGN base unit, scaled 1e18
        uint128 periodCap; // max cNGN base units payable per period
        uint128 maxPerPayment; // max cNGN base units in a single payment
        uint48 period; // seconds
        bool set;
    }

    struct Usage {
        uint48 windowStart;
        uint128 spent;
    }

    ISpendPermissionManager public immutable MANAGER;
    ISwapAdapter public immutable ADAPTER;
    IERC20 public immutable CNGN;

    mapping(address account => mapping(address stock => Policy)) public policies;
    mapping(address account => mapping(address stock => Usage)) public usage;
    mapping(address account => mapping(address recipient => bool)) public allowedPayee;
    uint256 public receiptCount;

    event PolicySet(
        address indexed account,
        address indexed stock,
        uint128 maxRate,
        uint128 periodCap,
        uint128 maxPerPayment,
        uint48 period
    );
    event PayeeSet(address indexed account, address indexed recipient, bool allowed);
    event Paid(
        uint256 indexed id,
        address indexed account,
        address indexed recipient,
        address stock,
        uint256 stockUsed,
        uint256 cngnOut
    );

    constructor(ISpendPermissionManager manager, ISwapAdapter adapter, IERC20 cngn) {
        MANAGER = manager;
        ADAPTER = adapter;
        CNGN = cngn;
    }

    /// Called by the account itself (smart wallet) to set its own limits.
    function setPolicy(address stock, uint128 maxRate, uint128 periodCap, uint128 maxPerPayment, uint48 period)
        external
    {
        require(period > 0 && maxRate > 0 && periodCap > 0, "bad policy");
        require(maxPerPayment > 0 && maxPerPayment <= periodCap, "bad per-payment cap");
        policies[msg.sender][stock] = Policy(maxRate, periodCap, maxPerPayment, period, true);
        emit PolicySet(msg.sender, stock, maxRate, periodCap, maxPerPayment, period);
    }

    function setPayee(address recipient, bool allowed) external {
        allowedPayee[msg.sender][recipient] = allowed;
        emit PayeeSet(msg.sender, recipient, allowed);
    }

    /// Read-only quote for UIs: worst-case stock pulled and naira still payable this period.
    function previewPay(address account, address stock, uint256 cngnOut)
        external
        view
        returns (uint256 maxIn, uint256 remainingCap)
    {
        Policy memory pol = policies[account][stock];
        Usage memory u = usage[account][stock];
        uint256 spent = block.timestamp >= uint256(u.windowStart) + pol.period ? 0 : u.spent;
        remainingCap = pol.periodCap > spent ? pol.periodCap - spent : 0;
        maxIn = (cngnOut * pol.maxRate + 1e18 - 1) / 1e18;
    }

    /// Anyone may trigger; safety comes from the account's allowlist, rate and cap.
    function pay(SpendPermission calldata p, address recipient, uint256 cngnOut, uint256 deadline)
        external
        nonReentrant
    {
        // ---- pre-commit checks: revert before anything moves ----
        require(block.timestamp <= deadline, "expired");
        require(p.spender == address(this), "bad spender");
        Policy memory pol = policies[p.account][p.token];
        require(pol.set, "no policy");
        require(allowedPayee[p.account][recipient], "payee not allowed");
        require(cngnOut > 0, "zero amount");
        require(cngnOut <= pol.maxPerPayment, "per-payment cap");
        assertNotPaused(p.token);

        Usage memory u = usage[p.account][p.token];
        if (block.timestamp >= uint256(u.windowStart) + pol.period) {
            u.windowStart = uint48(block.timestamp);
            u.spent = 0;
        }
        require(uint256(u.spent) + cngnOut <= pol.periodCap, "period cap");
        u.spent += uint128(cngnOut);
        usage[p.account][p.token] = u;

        uint256 maxIn = (cngnOut * pol.maxRate + 1e18 - 1) / 1e18; // round up
        require(maxIn > 0 && maxIn <= type(uint160).max, "bad maxIn");

        // ---- atomic pull -> swap -> pay -> refund ----
        MANAGER.spend(p, uint160(maxIn));

        IERC20 stock = IERC20(p.token);
        uint256 before = CNGN.balanceOf(recipient);
        stock.forceApprove(address(ADAPTER), maxIn);
        uint256 used = ADAPTER.swapExactOut(p.token, address(CNGN), cngnOut, maxIn, recipient);
        stock.forceApprove(address(ADAPTER), 0);

        require(used <= maxIn, "over max");
        require(CNGN.balanceOf(recipient) - before >= cngnOut, "short delivery");

        uint256 refund = maxIn - used;
        if (refund > 0) stock.safeTransfer(p.account, refund);

        emit Paid(++receiptCount, p.account, recipient, p.token, used, cngnOut);
    }
}
