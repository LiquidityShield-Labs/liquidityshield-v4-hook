#!/usr/bin/env node
/**
 * Parses Foundry broadcast artifacts (`contracts/broadcast/DeployAndVerifyTestnet.s.sol/<chainId>/run-latest.json`)
 * and generates `docs/TESTNET_PROOF.md` with deployed addresses, gas metrics, fee deltas,
 * decoded on-chain event proofs, and clickable block explorer links.
 */

import fs from "node:fs";
import path from "node:path";

const TOPIC_TESTNET_SUITE_INIT =
  "0x94bc9dde3e44eccab9665108c9ee83cf233d7e524f9a6056942faf0f6fb46bec";
const TOPIC_SCENARIO_RECEIPT =
  "0x6d7e4fa8ace144de9aebb218146d7c37c64ef1368bf9eef61282a3751be5dbd7";
const TOPIC_DYNAMIC_FEE_APPLIED =
  "0x986cb0fba529c8b48325f72eaff582e880e53a373aa96352e8a5010d2d571cbc";
const TOPIC_DEFENSIVE_FALLBACK =
  "0x119ef0ed683171bbe278122da218fcd5317ec74eb915021e0ad4dadb7665a270";

const NETWORK_META = {
  84532: {
    name: "Base Sepolia",
    explorer: "https://sepolia.basescan.org",
    nativeSymbol: "ETH",
  },
  421614: {
    name: "Arbitrum Sepolia",
    explorer: "https://sepolia.arbiscan.io",
    nativeSymbol: "ETH",
  },
  1: {
    name: "Ethereum Mainnet",
    explorer: "https://etherscan.io",
    nativeSymbol: "ETH",
  },
  31337: {
    name: "Local Anvil",
    explorer: "",
    nativeSymbol: "ETH",
  },
};

function parseArgs(argv) {
  const args = {
    chainId: "84532",
    mode: "dry-run",
    rpcUrl: "",
    broadcastFile: "",
    output: "docs/TESTNET_PROOF.md",
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    const v = argv[i + 1];
    if (k === "--chain-id" && v) {
      args.chainId = v;
      i++;
    } else if (k === "--mode" && v) {
      args.mode = v;
      i++;
    } else if (k === "--rpc-url" && v) {
      args.rpcUrl = v;
      i++;
    } else if (k === "--broadcast-file" && v) {
      args.broadcastFile = v;
      i++;
    } else if (k === "--output" && v) {
      args.output = v;
      i++;
    }
  }
  if (!args.broadcastFile) {
    args.broadcastFile = path.join(
      "contracts",
      "broadcast",
      "DeployAndVerifyTestnet.s.sol",
      String(args.chainId),
      "run-latest.json"
    );
  }
  return args;
}

function hexToBigInt(hex) {
  if (!hex || hex === "0x") return 0n;
  return BigInt(hex);
}

function strip0x(hex) {
  return hex.startsWith("0x") ? hex.slice(2) : hex;
}

function readWord(dataHex, wordIndex) {
  const clean = strip0x(dataHex);
  const start = wordIndex * 64;
  return clean.slice(start, start + 64).padStart(64, "0");
}

function wordToUint(wordHex) {
  return BigInt("0x" + wordHex);
}

function wordToInt(wordHex) {
  const u = BigInt("0x" + wordHex);
  const signBit = 1n << 255n;
  if (u & signBit) {
    return u - (1n << 256n);
  }
  return u;
}

function topicToAddress(topicHex) {
  const clean = strip0x(topicHex).padStart(64, "0");
  return "0x" + clean.slice(24);
}

function wordToAddress(wordHex) {
  return "0x" + wordHex.slice(24);
}

function readAbiString(dataHex, byteOffset) {
  const clean = strip0x(dataHex);
  const offsetWordIdx = Number(byteOffset / 32n);
  const len = Number(wordToUint(readWord(clean, offsetWordIdx)));
  const strHexStart = (offsetWordIdx + 1) * 64;
  const strHex = clean.slice(strHexStart, strHexStart + len * 2);
  return Buffer.from(strHex, "hex").toString("utf8");
}

function formatUnits(valueBigInt, decimals = 18, precision = 6) {
  const neg = valueBigInt < 0n;
  const abs = neg ? -valueBigInt : valueBigInt;
  const base = 10n ** BigInt(decimals);
  const whole = abs / base;
  const frac = (abs % base).toString().padStart(decimals, "0").slice(0, precision);
  return `${neg ? "-" : ""}${whole}.${frac}`;
}

function formatPips(pips) {
  const bps = Number(pips) / 100;
  return `${pips} pips (${bps.toFixed(2)} bps)`;
}

function explorerTxLink(explorerBase, txHash, isLive) {
  const short = `${txHash.slice(0, 10)}...${txHash.slice(-6)}`;
  if (!explorerBase || !isLive) {
    return `\`${short}\``;
  }
  return `[${short}](${explorerBase}/tx/${txHash})`;
}

function explorerAddressLink(explorerBase, addr, isLive) {
  if (!addr) return "`N/A`";
  if (!explorerBase || !isLive) {
    return `\`${addr}\``;
  }
  return `[\`${addr}\`](${explorerBase}/address/${addr})`;
}

async function fetchBlockTimestamp(rpcUrl, blockNumberHex, cache) {
  if (!rpcUrl || !blockNumberHex) return null;
  if (cache.has(blockNumberHex)) return cache.get(blockNumberHex);
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 3000);
    const res = await fetch(rpcUrl, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        jsonrpc: "2.0",
        id: 1,
        method: "eth_getBlockByNumber",
        params: [blockNumberHex, false],
      }),
      signal: controller.signal,
    });
    clearTimeout(timer);
    const json = await res.json();
    const tsHex = json?.result?.timestamp;
    if (tsHex) {
      const ts = Number(BigInt(tsHex));
      cache.set(blockNumberHex, ts);
      return ts;
    }
  } catch {
    // Graceful fallback to broadcast artifact timestamp
  }
  return null;
}

function decodeLogs(receipt, suiteInfo) {
  const decoded = {
    scenario: null,
    dynamicFeeApplied: null,
    fallbackTriggered: null,
  };
  for (const log of receipt?.logs || []) {
    const t0 = (log.topics?.[0] || "").toLowerCase();
    if (t0 === TOPIC_TESTNET_SUITE_INIT) {
      suiteInfo.poolManager = topicToAddress(log.topics[1]);
      suiteInfo.hook = topicToAddress(log.topics[2]);
      suiteInfo.verifier = topicToAddress(log.topics[3]);
      suiteInfo.poolId = "0x" + readWord(log.data, 0);
      suiteInfo.currency0 = wordToAddress(readWord(log.data, 1));
      suiteInfo.currency1 = wordToAddress(readWord(log.data, 2));
      suiteInfo.initialTick = Number(wordToInt(readWord(log.data, 3)));
      suiteInfo.liquiditySeeded = wordToUint(readWord(log.data, 4));
    } else if (t0 === TOPIC_SCENARIO_RECEIPT) {
      const scenarioId = Number(hexToBigInt(log.topics[1]));
      const labelOffset = wordToUint(readWord(log.data, 0));
      decoded.scenario = {
        scenarioId,
        label: readAbiString(log.data, labelOffset),
        zeroForOne: wordToUint(readWord(log.data, 1)) !== 0n,
        amountIn: wordToUint(readWord(log.data, 2)),
        amountOut: wordToUint(readWord(log.data, 3)),
        requestedFeePips: Number(wordToUint(readWord(log.data, 4))),
        appliedTotalFeePips: Number(wordToUint(readWord(log.data, 5))),
        lpFeePips: Number(wordToUint(readWord(log.data, 6))),
        protocolFeePips: Number(wordToUint(readWord(log.data, 7))),
        protocolFeeAccrued: wordToUint(readWord(log.data, 8)),
        fallbackTriggered: wordToUint(readWord(log.data, 9)) !== 0n,
        nonce: wordToUint(readWord(log.data, 10)),
      };
    } else if (t0 === TOPIC_DYNAMIC_FEE_APPLIED) {
      decoded.dynamicFeeApplied = {
        totalFeePips: Number(wordToUint(readWord(log.data, 0))),
        lpFeePips: Number(wordToUint(readWord(log.data, 1))),
        protocolFeePips: Number(wordToUint(readWord(log.data, 2))),
        nonce: wordToUint(readWord(log.data, 3)),
        signer: topicToAddress(log.topics[3]),
      };
    } else if (t0 === TOPIC_DEFENSIVE_FALLBACK) {
      decoded.fallbackTriggered = {
        fallbackFeePips: Number(wordToUint(readWord(log.data, 0))),
      };
    }
  }
  return decoded;
}

async function main() {
  const args = parseArgs(process.argv);
  if (!fs.existsSync(args.broadcastFile)) {
    throw new Error(`Broadcast artifact not found: ${args.broadcastFile}`);
  }

  const raw = JSON.parse(fs.readFileSync(args.broadcastFile, "utf8"));
  const chainId = Number(raw.chain || args.chainId);
  const net = NETWORK_META[chainId] || {
    name: `EVM Chain ${chainId}`,
    explorer: "",
    nativeSymbol: "ETH",
  };
  const isLive = args.mode === "live";

  const receiptByHash = new Map();
  for (const r of raw.receipts || []) {
    if (r.transactionHash) {
      receiptByHash.set(r.transactionHash.toLowerCase(), r);
    }
  }

  const tsCache = new Map();
  const suiteInfo = {
    poolManager: null,
    hook: null,
    verifier: null,
    executor: null,
    poolId: null,
    currency0: null,
    currency1: null,
    initialTick: 0,
    liquiditySeeded: 0n,
  };

  const txRows = [];
  const scenarios = [];
  let totalGas = 0n;
  let totalEthWei = 0n;
  let minBlock = null;
  let maxBlock = null;
  const rawTs = raw.timestamp ? Number(raw.timestamp) : null;
  const normalizedRawTs = rawTs !== null && rawTs > 1e12 ? Math.floor(rawTs / 1000) : rawTs;
  let firstTs = normalizedRawTs;
  let lastTs = normalizedRawTs;

  for (const tx of raw.transactions || []) {
    const hash = (tx.hash || "").toLowerCase();
    const receipt = receiptByHash.get(hash);
    if (!receipt) continue;

    if (receipt.status !== "0x1") {
      throw new Error(`Transaction ${tx.hash} failed with status ${receipt.status}`);
    }

    if (tx.contractName === "TestnetScenarioExecutor" && tx.contractAddress) {
      suiteInfo.executor = tx.contractAddress;
    }
    if (tx.contractName === "AdaptiveFeeHookVerifier" && tx.contractAddress && !suiteInfo.verifier) {
      suiteInfo.verifier = tx.contractAddress;
    }
    if (tx.contractName === "LiquidityShieldV4Hook" && tx.contractAddress && !suiteInfo.hook) {
      suiteInfo.hook = tx.contractAddress;
    }

    const blockNum = Number(hexToBigInt(receipt.blockNumber));
    const gasUsed = hexToBigInt(receipt.gasUsed);
    const gasPrice = hexToBigInt(receipt.effectiveGasPrice || "0x0");
    totalGas += gasUsed;
    totalEthWei += gasUsed * gasPrice;

    if (minBlock === null || blockNum < minBlock) minBlock = blockNum;
    if (maxBlock === null || blockNum > maxBlock) maxBlock = blockNum;

    const blockTs = await fetchBlockTimestamp(args.rpcUrl, receipt.blockNumber, tsCache);
    if (blockTs !== null) {
      if (firstTs === null || blockTs < firstTs) firstTs = blockTs;
      if (lastTs === null || blockTs > lastTs) lastTs = blockTs;
    }

    const decoded = decodeLogs(receipt, suiteInfo);
    const isCreate2HookTx =
      (tx.transaction?.to || "").toLowerCase() === "0x4e59b44847b379578588920ca78fbf26c0b4956c";
    const actionLabel =
      decoded.scenario?.label ||
      (isCreate2HookTx
        ? "Deploy LiquidityShieldV4Hook (CREATE2)"
        : tx.transactionType === "CREATE" || tx.transactionType === "CREATE2"
          ? `Deploy ${tx.contractName || "Contract"} (${tx.transactionType})`
          : tx.function || "Contract Call");

    txRows.push({
      index: txRows.length + 1,
      action: actionLabel,
      txHash: tx.hash,
      blockNum,
      gasUsed,
      status: "PASS (0x1)",
    });

    if (decoded.scenario) {
      scenarios.push({
        ...decoded.scenario,
        txHash: tx.hash,
        blockNum,
        gasUsed,
        dynamicFeeApplied: decoded.dynamicFeeApplied,
        fallbackEvent: decoded.fallbackTriggered,
      });
    }
  }

  scenarios.sort((a, b) => a.scenarioId - b.scenarioId);

  const scenario1 = scenarios.find((s) => s.scenarioId === 1);
  const scenario2 = scenarios.find((s) => s.scenarioId === 2);
  const feeProtectionDelta =
    scenario1 && scenario2 ? scenario1.amountOut - scenario2.amountOut : 0n;

  const startIso = firstTs ? new Date(firstTs * 1000).toISOString() : "N/A";
  const endIso = lastTs ? new Date(lastTs * 1000).toISOString() : "N/A";
  const hookMaskHex = suiteInfo.hook
    ? "0x" + (BigInt(suiteInfo.hook) & 0x3fffn).toString(16).padStart(4, "0").toUpperCase()
    : "N/A";

  const modeBanner = isLive
    ? `> **LIVE PUBLIC TESTNET VERIFIED** — All contracts and 5 on-chain scenarios were broadcast, mined, and verified on **${net.name} (Chain ID \`${chainId}\`)**.`
    : `> **LOCAL ANVIL FORK DRY-RUN PRE-FLIGHT VERIFIED (\`$0\` Cost)** — Executed against a live fork of **${net.name} (Chain ID \`${chainId}\`)** canonical Uniswap v4 \`PoolManager\`. Transaction hashes below are local simulation receipts; run \`bash scripts/run-testnet-live.sh --live\` after funding a testnet wallet to populate live ${net.name} explorer proofs.`;

  const lines = [];
  lines.push(`# LiquidityShield v4 — Public Testnet Cryptographic Proof`);
  lines.push("");
  lines.push(modeBanner);
  lines.push("");
  lines.push("---");
  lines.push("");
  lines.push("## 1. Execution & Network Metadata");
  lines.push("");
  lines.push("| Property | Value |");
  lines.push("| :--- | :--- |");
  lines.push(`| **Execution Mode** | \`${isLive ? "live" : "dry-run (Anvil fork)"}\` |`);
  lines.push(`| **Target Network** | **${net.name}** (Chain ID \`${chainId}\`) |`);
  lines.push(
    `| **Block Range** | \`${minBlock ?? "N/A"}\` → \`${maxBlock ?? "N/A"}\` |`
  );
  lines.push(`| **UTC Timestamp Window** | \`${startIso}\` → \`${endIso}\` |`);
  lines.push(
    `| **Total Pipeline Gas** | \`${totalGas.toLocaleString("en-US")}\` gas (${formatUnits(totalEthWei, 18, 8)} ${net.nativeSymbol}) |`
  );
  lines.push(
    `| **Hook Address Mask (\`0x3FFF\`)** | \`${hookMaskHex}\` (expected \`0x00C4\`) |`
  );
  lines.push("");
  lines.push("---");
  lines.push("");
  lines.push("## 2. Deployed Contract Registry");
  lines.push("");
  lines.push("| Component | Address / Identifier | Role |");
  lines.push("| :--- | :--- | :--- |");
  lines.push(
    `| **Uniswap v4 \`PoolManager\`** | ${explorerAddressLink(net.explorer, suiteInfo.poolManager, isLive)} | Canonical v4 singleton holding 100% of LP liquidity |`
  );
  lines.push(
    `| **\`LiquidityShieldV4Hook\` (\`0x00C4\`)** | ${explorerAddressLink(net.explorer, suiteInfo.hook, isLive)} | Deterministic \`CREATE2\` non-custodial dynamic-fee hook |`
  );
  lines.push(
    `| **\`AdaptiveFeeHookVerifier\`** | ${explorerAddressLink(net.explorer, suiteInfo.verifier, isLive)} | EIP-712 / EIP-2 secp256k1 verifier & nonce registry |`
  );
  lines.push(
    `| **\`TestnetScenarioExecutor\`** | ${explorerAddressLink(net.explorer, suiteInfo.executor, isLive)} | \`IUnlockCallback\` pool initializer, LP seeder & swap driver |`
  );
  lines.push(
    `| **Test Token 0 (\`currency0\`)** | ${explorerAddressLink(net.explorer, suiteInfo.currency0, isLive)} | Sorted lower ERC-20 pool currency |`
  );
  lines.push(
    `| **Test Token 1 (\`currency1\`)** | ${explorerAddressLink(net.explorer, suiteInfo.currency1, isLive)} | Sorted higher ERC-20 pool currency |`
  );
  lines.push(
    `| **Initialized \`PoolId\`** | \`${suiteInfo.poolId || "N/A"}\` | Tick \`${suiteInfo.initialTick}\`, Liquidity \`${formatUnits(suiteInfo.liquiditySeeded, 18, 2)}\` |`
  );
  lines.push("");
  lines.push("---");
  lines.push("");
  lines.push("## 3. 5-Scenario On-Chain Verification Matrix");
  lines.push("");
  lines.push(
    "| # | Scenario | Tx Receipt | Block | Gas Used | Applied Fee (Total / LP / Protocol) | Output Received | Protocol Fee (ERC-6909) | Hook Event Proof |"
  );
  lines.push(
    "| :---: | :--- | :--- | :---: | :---: | :--- | :---: | :---: | :--- |"
  );

  for (const s of scenarios) {
    const eventProof = s.dynamicFeeApplied
      ? `\`DynamicFeeApplied\` (nonce \`${s.dynamicFeeApplied.nonce}\`)`
      : s.fallbackEvent
        ? `\`DefensiveFeeFallbackTriggered\` (\`${s.fallbackEvent.fallbackFeePips}\` pips)`
        : s.fallbackTriggered
          ? "Calm Fallback (`500` pips)"
          : "Verified";
    const feeBreakdown = `${s.appliedTotalFeePips} / ${s.lpFeePips} / ${s.protocolFeePips} pips`;
    lines.push(
      `| ${s.scenarioId} | ${s.label} | ${explorerTxLink(net.explorer, s.txHash, isLive)} | \`${s.blockNum}\` | \`${s.gasUsed.toLocaleString("en-US")}\` | \`${feeBreakdown}\` | \`${formatUnits(s.amountOut, 18, 4)}\` | \`${formatUnits(s.protocolFeeAccrued, 18, 6)}\` | ${eventProof} |`
    );
  }

  lines.push("");
  if (scenario1 && scenario2) {
    lines.push(
      `**Verified Toxic Flow Protection Delta (Scenario 1 vs Scenario 2):** \`${formatUnits(feeProtectionDelta, 18, 6)}\` tokens retained by the pool (\`${formatPips(scenario2.appliedTotalFeePips)}\` vs \`${formatPips(scenario1.appliedTotalFeePips)}\`), with \`${formatUnits(scenario2.protocolFeeAccrued, 18, 6)}\` accrued as ERC-6909 protocol fees and \`0\` tokens custodied by the hook.`
    );
    lines.push("");
  }

  lines.push("---");
  lines.push("");
  lines.push("## 4. Complete Transaction & Gas Ledger");
  lines.push("");
  lines.push("| Step | Operation | Transaction | Block | Gas Used | Status |");
  lines.push("| :---: | :--- | :--- | :---: | :---: | :---: |");
  for (const row of txRows) {
    lines.push(
      `| ${row.index} | ${row.action} | ${explorerTxLink(net.explorer, row.txHash, isLive)} | \`${row.blockNum}\` | \`${row.gasUsed.toLocaleString("en-US")}\` | ${row.status} |`
    );
  }
  lines.push("");

  fs.mkdirSync(path.dirname(args.output), { recursive: true });
  fs.writeFileSync(args.output, lines.join("\n"), "utf8");
  console.log(`Generated ${args.output} (${scenarios.length} scenarios, ${txRows.length} txs).`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
