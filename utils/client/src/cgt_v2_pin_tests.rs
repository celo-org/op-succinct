//! Pins the CGTv2 network parameters that celo-kona's derivation pipeline uses.
//!
//! At the pinned celo-kona rev, no production network can activate CGTv2: each uses a placeholder
//! L1 bridge and has no upgrade bundle. Once celo-kona configures a network, these tests fail.
//! The guest then derives different blocks at activation, so review the new parameters, rebuild
//! the ELFs and rotate the range vkeys on-chain before updating the expected values here.

use alloy_primitives::{address, Address, U256};
use celo_alloy_consensus::cgt_v2_group::{
    cgt_v2_params, CgtV2GroupError, CgtV2UpgradeGroup, CELO_CHAOS_CHAIN_ID, CELO_MAINNET_CHAIN_ID,
    CELO_SEPOLIA_CHAIN_ID, CGT_V2_TOTAL_SUPPLY,
};

const NETWORKS: [u64; 3] = [CELO_MAINNET_CHAIN_ID, CELO_SEPOLIA_CHAIN_ID, CELO_CHAOS_CHAIN_ID];
const PLACEHOLDER_BRIDGE: Address = address!("00000000000000000000000000000000c6700001");

#[test]
fn production_networks_use_the_placeholder_bridge() {
    for chain_id in NETWORKS {
        let params = cgt_v2_params(chain_id).expect("network is listed");
        assert_eq!(params.celo_gas_bridge_l1, PLACEHOLDER_BRIDGE, "chain {chain_id}");
        assert_eq!(params.retry_bundle_hash, None, "chain {chain_id}");
        assert_eq!(params.reserve_seed(U256::ZERO), Some(CGT_V2_TOTAL_SUPPLY), "chain {chain_id}");
    }
}

#[test]
fn production_networks_have_no_upgrade_bundle() {
    for chain_id in NETWORKS {
        assert!(
            matches!(CgtV2UpgradeGroup::bundle_hash(chain_id), Err(CgtV2GroupError::Config(_))),
            "chain {chain_id} has a CGTv2 upgrade bundle"
        );
        assert!(
            matches!(CgtV2UpgradeGroup::gas_limit(chain_id), Err(CgtV2GroupError::Config(_))),
            "chain {chain_id} has a CGTv2 group gas limit"
        );
    }
}
