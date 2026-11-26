// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Float, SpendPermission, ISpendPermissionManager, ISwapAdapter} from "../src/Float.sol";

contract MockToken is ERC20 {
    constructor(string memory n) ERC20(n, n) {}
    function mint(address to, uint256 a) external { _mint(to, a); }
}

// Real B20 tokens are precompiles that forge's EVM lacks, so unit tests use mocks.
// Integration is covered by the anvil fork script.
contract MockManager {
    function spend(SpendPermission calldata p, uint160 v) external {
        IERC20(p.token).transferFrom(p.account, msg.sender, v);
    }
}

contract MockAdapter {
    uint256 public stockPerCngnUnit = 1e9; // 1 stock (1e18) = 1000 cNGN (1e6 decimals)
    function setPrice(uint256 p) external { stockPerCngnUnit = p; }
    function swapExactOut(address tIn, address tOut, uint256 out, uint256, address to) external returns (uint256 used) {
        used = out * stockPerCngnUnit;
        IERC20(tIn).transferFrom(msg.sender, address(this), used);
        MockToken(tOut).mint(to, out);
    }
}

contract FloatTest is Test {
    MockToken stock; MockToken cngn; MockManager mgr; MockAdapter adp; Float f;
    address alice = address(0xA11CE);
    address landlord = address(0xB0B);
    uint128 constant RATE = 1.05e27; // 5% tolerance over mock price

    function setUp() public {
        stock = new MockToken("NVDAc"); cngn = new MockToken("cNGN");
        mgr = new MockManager(); adp = new MockAdapter();
        f = new Float(ISpendPermissionManager(address(mgr)), ISwapAdapter(address(adp)), IERC20(address(cngn)));
        stock.mint(alice, 1000e18);
        vm.startPrank(alice);
        stock.approve(address(mgr), type(uint256).max);
        f.setPolicy(address(stock), RATE, 100_000e6, 60_000e6, 7 days);
        f.setPayee(landlord, true);
        vm.stopPrank();
    }

    function _perm() internal view returns (SpendPermission memory p) {
        p = SpendPermission(alice, address(f), address(stock), type(uint160).max, 7 days, 0, type(uint48).max, 0, "");
    }

    function test_pays_exact_and_refunds() public {
        f.pay(_perm(), landlord, 50_000e6, block.timestamp + 1);
        assertEq(cngn.balanceOf(landlord), 50_000e6);
        assertEq(stock.balanceOf(alice), 1000e18 - 50e18); // only 50 stock sold, rest refunded
        assertEq(stock.balanceOf(address(f)), 0);
    }

    function test_reverts_over_period_cap() public {
        f.pay(_perm(), landlord, 60_000e6, block.timestamp + 1);
        vm.expectRevert("period cap");
        f.pay(_perm(), landlord, 50_000e6, block.timestamp + 1);
    }

    function test_reverts_over_per_payment_cap() public {
        vm.expectRevert("per-payment cap");
        f.pay(_perm(), landlord, 60_001e6, block.timestamp + 1);
    }

    function test_preview_matches_pay() public {
        (uint256 maxIn, uint256 rem) = f.previewPay(alice, address(stock), 50_000e6);
        assertEq(maxIn, 52.5e18);
        assertEq(rem, 100_000e6);
    }

    function test_cap_resets_next_window() public {
        f.pay(_perm(), landlord, 60_000e6, block.timestamp + 1);
        f.pay(_perm(), landlord, 40_000e6, block.timestamp + 1);
        vm.warp(block.timestamp + 7 days);
        f.pay(_perm(), landlord, 60_000e6, block.timestamp + 1);
    }

    function test_reverts_unlisted_payee() public {
        vm.expectRevert("payee not allowed");
        f.pay(_perm(), address(0xBAD), 1_000e6, block.timestamp + 1);
    }

    function test_reverts_when_price_moves_past_rate() public {
        adp.setPrice(2e9); // stock halves in value
        vm.expectRevert(); // adapter needs more than maxIn, transferFrom fails
        f.pay(_perm(), landlord, 50_000e6, block.timestamp + 1);
    }

    function test_reverts_expired_and_bad_spender() public {
        vm.expectRevert("expired");
        f.pay(_perm(), landlord, 1_000e6, block.timestamp - 1);
        SpendPermission memory p = _perm(); p.spender = address(this);
        vm.expectRevert("bad spender");
        f.pay(p, landlord, 1_000e6, block.timestamp + 1);
    }
}
