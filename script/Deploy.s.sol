// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Float, ISpendPermissionManager, ISwapAdapter} from "../src/Float.sol";

/// MANAGER, ADAPTER, CNGN come from env so nothing is hardcoded unverified.
/// forge script script/Deploy.s.sol --rpc-url base --broadcast --account <keystore>
contract Deploy is Script {
    function run() external {
        address manager = vm.envAddress("MANAGER");
        address adapter = vm.envAddress("ADAPTER");
        address cngn = vm.envAddress("CNGN");
        vm.startBroadcast();
        Float f = new Float(ISpendPermissionManager(manager), ISwapAdapter(adapter), IERC20(cngn));
        vm.stopBroadcast();
        console.log("Float deployed at", address(f));
    }
}
