// SPDX-License-Identifier: MIT
pragma solidity ^0.8.15;

// Libraries
import {GameType, Hash, Proposal} from "src/dispute/lib/Types.sol";

// Interfaces
import {IDisputeGame} from "interfaces/dispute/IDisputeGame.sol";
import {IDisputeGameFactory} from "interfaces/dispute/IDisputeGameFactory.sol";
import {ISystemConfig} from "interfaces/L1/ISystemConfig.sol";

// Contracts
import {AnchorStateRegistry} from "src/dispute/AnchorStateRegistry.sol";
import {DisputeGameFactory} from "src/dispute/DisputeGameFactory.sol";
import {Proxy} from "@optimism/src/universal/Proxy.sol";
import {ProxyAdmin} from "@optimism/src/universal/ProxyAdmin.sol";
import {SP1MockVerifier} from "@sp1-contracts/src/SP1MockVerifier.sol";
import {MockOptimismPortal2} from "src/utils/MockOptimismPortal2.sol";
import {MockSystemConfig} from "src/utils/MockSystemConfig.sol";
import {OPSuccinctFDGScript} from "../../script/fp/shared/OPSuccinctFDGScript.sol";

/// @notice E2E test fixture (`fault-proof/tests/common/contracts.rs`): deploys a fresh stack (DGF, ASR on a
///         MockSystemConfig, MockOptimismPortal2, SP1MockVerifier), an AccessManager and the game implementation,
///         then registers the game. Ignores the config's `dgfAddress`/`asrAddress`/`verifierAddress`. The new ASR's
///         anchor and finality delay come from `STARTING_ROOT`, `STARTING_L2_BLOCK_NUMBER` and
///         `DISPUTE_GAME_FINALITY_DELAY_SECONDS`.
contract DeployOPSuccinctFDG is OPSuccinctFDGScript {
    function run()
        public
        returns (
            address factoryProxy,
            address gameImplementation,
            address sp1Verifier,
            address anchorStateRegistry,
            address accessManager,
            address optimismPortal2
        )
    {
        FDGConfig memory c = parseConfig();
        GameType gameType = GameType.wrap(c.gameType);
        uint256 finalityDelay = vm.envUint("DISPUTE_GAME_FINALITY_DELAY_SECONDS");
        Proposal memory anchor = Proposal({
            root: Hash.wrap(vm.envBytes32("STARTING_ROOT")),
            l2SequenceNumber: vm.envUint("STARTING_L2_BLOCK_NUMBER")
        });

        vm.startBroadcast();
        ProxyAdmin proxyAdmin = new ProxyAdmin(msg.sender);
        c.dgfAddress = deployProxy(
            proxyAdmin, address(new DisputeGameFactory()), abi.encodeCall(DisputeGameFactory.initialize, (msg.sender))
        );
        ISystemConfig systemConfig = ISystemConfig(address(new MockSystemConfig(msg.sender)));
        c.asrAddress = deployProxy(
            proxyAdmin,
            address(new AnchorStateRegistry(finalityDelay)),
            abi.encodeCall(
                AnchorStateRegistry.initialize, (systemConfig, IDisputeGameFactory(c.dgfAddress), anchor, gameType)
            )
        );
        c.verifierAddress = address(new SP1MockVerifier());
        optimismPortal2 = address(new MockOptimismPortal2(gameType, finalityDelay));
        accessManager = address(deployAccessManager(c));
        gameImplementation = address(deployGameImplementation(c, accessManager));
        IDisputeGameFactory(c.dgfAddress).setInitBond(gameType, c.initialBondWei);
        IDisputeGameFactory(c.dgfAddress).setImplementation(gameType, IDisputeGame(gameImplementation));
        vm.stopBroadcast();

        return (c.dgfAddress, gameImplementation, c.verifierAddress, c.asrAddress, accessManager, optimismPortal2);
    }

    function deployProxy(ProxyAdmin admin, address impl, bytes memory initData) internal returns (address proxy) {
        proxy = address(new Proxy(address(admin)));
        admin.upgradeAndCall(payable(proxy), impl, initData);
    }
}
