// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {FloatLite} from "../src/FloatLite.sol";
import {ISwapAdapter} from "../src/Float.sol";

contract LToken is ERC20 {
    bool public isPaused;
    constructor(string memory n) ERC20(n, n) {}
    function mint(address to, uint256 a) external { _mint(to, a); }
    function setPaused(bool p) external { isPaused = p; }
}

contract LAdapter {
    uint256 public stockPerCngnUnit = 1e9; // 1 stock (1e18) = 1000 cNGN (6 decimals)
    function setPrice(uint256 p) external { stockPerCngnUnit = p; }
    function swapExactOut(address tIn, address tOut, uint256 out, uint256, address to) external returns (uint256 used) {
        used = out * stockPerCngnUnit;
        IERC20(tIn).transferFrom(msg.sender, address(this), used);
        LToken(tOut).mint(to, out);
    }
}

contract FloatLiteTest is Test {
    LToken stock; LToken cngn; LAdapter adp; FloatLite f;
    address alice = address(0xA11CE);
    address landlord = address(0xB0B);

    function setUp() public {
        stock = new LToken("NVDAc"); cngn = new LToken("cNGN"); adp = new LAdapter();
        f = new FloatLite(ISwapAdapter(address(adp)), IERC20(address(cngn)));
        stock.mint(alice, 100e18);
        vm.prank(alice);
        stock.approve(address(f), type(uint256).max);
    }

    function test_pays_exact_and_refunds() public {
        vm.prank(alice);
        f.pay(address(stock), landlord, 50_000e6, 52.5e18, block.timestamp + 1, "rent");
        assertEq(cngn.balanceOf(landlord), 50_000e6);
        assertEq(stock.balanceOf(alice), 100e18 - 50e18);
        assertEq(stock.balanceOf(address(f)), 0);
        assertEq(f.receiptCount(), 1);
    }

    function test_reverts_when_price_needs_more_than_limit() public {
        adp.setPrice(2e9);
        vm.prank(alice);
        vm.expectRevert();
        f.pay(address(stock), landlord, 50_000e6, 52.5e18, block.timestamp + 1, "");
    }

    function test_reverts_expired_paused_badargs() public {
        vm.startPrank(alice);
        vm.expectRevert("expired");
        f.pay(address(stock), landlord, 1e6, 1e18, block.timestamp - 1, "");
        stock.setPaused(true);
        vm.expectRevert("token paused");
        f.pay(address(stock), landlord, 1e6, 1e18, block.timestamp + 1, "");
        stock.setPaused(false);
        vm.expectRevert("bad args");
        f.pay(address(stock), address(0), 1e6, 1e18, block.timestamp + 1, "");
        vm.stopPrank();
    }
}
