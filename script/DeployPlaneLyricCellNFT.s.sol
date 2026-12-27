// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {PlaneLyricCellNFT} from "../src/PlaneLyricCellNFT.sol";

/// @notice Local rehearsal only. The IdentityMD launch service deploys the reviewed creation bytecode.
/// @dev Deliberately has no broadcast, key lookup, environment lookup, or post-deploy configuration.
contract DeployPlaneLyricCellNFT is Script {
    function run() external returns (PlaneLyricCellNFT deployed) {
        deployed = new PlaneLyricCellNFT();
    }
}
