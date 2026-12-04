// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {FloatLite} from "../src/FloatLite.sol";
import {ISwapAdapter} from "../src/Float.sol";
import {StockToCngnAdapter} from "../src/StockToCngnAdapter.sol";

contract DeployLite is Script {
    function run() external {
        address pm = vm.envAddress("POOL_MANAGER");
        address usdc = vm.envAddress("USDC");
        address cngn = vm.envAddress("CNGN");
        address stock = vm.envAddress("STOCK");
        address pool = vm.envAddress("STOCK_POOL");
        vm.startBroadcast();
        StockToCngnAdapter a = new StockToCngnAdapter(pm, usdc, cngn);
        a.setStock(stock, pool);
        a.renounceOwner();
        FloatLite f = new FloatLite(ISwapAdapter(address(a)), IERC20(cngn));
        vm.stopBroadcast();
        console.log("Adapter", address(a));
        console.log("FloatLite", address(f));
    }
}
