// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ISwapAdapter, IB20Pausable} from "./Float.sol";

/// Float Lite: the payer signs each payment. No permissions, no stored policy.
/// Pull maxIn stock -> swap for exactly cngnOut -> deliver -> refund the rest -> receipt.
/// Smart wallets can batch approve(stock, this, maxIn) + pay(...) in one operation.
contract FloatLite is ReentrancyGuard {
    using SafeERC20 for IERC20;

    ISwapAdapter public immutable ADAPTER;
    IERC20 public immutable CNGN;
    uint256 public receiptCount;

    event Paid(
        uint256 indexed id,
        address indexed payer,
        address indexed recipient,
        address stock,
        uint256 stockUsed,
        uint256 cngnOut,
        bytes32 ref
    );

    constructor(ISwapAdapter adapter, IERC20 cngn) {
        ADAPTER = adapter;
        CNGN = cngn;
    }

    /// `maxIn` is the payer's own price limit (quote plus tolerance). `ref` is a free memo (rent, airtime...).
    function pay(address stock, address recipient, uint256 cngnOut, uint256 maxIn, uint256 deadline, bytes32 ref)
        external
        nonReentrant
    {
        require(block.timestamp <= deadline, "expired");
        require(recipient != address(0) && cngnOut > 0 && maxIn > 0, "bad args");
        try IB20Pausable(stock).isPaused() returns (bool paused) {
            require(!paused, "token paused");
        } catch {}

        IERC20 s = IERC20(stock);
        s.safeTransferFrom(msg.sender, address(this), maxIn);
        uint256 before = CNGN.balanceOf(recipient);
        s.forceApprove(address(ADAPTER), maxIn);
        uint256 used = ADAPTER.swapExactOut(stock, address(CNGN), cngnOut, maxIn, recipient);
        s.forceApprove(address(ADAPTER), 0);

        require(used <= maxIn, "over max");
        require(CNGN.balanceOf(recipient) - before >= cngnOut, "short delivery");
        if (maxIn > used) s.safeTransfer(msg.sender, maxIn - used);

        emit Paid(++receiptCount, msg.sender, recipient, stock, used, cngnOut, ref);
    }
}
