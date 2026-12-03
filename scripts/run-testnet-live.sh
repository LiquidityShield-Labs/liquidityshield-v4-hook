#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# LiquidityShield v4 Hook — One-Command Public Testnet Runner ($0 Cost)
# ==============================================================================
# Usage:
#   bash scripts/run-testnet-live.sh --dry-run [--network base-sepolia|arbitrum-sepolia]
#   bash scripts/run-testnet-live.sh --live    [--network base-sepolia|arbitrum-sepolia]
# ==============================================================================

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Ensure POSIX + Foundry binaries are discoverable across Linux, macOS, and Git Bash on Windows
for candidate in \
  "/usr/bin" \
  "/bin" \
  "$HOME/.foundry/bin" \
  "/c/Users/${USERNAME:-${USER:-}}/\.foundry/bin" \
  "/cygdrive/c/Users/${USERNAME:-${USER:-}}/\.foundry/bin" \
  "/c/Program Files/nodejs" \
  "/cygdrive/c/Program Files/nodejs"; do
  clean_dir="${candidate//\\/}"
  if [[ -d "$clean_dir" && ":$PATH:" != *":$clean_dir:"* ]]; then
    export PATH="$clean_dir:$PATH"
  fi
done

MODE=""
CLI_NETWORK=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      MODE="dry-run"
      shift
      ;;
    --live)
      MODE="live"
      shift
      ;;
    --network)
      CLI_NETWORK="${2:-}"
      shift 2
      ;;
    -h|--help)
      echo "Usage: bash scripts/run-testnet-live.sh [--dry-run | --live] [--network base-sepolia|arbitrum-sepolia]"
      exit 0
      ;;
    *)
      echo "Error: Unknown argument '$1'" >&2
      echo "Usage: bash scripts/run-testnet-live.sh [--dry-run | --live] [--network base-sepolia|arbitrum-sepolia]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$MODE" ]]; then
  echo "Error: Specify either --dry-run or --live" >&2
  exit 1
fi

# Load .env safely (stripping CR if edited on Windows)
if [[ -f "$REPO_ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1090
  source <(tr -d '\r' < "$REPO_ROOT/.env")
  set +a
fi

TARGET_NETWORK="${CLI_NETWORK:-${NETWORK:-base-sepolia}}"

case "$TARGET_NETWORK" in
  base-sepolia)
    CHAIN_ID="84532"
    TARGET_RPC_URL="${BASE_SEPOLIA_RPC_URL:-https://sepolia.base.org}"
    EXPLORER_API_KEY="${BASESCAN_API_KEY:-${ETHERSCAN_API_KEY:-}}"
    FAUCET_HINT="https://portal.cdp.coinbase.com/products/faucet or https://www.alchemy.com/faucets/base-sepolia"
    ;;
  arbitrum-sepolia)
    CHAIN_ID="421614"
    TARGET_RPC_URL="${ARBITRUM_SEPOLIA_RPC_URL:-https://sepolia-rollup.arbitrum.io/rpc}"
    EXPLORER_API_KEY="${ARBISCAN_API_KEY:-${ETHERSCAN_API_KEY:-}}"
    FAUCET_HINT="https://www.alchemy.com/faucets/arbitrum-sepolia or https://faucet.quicknode.com/arbitrum/sepolia"
    ;;
  *)
    echo "Error: Unsupported network '$TARGET_NETWORK'. Use 'base-sepolia' or 'arbitrum-sepolia'." >&2
    exit 1
    ;;
esac

for bin in forge cast anvil node; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "Error: Required tool '$bin' not found in PATH." >&2
    exit 1
  fi
done

ANVIL_PID=""
cleanup() {
  if [[ -n "$ANVIL_PID" ]]; then
    kill "$ANVIL_PID" >/dev/null 2>&1 || true
    wait "$ANVIL_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

if [[ "$MODE" == "dry-run" ]]; then
  ANVIL_PORT="${ANVIL_PORT:-8549}"
  ANVIL_URL="http://127.0.0.1:${ANVIL_PORT}"
  ANVIL_LOG="$REPO_ROOT/.anvil-dryrun.log"

  echo "[LiquidityShield] Starting local Anvil fork of $TARGET_NETWORK ($TARGET_RPC_URL) on port $ANVIL_PORT..."
  anvil --fork-url "$TARGET_RPC_URL" --port "$ANVIL_PORT" --silent >"$ANVIL_LOG" 2>&1 &
  ANVIL_PID=$!

  READY=0
  for _ in $(seq 1 30); do
    if ! kill -0 "$ANVIL_PID" >/dev/null 2>&1; then
      break
    fi
    if cast chain-id --rpc-url "$ANVIL_URL" >/dev/null 2>&1; then
      READY=1
      break
    fi
    sleep 0.5
  done

  if [[ "$READY" -ne 1 ]]; then
    echo "[LiquidityShield] Fork RPC unavailable; falling back to isolated local Anvil..."
    kill "$ANVIL_PID" >/dev/null 2>&1 || true
    wait "$ANVIL_PID" >/dev/null 2>&1 || true
    anvil --port "$ANVIL_PORT" --silent >"$ANVIL_LOG" 2>&1 &
    ANVIL_PID=$!
    for _ in $(seq 1 20); do
      if cast chain-id --rpc-url "$ANVIL_URL" >/dev/null 2>&1; then
        READY=1
        break
      fi
      sleep 0.5
    done
  fi

  if [[ "$READY" -ne 1 ]]; then
    echo "Error: Failed to start Anvil on port $ANVIL_PORT. See $ANVIL_LOG" >&2
    exit 1
  fi

  ACTIVE_CHAIN_ID="$(cast chain-id --rpc-url "$ANVIL_URL")"
  echo "[LiquidityShield] Anvil ready (Chain ID: $ACTIVE_CHAIN_ID). Running DeployAndVerifyTestnet..."

  # Use Anvil's deterministic pre-funded test key strictly for local dry-run simulation
  export PRIVATE_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
  unset ORACLE_SIGNER_PRIVATE_KEY || true

  (
    cd "$REPO_ROOT/contracts"
    forge script script/DeployAndVerifyTestnet.s.sol:DeployAndVerifyTestnet \
      --rpc-url "$ANVIL_URL" \
      --broadcast \
      -vvv
  )

  echo "[LiquidityShield] Generating docs/TESTNET_PROOF.md from broadcast artifact..."
  (
    cd "$REPO_ROOT"
    node scripts/generate-testnet-proof.mjs \
      --chain-id "$ACTIVE_CHAIN_ID" \
      --mode dry-run \
      --rpc-url "$ANVIL_URL" \
      --output docs/TESTNET_PROOF.md
  )

  echo "[LiquidityShield] Dry-run complete! All 5 scenarios passed at \$0 cost."
  exit 0
fi

# ==============================================================================
# Live Public Testnet Execution (--live)
# ==============================================================================
ANVIL_DEFAULT_PK="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
PK_VAL="${PRIVATE_KEY:-}"

if [[ -z "$PK_VAL" || "$PK_VAL" == "0xYOUR_FUNDED_TESTNET_PRIVATE_KEY_HERE" ]]; then
  echo "Error: PRIVATE_KEY is not configured. Copy .env.example to .env and set a funded testnet PRIVATE_KEY." >&2
  exit 1
fi

if [[ "$PK_VAL" != 0x* ]]; then
  PK_VAL="0x${PK_VAL}"
fi

if [[ "$PK_VAL" == "$ANVIL_DEFAULT_PK" ]]; then
  echo "Error: Refusing to broadcast --live with Anvil's public default private key." >&2
  exit 1
fi

export PRIVATE_KEY="$PK_VAL"

DEPLOYER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY")"
BALANCE_WEI="$(cast balance "$DEPLOYER_ADDR" --rpc-url "$TARGET_RPC_URL")"

echo "[LiquidityShield] Target Network : $TARGET_NETWORK (Chain ID $CHAIN_ID)"
echo "[LiquidityShield] Deployer Wallet: $DEPLOYER_ADDR"
echo "[LiquidityShield] Wallet Balance : $BALANCE_WEI wei"

if [[ "$BALANCE_WEI" == "0" ]]; then
  echo "Error: Deployer wallet $DEPLOYER_ADDR has 0 testnet ETH on $TARGET_NETWORK." >&2
  echo "Request free faucet ETH from: $FAUCET_HINT" >&2
  exit 1
fi

VERIFY_FLAGS=()
if [[ -n "$EXPLORER_API_KEY" ]]; then
  VERIFY_FLAGS=(--verify --etherscan-api-key "$EXPLORER_API_KEY")
fi

(
  cd "$REPO_ROOT/contracts"
  forge script script/DeployAndVerifyTestnet.s.sol:DeployAndVerifyTestnet \
    --rpc-url "$TARGET_RPC_URL" \
    --broadcast \
    "${VERIFY_FLAGS[@]}" \
    -vvv
)

echo "[LiquidityShield] Generating live proof at docs/TESTNET_PROOF.md..."
(
  cd "$REPO_ROOT"
  node scripts/generate-testnet-proof.mjs \
    --chain-id "$CHAIN_ID" \
    --mode live \
    --rpc-url "$TARGET_RPC_URL" \
    --output docs/TESTNET_PROOF.md
)

echo "[LiquidityShield] Live public testnet verification complete! See docs/TESTNET_PROOF.md."
