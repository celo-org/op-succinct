default:
  @just --list

# Runs the op-succinct program for a single block.
run-single l2_block_num use-cache="false" prove="false":
  #!/usr/bin/env bash
  CACHE_FLAG=""
  if [ "{{use-cache}}" = "true" ]; then
    CACHE_FLAG="--use-cache"
  fi
  PROVE_FLAG=""
  if [ "{{prove}}" = "true" ]; then
    PROVE_FLAG="--prove"
  fi
  cargo run --bin single --release -- --l2-block {{l2_block_num}} $CACHE_FLAG $PROVE_FLAG

# Runs the op-succinct program for multiple blocks.
run-multi start end use-cache="false" prove="false":
  #!/usr/bin/env bash
  CACHE_FLAG=""
  if [ "{{use-cache}}" = "true" ]; then
    CACHE_FLAG="--use-cache"
  fi
  PROVE_FLAG=""
  if [ "{{prove}}" = "true" ]; then
    PROVE_FLAG="--prove"
  fi

  cargo run --bin multi --release -- --start {{start}} --end {{end}} $CACHE_FLAG $PROVE_FLAG

# Runs the cost estimator for a given block range.
# If no range is provided, runs for the last 5 finalized blocks.
cost-estimator *args='':
  #!/usr/bin/env bash
  if [ -z "{{args}}" ]; then
    cargo run --bin cost-estimator --release
  else
    cargo run --bin cost-estimator --release -- {{args}}
  fi

  # Output the data required for the ZKVM execution.
  echo "$L1_HEAD $L2_OUTPUT_ROOT $L2_CLAIM $L2_BLOCK_NUMBER $L2_CHAIN_ID"

upgrade-l2oo l1_rpc admin_pk etherscan_api_key="":
  #!/usr/bin/env bash
  VERIFY=""
  ETHERSCAN_API_KEY="{{etherscan_api_key}}"
  if [ $ETHERSCAN_API_KEY != "" ]; then
    VERIFY="--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY"
  fi

  L1_RPC="{{l1_rpc}}"
  ADMIN_PK="{{admin_pk}}"

  cd contracts && forge script script/validity/OPSuccinctUpgrader.s.sol:OPSuccinctUpgrader  --rpc-url $L1_RPC --private-key $ADMIN_PK $VERIFY --broadcast --slow

# Fault dispute game (FDG) deployment:
#   .env.{network} -> fetch-fdg-config -> contracts/opsuccinctfdgconfig.{network}.json
#   -> upgrade-game-impl (deploys the impl; DEPLOY_ACCESS_MANAGER=true also deploys a new AccessManager)
#   -> configure-game-impl-safe (registers it through the Safe owning the DGF; SET_INITIAL_BOND=true also sets the bond)
# Set GLAMSTERDAM=true for L1s with Glamsterdam gas pricing.
# RPC_URL overrides L1_RPC in the last two, e.g. to deploy to a local fork.

# Write contracts/<config_file>: vkeys and rollup config hash for the chain, the rest from <env_file>
fetch-fdg-config env_file config_file *features='':
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "{{config_file}}" == *.json ]] || { echo "Error: config_file must be a .json file, got {{config_file}}"; exit 1; }
    CONFIG_PATH="{{justfile_directory()}}/contracts/{{config_file}}" RUST_LOG=info \
        cargo run --bin fetch-fault-dispute-game-config --release {{ if features == "" { "" } else { "--features " + features } }} \
        -- --env-file {{env_file}}

# Deploy a game impl from contracts/<config_file>
upgrade-game-impl env_file config_file:
    #!/usr/bin/env bash
    set -euo pipefail
    set -a; source {{env_file}}; set +a
    L1_RPC="${RPC_URL:-${L1_RPC:?L1_RPC not set}}"
    : "${PRIVATE_KEY:?PRIVATE_KEY not set}"

    # Glamsterdam repriced state creation, so forge's local gas simulation underestimates CREATE gas.
    # Probe: deploying 256 bytes of code costs ~105k gas before Glamsterdam, ~420k after.
    PROBE_GAS=$(cast estimate --rpc-url "$L1_RPC" --create 0x6101006000f3)
    NETWORK_GLAMSTERDAM=$([ "$PROBE_GAS" -gt 200000 ] && echo true || echo false)
    if [ "${GLAMSTERDAM:-false}" != "$NETWORK_GLAMSTERDAM" ]; then
        echo "Error: GLAMSTERDAM=${GLAMSTERDAM:-false}, but network gas pricing (probe: $PROBE_GAS gas) says GLAMSTERDAM=$NETWORK_GLAMSTERDAM"
        exit 1
    fi
    # Estimate gas via the node; 110 keeps the ~14.6M game create under the 2^24 per-tx cap (EIP-7825).
    GAS_FLAGS=$([ "$NETWORK_GLAMSTERDAM" = true ] && echo "--skip-simulation --gas-estimate-multiplier 110" || true)
    VERIFY=$([ -n "${ETHERSCAN_API_KEY:-}" ] && echo "--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY --retries 10 --delay 5" || true)

    cd contracts
    CONFIG_PATH="{{config_file}}" forge script script/fp/UpgradeOPSuccinctFDG.s.sol \
        --broadcast --slow --rpc-url "$L1_RPC" --private-key "$PRIVATE_KEY" $GAS_FLAGS $VERIFY

# mode=exec signs as the sender (enough for a threshold-1 Safe); pass other owners' signatures as SIG=0x...
# Register <game_impl> through the Safe owning the DGF: mode=hash prints the Safe tx hash, mode=exec sends it
configure-game-impl-safe env_file config_file game_impl mode="hash":
    #!/usr/bin/env bash
    set -euo pipefail
    set -a; source {{env_file}}; set +a
    L1_RPC="${RPC_URL:-${L1_RPC:?L1_RPC not set}}"
    cd contracts
    export CONFIG_PATH="{{config_file}}" GAME_IMPL="{{game_impl}}"
    case "{{mode}}" in
        hash) forge script script/fp/ConfigureDeploymentSafe.s.sol --sig "getTransactionHash()" --rpc-url "$L1_RPC" ;;
        exec) forge script script/fp/ConfigureDeploymentSafe.s.sol --sig "execTransaction()" --rpc-url "$L1_RPC" \
                  --private-key "${PRIVATE_KEY:?PRIVATE_KEY not set}" --broadcast ;;
        *) echo "Error: mode must be hash or exec, got {{mode}}"; exit 1 ;;
    esac

# Deploy mock verifier
deploy-mock-verifier env_file=".env":
    #!/usr/bin/env bash
    set -a
    source {{env_file}}
    set +a
    
    if [ -z "$L1_RPC" ]; then
        echo "L1_RPC not set in {{env_file}}"
        exit 1
    fi
    
    if [ -z "$PRIVATE_KEY" ]; then
        echo "PRIVATE_KEY not set in {{env_file}}"
        exit 1
    fi

    cd contracts

    VERIFY=""
    if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
      VERIFY="--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY"
    fi
    
    forge script script/validity/DeployMockVerifier.s.sol:DeployMockVerifier \
    --rpc-url $L1_RPC \
    --private-key $PRIVATE_KEY \
    --broadcast \
    $VERIFY

# Deploy the OPSuccinct L2 Output Oracle
deploy-oracle env_file=".env" *features='':
    #!/usr/bin/env bash
    set -euo pipefail

    # First fetch rollup config using the env file
    if [ -z "{{features}}" ]; then
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release -- --env-file {{env_file}}
    else
        echo "Fetching rollup config with features: {{features}}"
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release --features {{features}} -- --env-file {{env_file}}
    fi
    
    # Load environment variables
    source {{env_file}}

    # cd into contracts directory
    cd contracts

    VERIFY=""
    if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
      VERIFY="--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY"
    fi
    
    ENV_VARS=""
    if [ -n "${ADMIN_PK:-}" ]; then ENV_VARS="$ENV_VARS ADMIN_PK=$ADMIN_PK"; fi
    if [ -n "${DEPLOY_PK:-}" ]; then ENV_VARS="$ENV_VARS DEPLOY_PK=$DEPLOY_PK"; fi

    # Run the forge deployment script
    $ENV_VARS forge script script/validity/OPSuccinctDeployer.s.sol:OPSuccinctDeployer \
        --rpc-url $L1_RPC \
        --private-key $PRIVATE_KEY \
        --broadcast \
        $VERIFY

# Upgrade the OPSuccinct L2 Output Oracle
upgrade-oracle env_file=".env" *features='':
    #!/usr/bin/env bash
    set -euo pipefail
    
    # First fetch rollup config using the env file
    if [ -z "{{features}}" ]; then
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release -- --env-file {{env_file}}
    else
        echo "Fetching rollup config with features: {{features}}"
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release --features {{features}} -- --env-file {{env_file}}
    fi
    
    # Load environment variables
    source {{env_file}}

    # cd into contracts directory
    cd contracts

    # forge install
    forge install
    
    # Run the forge upgrade script
    
    ENV_VARS="L2OO_ADDRESS=$L2OO_ADDRESS"
    if [ -n "${EXECUTE_UPGRADE_CALL:-}" ]; then ENV_VARS="$ENV_VARS EXECUTE_UPGRADE_CALL=$EXECUTE_UPGRADE_CALL"; fi
    if [ -n "${ADMIN_PK:-}" ]; then ENV_VARS="$ENV_VARS ADMIN_PK=$ADMIN_PK"; fi
    if [ -n "${DEPLOY_PK:-}" ]; then ENV_VARS="$ENV_VARS DEPLOY_PK=$DEPLOY_PK"; fi

    
    
    VERIFY_FLAGS=""
    if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
        VERIFY_FLAGS="--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY"
    fi

    if [ "${EXECUTE_UPGRADE_CALL:-true}" = "false" ]; then
        env $ENV_VARS forge script script/validity/OPSuccinctUpgrader.s.sol:OPSuccinctUpgrader \
            --rpc-url $L1_RPC \
            --private-key $PRIVATE_KEY
    else
        env $ENV_VARS forge script script/validity/OPSuccinctUpgrader.s.sol:OPSuccinctUpgrader \
            --rpc-url $L1_RPC \
            --private-key $PRIVATE_KEY \
            $VERIFY_FLAGS \
            --broadcast
    fi

deploy-dispute-game-factory env_file=".env":
    #!/usr/bin/env bash
    set -euo pipefail
    
    # Load environment variables
    source {{env_file}}

    # Check if required environment variables are set.
    if [ -z "${L2OO_ADDRESS:-}" ]; then
        echo "Error: L2OO_ADDRESS environment variable is not set"
        exit 1
    fi
    if [ -z "${PROPOSER_ADDRESSES:-}" ]; then
        echo "Error: PROPOSER_ADDRESSES environment variable is not set"
        exit 1
    fi

    # cd into contracts directory
    cd contracts

    # forge install
    forge install

    VERIFY=""
    if [ -n "$ETHERSCAN_API_KEY" ]; then
      VERIFY="--verify --verifier etherscan --etherscan-api-key $ETHERSCAN_API_KEY"
    fi
    
    # Run the forge deployment script
    env L2OO_ADDRESS=$L2OO_ADDRESS \
        PROPOSER_ADDRESSES=$PROPOSER_ADDRESSES \
        forge script script/validity/OPSuccinctDGFDeployer.s.sol:OPSuccinctDFGDeployer \
        --rpc-url $L1_RPC \
        --private-key $PRIVATE_KEY \
        --broadcast \
        $VERIFY

# Add a new OpSuccinctConfig to the L2 Output Oracle
add-config config_name env_file=".env" *features='':
    #!/usr/bin/env bash
    set -euo pipefail
    
    # First fetch rollup config using the env file
    if [ -z "{{features}}" ]; then
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release -- --env-file {{env_file}}
    else
        echo "Fetching rollup config with features: {{features}}"
        RUST_LOG=info cargo run --bin fetch-l2oo-config --release --features {{features}} -- --env-file {{env_file}}
    fi
    
    # Load environment variables
    source {{env_file}}

    # cd into contracts directory
    cd contracts

    # forge install
    forge install
    
    # Run the forge script to add config
    env L2OO_ADDRESS="$L2OO_ADDRESS" \
        ${EXECUTE_UPGRADE_CALL:+EXECUTE_UPGRADE_CALL="$EXECUTE_UPGRADE_CALL"} \
        ${ADMIN_PK:+ADMIN_PK="$ADMIN_PK"} \
        ${DEPLOY_PK:+DEPLOY_PK="$DEPLOY_PK"} \
        forge script script/validity/OPSuccinctParameterUpdater.s.sol:OPSuccinctParameterUpdater \
        --sig "addConfig(string)" "{{config_name}}" \
        --rpc-url $L1_RPC \
        --private-key $PRIVATE_KEY \
        --broadcast

# Remove an OpSuccinctConfig from the L2 Output Oracle  
remove-config config_name env_file=".env":
    #!/usr/bin/env bash
    set -euo pipefail
    
    # Load environment variables
    source {{env_file}}

    # cd into contracts directory
    cd contracts

    # forge install
    forge install
    
    # Run the forge script to remove config
    env L2OO_ADDRESS="$L2OO_ADDRESS" \
        ${EXECUTE_UPGRADE_CALL:+EXECUTE_UPGRADE_CALL="$EXECUTE_UPGRADE_CALL"} \
        ${ADMIN_PK:+ADMIN_PK="$ADMIN_PK"} \
        ${DEPLOY_PK:+DEPLOY_PK="$DEPLOY_PK"} \
        forge script script/validity/OPSuccinctParameterUpdater.s.sol:OPSuccinctParameterUpdater \
        --sig "removeConfig(string)" "{{config_name}}" \
        --rpc-url $L1_RPC \
        --private-key $PRIVATE_KEY \
        --broadcast

# Generate verification key hashes for all DA variants.
vkeys:
    #!/usr/bin/env bash
    set -euo pipefail

    echo "Generating verification key hashes..."
    echo ""

    # Ethereum DA
    ETH_OUTPUT=$(RUST_LOG=error cargo run --release --bin config 2>&1)
    ETH_RANGE=$(echo "$ETH_OUTPUT" | grep "Range Verification Key Hash" | awk '{print $NF}')
    AGG_KEY=$(echo "$ETH_OUTPUT" | grep "Aggregation Verification Key Hash" | awk '{print $NF}')

    # EigenDA
    EIGEN_OUTPUT=$(RUST_LOG=error cargo run --release --bin config --features eigenda 2>&1)
    EIGEN_RANGE=$(echo "$EIGEN_OUTPUT" | grep "Range Verification Key Hash" | awk '{print $NF}')
    EIGEN_AGG=$(echo "$EIGEN_OUTPUT" | grep "Aggregation Verification Key Hash" | awk '{print $NF}')

    # AltDA
    ALTDA_OUTPUT=$(RUST_LOG=error cargo run --release --bin config --features altda 2>&1)
    ALTDA_RANGE=$(echo "$ALTDA_OUTPUT" | grep "Range Verification Key Hash" | awk '{print $NF}')
    ALTDA_AGG=$(echo "$ALTDA_OUTPUT" | grep "Aggregation Verification Key Hash" | awk '{print $NF}')

    # All DA modes must use the same aggregation key for the shared row below.
    if [[ "$AGG_KEY" != "$EIGEN_AGG" || "$AGG_KEY" != "$ALTDA_AGG" ]]; then
        echo "Aggregation verification keys differ across DA modes." >&2
        exit 1
    fi

    echo "## Verification Key Hashes"
    echo ""
    echo "| Program | Verification Key Hash |"
    echo "|--------|------------------------|"
    echo "| Ethereum DA Range Verification Key | **$ETH_RANGE** |"
    echo "| EigenDA Range Verification Key | **$EIGEN_RANGE** |"
    echo "| AltDA Range Verification Key | **$ALTDA_RANGE** |"
    echo "| Aggregation Verification Key | **$AGG_KEY** |"

# Build all ELF files.
build-elfs: build-range-elfs build-agg-elf

# Build ELF files for range programs.
build-range-elfs:
    #!/usr/bin/env bash
    set -euo pipefail

    cd programs/range/ethereum
    ~/.sp1/bin/cargo-prove prove build --elf-name range-elf-embedded --docker --tag v6.10.0 --output-directory ../../../elf

    cd ../eigenda
    ~/.sp1/bin/cargo-prove prove build --elf-name eigenda-range-elf-embedded --docker --tag v6.10.0 --output-directory ../../../elf

# Build ELF file for aggregation program.
build-agg-elf:
    #!/usr/bin/env bash
    set -euo pipefail

    cd programs/aggregation
    ~/.sp1/bin/cargo-prove prove build --elf-name aggregation-elf --docker --tag v6.10.0 --output-directory ../../elf

# Run all unit tests except for the specified ones.
audit-forkdiff:
    #!/usr/bin/env bash
    set -euo pipefail
    outpath=audits/audit-forkdiff.html

    docker run --rm \
        --mount src=$(pwd),target=/host-pwd,type=bind \
        --platform linux/amd64 \
        protolambda/forkdiff:latest \
        -repo /host-pwd/ -fork /host-pwd/audits/audit-forkdiff.yaml -out /host-pwd/$outpath

    echo "Audit forkdiff written to $outpath"

# Compare both checkouts against the same finalized local Sysgo input.
cycle-count-diff BASE:
   cd tests && CYCLE_COUNT_BASE_DIR="{{absolute_path(BASE)}}" just rust-tests cycle-count

# Run workspace tests against local Sysgo nodes.
tests:
   cd tests && just rust-tests workspace

# Run workspace tests against RPCs supplied through the environment.
# The bundle build script otherwise reuses an archive from before a version change.
tests-rpc:
   cargo clean --release -p postgresql_embedded
   cargo t --release \
    -- \
    --skip test_cycle_count_diff \
    --skip test_post_to_github \
    --skip execute_batch \

# Run fault-proof integration tests against local Sysgo nodes.
# target: test file (integration, sync, etc.)
# da selects the Rust feature; local nodes use Ethereum DA.
fp-integration-tests target="integration" da="ethereum":
  cd tests && just rust-tests fault-proof {{target}} {{da}}

# Run the same Rust tests against RPCs supplied through the environment.
fp-integration-tests-rpc target="integration" da="ethereum":
  cd fault-proof && cargo t --test {{target}} --release --features integration,{{da}} -- --test-threads=1 --nocapture

# Run DA-specific host utility tests
# da: ethereum, eigenda
da-integration-tests da="ethereum":
    #!/usr/bin/env bash
    set -euo pipefail

    # EigenDA tests require SRS file - create symlink if needed
    if [ "{{da}}" = "eigenda" ] && [ ! -e "utils/eigenda/host/resources" ]; then
        if [ ! -d "resources" ]; then
            echo "Error: resources/ directory not found. Run from workspace root."
            exit 1
        fi
        ln -sf ../../../resources utils/eigenda/host/resources
        echo "Created symlink: utils/eigenda/host/resources -> resources/"
    fi

    cargo t -p op-succinct-{{da}}-host-utils --features integration --release -- --test-threads=1 --nocapture

forge-build *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail

    cd contracts

    forge build {{ARGS}}

    # Forge build compiles only the src/ graph; the scripts/ graph is compiled by `forge script`.
    # On the first invocation, `forge script` may compile a small set of dependencies.
    # To avoid paying this cost in every CI test, we pre‑warm the script cache once here.
    #
    # Notes:
    # - A single `forge script <any script> --skip-simulation` is sufficient to compile the script
    #   dependency graph into the cache.
    forge script "script/validity/DeployMockVerifier.s.sol" \
    --skip "/**/test/**" \
    --sig "idonotexist()" \
    --skip-simulation \
    2>/dev/null || true

# Run cost estimation over a recent range of local L2 blocks.
cost-estimator-test:
  cd tests && just rust-tests cost-estimator

# Run the same estimator command against RPCs supplied through the environment.
cost-estimator-rpc:
  cargo run --bin cost-estimator --release -- --rolling
