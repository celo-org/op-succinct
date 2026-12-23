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

Celo deploys only new game implementations, plus an AccessManager when needed, for existing OP Stack contracts:

```sh
# 1. Write contracts/opsuccinctfdgconfig.{network}.json from .env.{network} (template: .env.example)
just fetch-fdg-config .env.{network} opsuccinctfdgconfig.{network}.json eigenda

# 2. Deploy the game implementation, reusing the current AccessManager
just upgrade-game-impl .env.{network} opsuccinctfdgconfig.{network}.json

# 3. Register it through the Safe owning the DisputeGameFactory
just configure-game-impl-safe .env.{network} opsuccinctfdgconfig.{network}.json <game impl> [hash|exec]
```

Prefix step 2 with `DEPLOY_ACCESS_MANAGER=true` to deploy a new AccessManager, and step 3 with `SET_INITIAL_BOND=true` to also set the initial bond. On mainnet, step 3 is done outside this repo.

See the [deployment guide](book/fault_proofs/deploy.md) for all variables.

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
