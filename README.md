# op-succinct

OP Succinct is the production-grade proving engine for the OP Stack, powered by SP1.

With support for both validity proofs, with OP Succinct, and ZK fault proofs, with OP Succinct Lite, OP Succinct enables seamless upgrades for OP Stack rollups to a type-1 zkEVM rollup.

**[Docs](https://succinctlabs.github.io/op-succinct)**

## Repository Overview

> [!CAUTION]
> `main` is the development branch and may contain unstable code.
> For production use, please use the [latest release](https://github.com/succinctlabs/op-succinct/releases).

The repository is organized into the following directories:

- `book`: The documentation for OP Succinct users and developers.
- `contracts`: The solidity contracts for posting state roots to L1.
- `programs`: The programs for proving the execution and derivation of the L2 state transitions and proof aggregation.
- `validity`: The implementation of the `op-succinct/op-succinct` service.
- `fault-proof`: The implementation of the `op-succinct/fault-proof` service.
- `scripts`: Scripts for testing and deploying OP Succinct.
- `utils`: Shared utilities for the host, client, and proposer.

## Celo Modifications

Celo deploys only new game implementations (plus, optionally, an AccessManager) for existing OP Stack contracts: the DisputeGameFactory (DGF), AnchorStateRegistry (ASR) and SP1 verifier are never redeployed. The `justfile` is the only entrypoint:

1. `.env.{network}` holds secrets, RPCs and inputs (see [.env.example](.env.example)):
    - existing contracts: `DGF`, `ASR`, `VERIFIER`
    - game: `GAME_TYPE`, `MAX_CHALLENGE_DURATION`, `MAX_PROVE_DURATION`, `INITIAL_BOND`, `CHALLENGER_BOND_WEI`
    - AccessManager: `FALLBACK_TIMEOUT`, `PERMISSIONLESS_MODE`, `PROPOSER_ADDRESSES`, `CHALLENGER_ADDRESSES`
    - flags: `CONFIGURE_CONTRACTS` (register the impl and set `INITIAL_BOND` with the deployer key; `false` when a Safe owns the DGF, whose tx then only sets the implementation), `ACTIVATE_CONTRACTS` (also set the respected game type on the ASR), `GLAMSTERDAM` (L1 gas pricing)
2. `just fetch-fdg-config .env.{network} opsuccinctfdgconfig.{network}.json [eigenda]` writes `contracts/opsuccinctfdgconfig.{network}.json`, adding values computed for the chain:
    - `aggregationVkey` - verification key of the aggregation SP1 program, which combines range proofs
    - `rangeVkeyCommitment` - commitment to the verification key of the range SP1 program, which proves a block range
    - `rollupConfigHash` - hash of the chain's rollup config, so proofs can't be replayed on another chain
3. `just upgrade-game-impl .env.{network} opsuccinctfdgconfig.{network}.json` deploys the game implementation (`UpgradeOPSuccinctFDG.s.sol`) and a new AccessManager, unless `ACCESS_MANAGER=0x...` reuses one. With `configureContracts` it also registers the implementation in the DGF.
4. `just configure-game-impl-safe .env.{network} opsuccinctfdgconfig.{network}.json <game impl> [hash|exec]` registers the implementation through the Safe owning the DGF (`ConfigureDeploymentSafe.s.sol`): `hash` prints the Safe tx hash, `exec` executes it.

Mainnet registration goes through the Celo Safes outside this repo; only the implementations are deployed here.

`contracts/test/helpers/DeployOPSuccinctFDG.s.sol` deploys a full mock stack for the e2e tests and is not meant for live networks.

## Development

### Book

Make sure you install the following on your machine:

```bash
cargo install mdbook
cargo install mdbook-mermaid
cargo install mdbook-admonish
```

Then run the server:

```sh
mdbook serve --open
```

### OP Succinct

To configure or change the OP Succinct codebase, please refer to the [OP Succinct Book](https://succinctlabs.github.io/op-succinct).

## Acknowledgments

This repo would not exist without:
* [OP Stack](https://docs.optimism.io/stack/getting-started): Modular software components for building L2 blockchains.
* [Kona](https://github.com/anton-rs/kona/tree/main): A portable implementation of the OP Stack rollup state transition, namely the derivation pipeline and the block execution logic.
* [SP1](https://github.com/succinctlabs/sp1): The fastest, most feature-complete zkVM for developers.
