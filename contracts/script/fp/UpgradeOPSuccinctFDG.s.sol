// SPDX-License-Identifier: MIT
pragma solidity ^0.8.15;

import {console} from "forge-std/console.sol";
import {GameType} from "src/dispute/lib/Types.sol";
import {IDisputeGameFactory} from "interfaces/dispute/IDisputeGameFactory.sol";
import {AccessManager} from "src/fp/AccessManager.sol";
import {OPSuccinctFaultDisputeGame} from "src/fp/OPSuccinctFaultDisputeGame.sol";
import {OPSuccinctFDGScript} from "./shared/OPSuccinctFDGScript.sol";

/// @notice Deploys an OPSuccinctFaultDisputeGame implementation for existing OP Stack contracts (DGF, ASR and
///         verifier from the config). Register it with `ConfigureDeploymentSafe.s.sol`.
///         AccessManager: a new one with `DEPLOY_ACCESS_MANAGER=true`, else `ACCESS_MANAGER` if set, else the one of
///         the registered implementation.
contract UpgradeOPSuccinctFDG is OPSuccinctFDGScript {
    function run() public returns (address gameImpl) {
        FDGConfig memory c = readConfig();

        vm.startBroadcast();
        address accessManager =
            vm.envOr("DEPLOY_ACCESS_MANAGER", false) ? address(deployAccessManager(c)) : existingAccessManager(c);
        gameImpl = address(deployGameImplementation(c, accessManager));
        vm.stopBroadcast();
    }

    function existingAccessManager(FDGConfig memory c) internal view returns (address accessManager) {
        accessManager = vm.envOr("ACCESS_MANAGER", address(0));
        if (accessManager == address(0)) {
            address registered = address(IDisputeGameFactory(c.dgfAddress).gameImpls(GameType.wrap(c.gameType)));
            require(registered != address(0), "no registered game: set ACCESS_MANAGER or DEPLOY_ACCESS_MANAGER=true");
            accessManager = address(OPSuccinctFaultDisputeGame(registered).accessManager());
        }
        require(
            address(AccessManager(accessManager).DISPUTE_GAME_FACTORY()) == c.dgfAddress,
            "ACCESS_MANAGER belongs to another DGF"
        );
        console.log("Using existing AccessManager:", accessManager);
    }
}
