# Deploying OP Succinct Fault Dispute Game

This guide explains how to deploy an `OPSuccinctFaultDisputeGame` implementation for an existing OP Stack chain.

## Overview

1. `just fetch-fdg-config` writes the deployment config, including the vkeys and rollup config hash.
2. `just upgrade-game-impl` deploys the game implementation and, if requested, a new `AccessManager`.
3. `just configure-game-impl-safe` registers the implementation, and optionally sets the initial bond, through the Safe that owns the `DisputeGameFactory`.

The `DisputeGameFactory`, `AnchorStateRegistry` and SP1 verifier must already be deployed.

## Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation) and [just](https://github.com/casey/just) installed.
- A Safe that owns the `DisputeGameFactory`.
- A funded deployer key. It needs no permissions on the existing contracts.

## Contract Configuration

Create a `.env` file in the project root. See [`.env.example`](https://github.com/celo-org/op-succinct/blob/develop/.env.example) for a template.

### Required Environment Variables

| Variable | Description |
|----------|-------------|
| `L1_RPC` | L1 Archive Node. |
| `L2_RPC` | L2 Execution Node (`op-geth`). |
| `L2_NODE_RPC` | L2 Rollup Node (`op-node`). |
| `PRIVATE_KEY` | Deployer key. |
| `DGF` | Address of the `DisputeGameFactory`. |
| `ASR` | Address of the `AnchorStateRegistry`. |
| `VERIFIER` | Address of the SP1 verifier. For testing, deploy a mock with `just deploy-mock-verifier`. |

### Optional Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `L1_BEACON_RPC` | L1 Consensus (Beacon) Node, for integrations that access consensus-layer data. | |
| `ETHERSCAN_API_KEY` | Verifies the deployed contracts on Etherscan. | |
| `GLAMSTERDAM` | Set to `true` on L1s with Glamsterdam gas pricing. | `false` |
| `GAME_TYPE` | Game type (uint32). | `42` |
| `MAX_CHALLENGE_DURATION` | Maximum duration for challenges in seconds. | `604800` (7 days) |
| `MAX_PROVE_DURATION` | Maximum duration for proving in seconds. | `86400` (1 day) |
| `INITIAL_BOND` | Proposer bond in wei, applied during [registration](#registration) with `SET_INITIAL_BOND=true`. | `1000000000000000` (0.001 ETH) |
| `CHALLENGER_BOND_WEI` | Challenger bond in wei. | `1000000000000000` (0.001 ETH) |

Use `cast --to-wei <value> eth` to convert the value to wei to avoid mistakes.
See [Bond Economics and Sizing](./bond_economics.md) for bond roles and sizing considerations.

These variables only apply to a new `AccessManager`:

| Variable | Description | Default |
|----------|-------------|---------|
| `PERMISSIONLESS_MODE` | If `true`, anyone can propose or challenge games. | `false` |
| `PROPOSER_ADDRESSES` | Comma-separated proposers. Required unless `PERMISSIONLESS_MODE=true`. | |
| `CHALLENGER_ADDRESSES` | Comma-separated challengers. Required unless `PERMISSIONLESS_MODE=true`. | |
| `FALLBACK_TIMEOUT` | [Fallback timeout](#fallback-timeout-mechanism) in seconds. | `1209600` (2 weeks) |

### Fallback Timeout Mechanism

Once `FALLBACK_TIMEOUT` seconds have passed since the last proposal, anyone can propose, regardless of `PROPOSER_ADDRESSES`.
Every new proposal resets the timeout. It is fixed when the `AccessManager` is deployed, and does not affect challenger permissions.

## Deployment

Fetch the config into `contracts/opsuccinctfdgconfig.json`:

```bash
just fetch-fdg-config .env opsuccinctfdgconfig.json
```

Deploy the implementation. The first deployment of a game type also needs an `AccessManager`:

```bash
DEPLOY_ACCESS_MANAGER=true just upgrade-game-impl .env opsuccinctfdgconfig.json
```

Without `DEPLOY_ACCESS_MANAGER=true`, the new implementation reuses the `AccessManager` of the registered one. Set `ACCESS_MANAGER=0x...` to use another.

The deployer key owns the new `AccessManager`.

## Registration

Print the Safe transaction hash, then execute the transaction. A new game type has no initial bond, so set it too:

```bash
export SET_INITIAL_BOND=true
just configure-game-impl-safe .env opsuccinctfdgconfig.json <GAME_IMPL> hash
just configure-game-impl-safe .env opsuccinctfdgconfig.json <GAME_IMPL> exec
```

Without `SET_INITIAL_BOND=true`, the current bond is kept.

If the Safe needs more than one signature, pass the owners' signatures as `SIG=0x...`.

To make a new game type canonical, the guardian must also call `setRespectedGameType` on the `AnchorStateRegistry`. See [Set respected game type](../migration.md#21-set-respected-game-type).
