// SPDX-License-Identifier: MIT
pragma solidity ^0.8.15;

// Libraries
import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {GameType, Duration} from "src/dispute/lib/Types.sol";

// Interfaces
import {IMulticall3} from "forge-std/interfaces/IMulticall3.sol";
import {IDisputeGameFactory} from "interfaces/dispute/IDisputeGameFactory.sol";
import {IAnchorStateRegistry} from "interfaces/dispute/IAnchorStateRegistry.sol";
import {ISP1Verifier} from "@sp1-contracts/src/ISP1Verifier.sol";

// Contracts
import {AccessManager} from "src/fp/AccessManager.sol";
import {OPSuccinctFaultDisputeGame} from "src/fp/OPSuccinctFaultDisputeGame.sol";

/// @notice Shared pieces of the FDG scripts: the config written by `just fetch-fdg-config`
///         (`fault-proof/src/config.rs`), AccessManager and game deployment, and the factory/ASR calls.
abstract contract OPSuccinctFDGScript is Script {
    /// @notice The config JSON, mirroring `FaultDisputeGameConfig` in `fault-proof/src/config.rs`.
    /// @dev Decoded in one go: `vm.parseJson` sorts object keys, so fields must stay in alphabetical order and
    ///      the JSON must have exactly these keys.
    struct FDGConfig {
        bool activateContracts;
        bytes32 aggregationVkey;
        address asrAddress;
        address[] challengerAddresses;
        uint256 challengerBondWei;
        bool configureContracts;
        address dgfAddress;
        uint256 fallbackTimeoutFpSecs;
        uint32 gameType;
        uint256 initialBondWei;
        uint256 maxChallengeDuration;
        uint256 maxProveDuration;
        bool permissionlessMode;
        address[] proposerAddresses;
        bytes32 rangeVkeyCommitment;
        bytes32 rollupConfigHash;
        address verifierAddress;
    }

    /// @notice Config from `CONFIG_PATH` (relative to contracts/).
    function parseConfig() internal returns (FDGConfig memory) {
        string memory path = vm.envOr("CONFIG_PATH", string("opsuccinctfdgconfig.json"));
        require(vm.isFile(path), string.concat("CONFIG_PATH is not a file: ", path));
        string memory json = vm.readFile(path);
        require(vm.parseJsonKeys(json, "$").length == 17, "config keys do not match FDGConfig");
        console.log("Config:", path);
        return abi.decode(vm.parseJson(json), (FDGConfig));
    }

    /// @notice Config for existing OP Stack contracts: DGF, ASR and verifier must be set.
    function readConfig() internal returns (FDGConfig memory c) {
        c = parseConfig();
        require(c.dgfAddress != address(0), "dgfAddress not set");
        require(c.asrAddress != address(0), "asrAddress not set");
        require(c.verifierAddress != address(0), "verifierAddress not set");

        console.log("DGF:", c.dgfAddress);
        console.log("ASR:", c.asrAddress);
        console.log("Verifier:", c.verifierAddress);
        console.log("Game type:", c.gameType);
        console.log("Aggregation vkey:", vm.toString(c.aggregationVkey));
        console.log("Range vkey:", vm.toString(c.rangeVkeyCommitment));
        console.log("Rollup config hash:", vm.toString(c.rollupConfigHash));
    }

    /// @dev Owned by the deployer.
    function deployAccessManager(FDGConfig memory c) internal returns (AccessManager accessManager) {
        accessManager = new AccessManager(c.fallbackTimeoutFpSecs, IDisputeGameFactory(c.dgfAddress));
        console.log("AccessManager deployed at:", address(accessManager));

        if (c.permissionlessMode) {
            accessManager.setProposer(address(0), true);
            accessManager.setChallenger(address(0), true);
            return accessManager;
        }
        // Zero entries are skipped: address(0) means permissionless, which only `permissionlessMode` grants.
        for (uint256 i = 0; i < c.proposerAddresses.length; i++) {
            if (c.proposerAddresses[i] != address(0)) accessManager.setProposer(c.proposerAddresses[i], true);
        }
        for (uint256 i = 0; i < c.challengerAddresses.length; i++) {
            if (c.challengerAddresses[i] != address(0)) accessManager.setChallenger(c.challengerAddresses[i], true);
        }
    }

    function deployGameImplementation(FDGConfig memory c, address accessManager)
        internal
        returns (OPSuccinctFaultDisputeGame gameImpl)
    {
        gameImpl = new OPSuccinctFaultDisputeGame(
            Duration.wrap(uint64(c.maxChallengeDuration)),
            Duration.wrap(uint64(c.maxProveDuration)),
            IDisputeGameFactory(c.dgfAddress),
            ISP1Verifier(c.verifierAddress),
            c.rollupConfigHash,
            c.aggregationVkey,
            c.rangeVkeyCommitment,
            c.challengerBondWei,
            IAnchorStateRegistry(c.asrAddress),
            AccessManager(accessManager)
        );
        console.log("Game implementation deployed at:", address(gameImpl));
    }

    /// @notice Calls registering `gameImpl` on the DGF (DGF owner): `setImplementation`, plus `setInitBond` when
    ///         `configureContracts` and `initialBondWei` is non-zero; and `setRespectedGameType` on the ASR when
    ///         `activateContracts` (ASR guardian).
    function configureCalls(FDGConfig memory c, address gameImpl)
        internal
        pure
        returns (IMulticall3.Call3[] memory calls)
    {
        GameType gameType = GameType.wrap(c.gameType);
        bool setBond = c.configureContracts && c.initialBondWei != 0;
        calls = new IMulticall3.Call3[](1 + (setBond ? 1 : 0) + (c.activateContracts ? 1 : 0));
        uint256 i;
        if (setBond) {
            calls[i++] = IMulticall3.Call3(
                c.dgfAddress, false, abi.encodeCall(IDisputeGameFactory.setInitBond, (gameType, c.initialBondWei))
            );
        }
        // Explicit signature: setImplementation is overloaded.
        calls[i++] = IMulticall3.Call3(
            c.dgfAddress, false, abi.encodeWithSignature("setImplementation(uint32,address)", gameType, gameImpl)
        );
        if (c.activateContracts) {
            calls[i] = IMulticall3.Call3(
                c.asrAddress, false, abi.encodeCall(IAnchorStateRegistry.setRespectedGameType, (gameType))
            );
        }
    }

    /// @notice Sends `calls` from the broadcaster, bubbling up reverts.
    function execute(IMulticall3.Call3[] memory calls) internal {
        for (uint256 i = 0; i < calls.length; i++) {
            (bool ok, bytes memory err) = calls[i].target.call(calls[i].callData);
            if (!ok) {
                assembly {
                    revert(add(err, 32), mload(err))
                }
            }
        }
    }
}
