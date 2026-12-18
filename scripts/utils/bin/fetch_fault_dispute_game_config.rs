use std::{env, str::FromStr};

use alloy_primitives::Address;
use anyhow::{Context, Result};
use clap::Parser;
use fault_proof::config::FaultDisputeGameConfig;
use op_succinct_host_utils::{
    fetcher::OPSuccinctDataFetcher, setup_logger, OP_SUCCINCT_FAULT_DISPUTE_GAME_CONFIG_PATH,
};
use op_succinct_scripts::config_common::{
    find_project_root, get_shared_config_data, parse_addresses, write_config_file,
    TWO_WEEKS_IN_SECONDS,
};

const DEFAULT_BOND_WEI: u64 = 1_000_000_000_000_000; // 0.001 ETH

/// Writes the FDG config (`OP_SUCCINCT_FAULT_DISPUTE_GAME_CONFIG_PATH`) used by
/// `contracts/script/fp`. The rollup config hash and vkeys come from the chain and the ELFs, the
/// rest from env:
/// - `DGF`, `ASR`, `VERIFIER` (required): existing DisputeGameFactory, AnchorStateRegistry and SP1
///   verifier
/// - `GAME_TYPE` (42), `MAX_CHALLENGE_DURATION` (7 days), `MAX_PROVE_DURATION` (1 day),
///   `FALLBACK_TIMEOUT` (2 weeks, permissionless fallback of the AccessManager)
/// - `INITIAL_BOND`, `CHALLENGER_BOND_WEI` (0.001 ETH)
/// - `PERMISSIONLESS_MODE` (false), otherwise comma-separated `PROPOSER_ADDRESSES` and
///   `CHALLENGER_ADDRESSES`
/// - `CONFIGURE_CONTRACTS` (true): register the implementation and set the bond with the deployer
///   key (false when a Safe owns the DGF); `ACTIVATE_CONTRACTS` (false): also set the respected
///   game type
async fn update_fdg_config() -> Result<()> {
    let (dgf_address, asr_address, verifier_address) =
        (required_address("DGF")?, required_address("ASR")?, required_address("VERIFIER")?);
    let data_fetcher = OPSuccinctDataFetcher::new_with_rollup_config().await?;
    let shared = get_shared_config_data(data_fetcher).await?;
    let permissionless_mode = env_or("PERMISSIONLESS_MODE", false)?;
    let addresses = |key| if permissionless_mode { vec![] } else { parse_addresses(key) };

    let config = FaultDisputeGameConfig {
        activate_contracts: env_or("ACTIVATE_CONTRACTS", false)?,
        aggregation_vkey: shared.aggregation_vkey,
        asr_address,
        challenger_addresses: addresses("CHALLENGER_ADDRESSES"),
        challenger_bond_wei: env_or("CHALLENGER_BOND_WEI", DEFAULT_BOND_WEI)?,
        configure_contracts: env_or("CONFIGURE_CONTRACTS", true)?,
        dgf_address,
        fallback_timeout_fp_secs: env_or("FALLBACK_TIMEOUT", TWO_WEEKS_IN_SECONDS)?,
        game_type: env_or("GAME_TYPE", 42)?,
        initial_bond_wei: env_or("INITIAL_BOND", DEFAULT_BOND_WEI)?,
        max_challenge_duration: env_or("MAX_CHALLENGE_DURATION", 604_800)?,
        max_prove_duration: env_or("MAX_PROVE_DURATION", 86_400)?,
        permissionless_mode,
        proposer_addresses: addresses("PROPOSER_ADDRESSES"),
        range_vkey_commitment: shared.range_vkey_commitment,
        rollup_config_hash: shared.rollup_config_hash,
        verifier_address,
    };

    write_config_file(&config, &OP_SUCCINCT_FAULT_DISPUTE_GAME_CONFIG_PATH, "Fault Dispute Game")
}

fn required_address(key: &str) -> Result<String> {
    let value = env::var(key).with_context(|| format!("{key} must be set"))?;
    value.parse::<Address>().with_context(|| format!("{key} must be an address, got {value:?}"))?;
    Ok(value)
}

fn env_or<T>(key: &str, default: T) -> Result<T>
where
    T: FromStr,
    T::Err: std::error::Error + Send + Sync + 'static,
{
    match env::var(key) {
        Ok(value) => value.parse().with_context(|| format!("invalid {key}={value}")),
        Err(_) => Ok(default),
    }
}

#[derive(Parser, Debug)]
#[command(author, version, about, long_about = None)]
struct Args {
    /// Environment file to load
    #[arg(long, default_value = ".env")]
    env_file: String,
}

#[tokio::main]
async fn main() -> Result<()> {
    setup_logger();

    let args = Args::parse();

    // This fetches the .env file from the project root. If the command is invoked in the contracts/
    // directory, the .env file in the root of the repo is used.
    if let Some(root) = find_project_root() {
        dotenv::from_path(root.join(&args.env_file)).ok();
        log::info!("Loaded {} from project root", args.env_file);
    } else {
        // Try to load the env file in case it's present
        if dotenv::from_path(args.env_file.clone()).is_ok() {
            log::info!("Loaded {} from current directory", args.env_file);
        } else {
            log::error!("Could not find env file. {} file not loaded", args.env_file);
        }
    }

    update_fdg_config().await
}
