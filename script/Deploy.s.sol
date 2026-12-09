// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";

contract DeployScript is Script {
    address public constant DEFAULT_TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address public constant DEFAULT_ERC8004_REGISTRY = 0xF45E7f39Caba1d2055f613970575a7e7069636Be;

    function run() external {
        address tusd8 = vm.envOr("TUSD8_ADDRESS", DEFAULT_TUSD8);
        address registry = vm.envOr("ERC8004_REGISTRY_ADDRESS", DEFAULT_ERC8004_REGISTRY);

        vm.startBroadcast();
        AevumAgentEscrow escrow = new AevumAgentEscrow(tusd8, registry);
        vm.stopBroadcast();

        console.log("AevumAgentEscrow deployed at:", address(escrow));
        console.log("tUSD8:", tusd8);
        console.log("ERC8004Registry:", registry);
    }
}
