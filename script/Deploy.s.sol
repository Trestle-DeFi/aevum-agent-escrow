// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";

contract DeployScript is Script {
    address public constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address public constant ERC8004_REGISTRY = 0xF45E7f39Caba1d2055f613970575a7e7069636Be;

    function run() external {
        vm.broadcast();

        AevumAgentEscrow escrow = new AevumAgentEscrow(TUSD8, ERC8004_REGISTRY);

        console.log("AevumAgentEscrow deployed at:", address(escrow));
        console.log("tUSD8:", TUSD8);
        console.log("ERC8004Registry:", ERC8004_REGISTRY);
    }
}
