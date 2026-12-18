// SPDX-License-Identifier: MIT
pragma solidity ^0.8.15;

import {console} from "forge-std/console.sol";
import {AccessManager} from "src/fp/AccessManager.sol";
import {OPSuccinctFDGScript} from "./shared/OPSuccinctFDGScript.sol";

/// @notice Deploys an OPSuccinctFaultDisputeGame implementation for existing OP Stack contracts (DGF, ASR and
///         verifier from the config), with a new AccessManager unless `ACCESS_MANAGER` is set.
///         With `configureContracts` it also registers the implementation (DGF owner key, plus ASR guardian with
///         `activateContracts`); otherwise register it with `ConfigureDeploymentSafe.s.sol`.
contract UpgradeOPSuccinctFDG is OPSuccinctFDGScript {
    function run() public returns (address gameImpl) {
        FDGConfig memory c = readConfig();
        address accessManager = vm.envOr("ACCESS_MANAGER", address(0));
        if (accessManager != address(0)) {
            require(
                address(AccessManager(accessManager).DISPUTE_GAME_FACTORY()) == c.dgfAddress,
                "ACCESS_MANAGER belongs to another DGF"
            );
            console.log("Using existing AccessManager:", accessManager);
        }

        vm.startBroadcast();
        if (accessManager == address(0)) accessManager = address(deployAccessManager(c));
        gameImpl = address(deployGameImplementation(c, accessManager));
        if (c.configureContracts) execute(configureCalls(c, gameImpl));
        vm.stopBroadcast();

        if (!c.configureContracts) console.log("Not registered in the DGF: configureContracts is false");
    }
}
