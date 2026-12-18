// SPDX-License-Identifier: MIT
pragma solidity ^0.8.15;

import {console} from "forge-std/console.sol";
import {IMulticall3} from "forge-std/interfaces/IMulticall3.sol";
import {IDisputeGameFactory} from "interfaces/dispute/IDisputeGameFactory.sol";
import {GnosisSafe} from "@safe-contracts/GnosisSafe.sol";
import {Enum} from "@safe-contracts/common/Enum.sol";
import {OPSuccinctFDGScript} from "./shared/OPSuccinctFDGScript.sol";

/// @notice Registers a deployed game implementation through the Safe owning the DGF, as one Multicall3
///         delegatecall (see `configureCalls`): `setImplementation`, `setInitBond` with `configureContracts`, and
///         `setRespectedGameType` on the ASR with `activateContracts` (the Safe must also be its guardian).
///         Env: `GAME_IMPL` (required), `SAFE` (default: DGF owner), `SIG` (default: the broadcaster's pre-validated
///         signature, enough when it owns a threshold-1 Safe).
contract ConfigureDeploymentSafe is OPSuccinctFDGScript {
    function getTransactionHash() public returns (bytes32 txHash) {
        (GnosisSafe safe, bytes memory data) = safeTx();
        txHash = safe.getTransactionHash(
            MULTICALL3_ADDRESS, 0, data, Enum.Operation.DelegateCall, 0, 0, 0, address(0), address(0), safe.nonce()
        );
        console.log("Safe tx calldata:");
        console.logBytes(data);
        console.log("Safe tx hash:");
        console.logBytes32(txHash);
    }

    function execTransaction() public {
        (GnosisSafe safe, bytes memory data) = safeTx();
        // Pre-validated signature (r = owner, s = 0, v = 1): valid when the executor is that owner.
        bytes memory sig = vm.envOr("SIG", abi.encodePacked(uint256(uint160(msg.sender)), uint256(0), uint8(1)));

        vm.broadcast();
        safe.execTransaction(
            MULTICALL3_ADDRESS, 0, data, Enum.Operation.DelegateCall, 0, 0, 0, address(0), payable(address(0)), sig
        );
        console.log("Safe tx executed");
    }

    function safeTx() internal returns (GnosisSafe safe, bytes memory data) {
        FDGConfig memory c = readConfig();
        safe = GnosisSafe(payable(vm.envOr("SAFE", IDisputeGameFactory(c.dgfAddress).owner())));
        console.log("Safe:", address(safe));
        data = abi.encodeCall(IMulticall3.aggregate3, (configureCalls(c, vm.envAddress("GAME_IMPL"))));
    }
}
