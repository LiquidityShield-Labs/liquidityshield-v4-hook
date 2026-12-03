# Contributing to `liquidityshield-v4-hook`

Thank you for your interest in contributing to LiquidityShield Labs' public Uniswap v4 hook repository.

## Guardrails

1. **Verified Mainnet Contracts Are Immutable**:
   - Do **not** modify `contracts/src/LiquidityShieldV4Hook.sol` or `contracts/src/AdaptiveFeeHookVerifier.sol`. Both files are exact Sourcify/Etherscan matches for the live Ethereum Mainnet deployments (`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` and `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`).
2. **Zero Proprietary Exposure**:
   - Never commit private keys, API tokens, RPC credentials, or internal off-chain engine source code.
3. **Formatting & Verification Standards**:
   - All Solidity tests, scripts, and interfaces must pass `forge fmt --check`.
   - All Foundry tests, invariant suites, and gas snapshots must pass before submitting a pull request.

## Local Development Workflow

```bash
cd contracts
forge fmt --check
forge build --sizes
forge test -vvv
forge snapshot --check
```

## Reporting Issues & Security Disclosures

- For non-security bugs, documentation improvements, or additional Foundry invariant tests, open a GitHub issue or pull request.
- For security vulnerabilities, follow [`SECURITY.md`](SECURITY.md) and contact `research@liquidityshield.io` privately.
