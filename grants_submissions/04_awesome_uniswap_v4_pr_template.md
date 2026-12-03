# Pull Request Template: Add LiquidityShield v4 Hook & Quantitative Monograph Series (`Papers I–V`)

## Summary
Adds **LiquidityShield v4** (`LiquidityShieldV4Hook` + `AdaptiveFeeHookVerifier`) and its five-part peer-verifiable mathematical monograph series (`Papers I–V`) to the registry.

### Entry Details
- **Name:** LiquidityShield v4 Hook
- **Category:** Dynamic Fee Hooks / LVR Mitigation / Non-Custodial Liquidity Defense
- **License:** MIT (Contracts & Verifiers) · CC-BY-4.0 (Monographs)
- **Repository:** https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook
- **Interactive Research Hub:** https://liquidityshield.io/research/
- **Contact:** `research@liquidityshield.io`

### Verified Ethereum Mainnet Deployment (Chain ID `1`)
- **`LiquidityShieldV4Hook` (`0x00C4`):** `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`
- **`AdaptiveFeeHookVerifier`:** `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`

### Security & Empirical Highlights
- **Zero Principal Custody (`INV-01`):** Only `BEFORE_SWAP_FLAG | AFTER_SWAP_FLAG | AFTER_SWAP_RETURNS_DELTA_FLAG` (`0x00C4`) enabled; all liquidity/donate callbacks revert with `HookNotImplemented()`.
- **Non-Reverting Liveness (`INV-05`):** Malformed or expired `hookData` triggers `DefensiveFeeFallbackTriggered` and settles cleanly at `defaultPoolFeeBps`.
- **Verification:** `348 / 348` Foundry tests passing (`32,768` stateful invariant calls, `0` reverts); Slither `v0.11.6` (`0 High / 0 Medium`); `7,281,940` certified empirical events across `Papers I–V` ([Zenodo `10.5281/zenodo.24729226`](https://doi.org/10.5281/zenodo.24729226), [`10.5281/zenodo.24789599`](https://doi.org/10.5281/zenodo.24789599), [`10.5281/zenodo.24790595`](https://doi.org/10.5281/zenodo.24790595)).

### Suggested Registry Line
```markdown
- [LiquidityShield v4](https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook) — Non-custodial, EIP-712 bounded dynamic fee hook (`0x00C4`) for atomic LVR suppression (`99.638%` L2 toxic basis contraction), backed by 348 passing Foundry suites and 5 peer-verifiable monographs ([Research](https://liquidityshield.io/research/)).
```
