//! Pins the CGTv2 network parameters that celo-kona's derivation pipeline uses.
//!
//! Chaos uses its deployed L1 bridge and bundle. Mainnet and Sepolia use placeholder profiles.
//! These parameters affect the blocks derived by the guest. Review changes to the pinned profiles,
//! rebuild the ELFs, and verify the resulting range vkeys before deploying an update.

use alloy_primitives::{address, b256, uint, Address, B256, U256};
use celo_alloy_consensus::cgt_v2_group::{
    cgt_v2_params, CgtV2GroupError, CgtV2UpgradeGroup, CELO_CHAOS_CHAIN_ID, CELO_MAINNET_CHAIN_ID,
    CELO_SEPOLIA_CHAIN_ID, CGT_V2_TOTAL_SUPPLY,
};

const UNCONFIGURED_NETWORKS: [u64; 2] = [CELO_MAINNET_CHAIN_ID, CELO_SEPOLIA_CHAIN_ID];
const PLACEHOLDER_BRIDGE: Address = address!("00000000000000000000000000000000c6700001");

#[test]
fn unconfigured_networks_use_the_placeholder_bridge() {
    for chain_id in UNCONFIGURED_NETWORKS {
        let params = cgt_v2_params(chain_id).expect("network is listed");
        assert_eq!(params.celo_gas_bridge_l1, PLACEHOLDER_BRIDGE, "chain {chain_id}");
        assert_eq!(params.retry_bundle_hash, None, "chain {chain_id}");
        assert_eq!(params.reserve_seed(U256::ZERO), Some(CGT_V2_TOTAL_SUPPLY), "chain {chain_id}");
    }
}

#[test]
fn unconfigured_networks_have_no_upgrade_bundle() {
    for chain_id in UNCONFIGURED_NETWORKS {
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

#[test]
fn chaos_uses_the_deployed_cgt_v2_profile() {
    const BRIDGE: Address = address!("3331b21980d37e1d83055bdfed9a949d213910ec");
    const BUNDLE_HASH: B256 =
        b256!("355057a8ed6be52ee1f79961732cb29a7a72ba5e01bd32a3962a01c21b4de4b1");

    let chain_id = CELO_CHAOS_CHAIN_ID;
    let params = cgt_v2_params(chain_id).expect("Chaos profile");
    assert_eq!(params.celo_gas_bridge_l1, BRIDGE);
    assert_eq!(params.retry_bundle_hash, Some(BUNDLE_HASH));
    assert_eq!(CgtV2UpgradeGroup::bundle_hash(chain_id).unwrap(), BUNDLE_HASH);
    assert_eq!(CgtV2UpgradeGroup::gas_limit(chain_id).unwrap(), 47_100_000);

    let migrated_amount = uint!(999_999_990_000_000_000_000_000_000_U256);
    let reserve_seed = uint!(10_000_000_000_000_000_000_U256);
    assert_eq!(params.reserve_seed(migrated_amount), Some(reserve_seed));
}
