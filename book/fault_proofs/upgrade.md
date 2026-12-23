# Upgrading the OPSuccinct Fault Dispute Game

This guide explains how to replace the registered `OPSuccinctFaultDisputeGame` implementation, for example after the verification keys change.
The `.env` file is the same as for the [first deployment](./deploy.md#contract-configuration).

## Upgrade Command

```bash
# Refresh the vkeys and rollup config hash
just fetch-fdg-config .env opsuccinctfdgconfig.json

# Deploy the new implementation, reusing the current AccessManager
just upgrade-game-impl .env opsuccinctfdgconfig.json

# Register it through the Safe that owns the DisputeGameFactory
just configure-game-impl-safe .env opsuccinctfdgconfig.json <GAME_IMPL> hash
just configure-game-impl-safe .env opsuccinctfdgconfig.json <GAME_IMPL> exec
```

```admonish note
For EigenDA, append `eigenda` to the `fetch-fdg-config` command.
```

The current initial bond is kept. To change it to `INITIAL_BOND`, set `SET_INITIAL_BOND=true` for both `configure-game-impl-safe` commands.

## Verification

```bash
cast call <DGF> "gameImpls(uint32)(address)" <GAME_TYPE> --rpc-url <L1_RPC>
cast call <DGF> "initBonds(uint32)(uint256)" <GAME_TYPE> --rpc-url <L1_RPC>
```
