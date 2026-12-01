// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {BalanceDelta, toBalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {AdaptiveFeeHookVerifier} from "../src/AdaptiveFeeHookVerifier.sol";
import {LiquidityShieldV4Hook} from "../src/LiquidityShieldV4Hook.sol";
import {LiquidityShieldTestBase, MockPoolManager} from "./helpers/TestHarness.sol";

/// @title InvariantHandler
/// @notice Bounded stateful actor driving swaps, malformed hookData fallbacks, fee claims,
///         and governance parameter updates across `LiquidityShieldV4Hook` and `AdaptiveFeeHookVerifier`.
contract InvariantHandler is LiquidityShieldTestBase {
    using PoolIdLibrary for PoolKey;

    MockPoolManager public immutable poolManager;
    AdaptiveFeeHookVerifier public immutable verifier;
    LiquidityShieldV4Hook public immutable hook;
    address public immutable owner;
    address public immutable feeRecipient;
    address public immutable signer;

    PoolKey public dynamicPoolKey;
    bytes32 public immutable dynamicPoolId;

    uint64 public nextNonce = 1;
    uint24 public lastReturnedFeePips;
    uint256 public totalBeforeSwapReverts;
    bool public replayEverSucceeded;

    constructor(
        MockPoolManager _poolManager,
        AdaptiveFeeHookVerifier _verifier,
        LiquidityShieldV4Hook _hook,
        address _owner,
        address _feeRecipient,
        address _signer
    ) {
        poolManager = _poolManager;
        verifier = _verifier;
        hook = _hook;
        owner = _owner;
        feeRecipient = _feeRecipient;
        signer = _signer;

        dynamicPoolKey = PoolKey({
            currency0: Currency.wrap(address(0x1111)),
            currency1: Currency.wrap(address(0x2222)),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 10,
            hooks: IHooks(address(_hook))
        });
        dynamicPoolId = PoolId.unwrap(dynamicPoolKey.toId());
    }

    function executeSignedSwap(
        uint24 rawFeePips,
        int128 swapOutAmount,
        bool zeroForOne,
        bool corruptSignature
    ) external {
        uint64 nonce = nextNonce++;
        uint24 boundedInputFee = uint24(uint256(rawFeePips) % (verifier.MAX_FEE_PIPS() + 1));
        uint64 validUntilBlock = uint64(block.number + 4);
        uint64 validUntilTs = uint64(block.timestamp * 1000 + 60_000);

        bytes memory hookData = _buildCanonicalHookData(
            verifier,
            TEST_SIGNER_PK,
            address(poolManager),
            dynamicPoolId,
            boundedInputFee,
            validUntilBlock,
            validUntilTs,
            nonce
        );
        if (corruptSignature) {
            hookData[hookData.length - 32] = bytes1(uint8(hookData[hookData.length - 32]) ^ 0x01);
        }

        SwapParams memory params =
            SwapParams({zeroForOne: zeroForOne, amountSpecified: -1_000_000, sqrtPriceLimitX96: 0});
        int128 amount0 = zeroForOne ? int128(-1_000_000) : swapOutAmount;
        int128 amount1 = zeroForOne ? swapOutAmount : int128(-1_000_000);
        BalanceDelta delta = toBalanceDelta(amount0, amount1);

        try poolManager.executeSwap(
            IHooks(address(hook)), address(this), dynamicPoolKey, params, delta, hookData, ""
        ) returns (
            bytes4 sel, BeforeSwapDelta, uint24 lpFeeOverride, bytes4 afterSel, int128
        ) {
            assert(sel == IHooks.beforeSwap.selector);
            assert(afterSel == IHooks.afterSwap.selector);
            lastReturnedFeePips = lpFeeOverride & ~hook.OVERRIDE_FEE_FLAG();

            // Attempt immediate replay of the same nonce when signature was valid; must never succeed.
            if (!corruptSignature) {
                try verifier.verifyAndApplyFeeOverride(
                    abi.decode(hookData, (AdaptiveFeeHookVerifier.DynamicFeeOverride)),
                    dynamicPoolId,
                    _extractSig(hookData)
                ) {
                    replayEverSucceeded = true;
                } catch {}
            }
        } catch {
            totalBeforeSwapReverts++;
        }
    }

    function executeMalformedFallbackSwap(bytes calldata arbitraryData) external {
        SwapParams memory params =
            SwapParams({zeroForOne: true, amountSpecified: -500_000, sqrtPriceLimitX96: 0});

        try poolManager.callBeforeSwap(
            IHooks(address(hook)), address(this), dynamicPoolKey, params, arbitraryData
        ) returns (
            bytes4 sel, BeforeSwapDelta, uint24 lpFeeOverride
        ) {
            assert(sel == IHooks.beforeSwap.selector);
            lastReturnedFeePips = lpFeeOverride & ~hook.OVERRIDE_FEE_FLAG();
        } catch {
            totalBeforeSwapReverts++;
        }
    }

    function claimAccruedFees(bool claimCurrency1, uint256 rawAmount) external {
        Currency currency = claimCurrency1 ? dynamicPoolKey.currency1 : dynamicPoolKey.currency0;
        uint256 available = hook.accruedProtocolFeesByCurrency(currency);
        if (available == 0) return;

        uint256 amount = (rawAmount % available) + 1;
        vm.prank(feeRecipient);
        hook.claimProtocolFees(currency, amount);
    }

    function updateGovernanceBounds(
        uint24 rawMin,
        uint24 rawDefault,
        uint24 rawMax,
        uint16 rawShare
    ) external {
        uint24 newMax = uint24(100 + (uint256(rawMax) % (hook.MAX_FEE_PIPS() - 99)));
        uint24 newMin = uint24(uint256(rawMin) % (newMax + 1));
        uint24 newDefault = uint24(newMin + (uint256(rawDefault) % (newMax - newMin + 1)));
        uint16 newShare = uint16(uint256(rawShare) % (hook.MAX_PROTOCOL_SHARE_BPS() + 1));

        vm.startPrank(owner);
        // Set default within the intersection safely by widening max first, then default, then min.
        if (newMax >= hook.defaultPoolFeeBps()) {
            hook.setMaxFeePips(newMax);
        }
        if (newDefault >= hook.minFeePips() && newDefault <= hook.maxFeePips()) {
            hook.setDefaultPoolFeeBps(newDefault);
        }
        if (newMin <= hook.defaultPoolFeeBps()) {
            hook.setMinFeePips(newMin);
        }
        hook.setProtocolFeeConfig(feeRecipient, newShare);
        vm.stopPrank();
    }

    function _extractSig(bytes memory hookData) internal pure returns (bytes memory sig) {
        if (hookData.length != 384) return "";
        (, sig) = abi.decode(hookData, (AdaptiveFeeHookVerifier.DynamicFeeOverride, bytes));
    }
}

/// @title InvariantsTest
/// @notice Stateful Foundry invariant suite proving zero-custody, hard fee ceilings,
///         ERC-6909 accrual parity, single-use nonce protection, and fail-safe liveness.
contract InvariantsTest is LiquidityShieldTestBase {
    MockPoolManager public poolManager;
    AdaptiveFeeHookVerifier public verifier;
    LiquidityShieldV4Hook public hook;
    InvariantHandler public handler;

    address public constant OWNER = address(0x70E0);
    address public constant FEE_RECIPIENT = address(0x70E0);

    function setUp() public {
        address signer = vm.addr(TEST_SIGNER_PK);
        address[] memory signers = new address[](1);
        signers[0] = signer;

        poolManager = new MockPoolManager();
        verifier = new AdaptiveFeeHookVerifier(OWNER, signers);
        hook = _deployHookWithFlags(
            poolManager,
            verifier,
            OWNER,
            FEE_RECIPIENT,
            500, // defaultPoolFeeBps (5 bps)
            100, // minFeePips (1 bps)
            10_000, // maxFeePips (100 bps)
            1500 // protocolFeeShareBps (15.00%)
        );

        vm.prank(OWNER);
        verifier.setAuthorizedCaller(address(hook), true);

        handler = new InvariantHandler(poolManager, verifier, hook, OWNER, FEE_RECIPIENT, signer);
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    /// @notice INV-01: Neither the Hook nor the Verifier ever holds native ETH.
    function invariant_zeroNativeEthCustody() public view {
        assert(address(hook).balance == 0);
        assert(address(verifier).balance == 0);
    }

    /// @notice INV-01b: Hook claimable protocol fees match ERC-6909 PoolManager balances 1:1.
    function invariant_erc6909AccountingParity() public view {
        Currency c0 = Currency.wrap(address(0x1111));
        Currency c1 = Currency.wrap(address(0x2222));

        uint256 hookAccrued0 = hook.accruedProtocolFeesByCurrency(c0);
        uint256 hookAccrued1 = hook.accruedProtocolFeesByCurrency(c1);
        uint256 mgrBal0 = poolManager.balanceOf(
            address(hook),
            Currency.unwrap(c0) == address(0) ? 0 : uint256(uint160(Currency.unwrap(c0)))
        );
        uint256 mgrBal1 =
            poolManager.balanceOf(address(hook), uint256(uint160(Currency.unwrap(c1))));

        assert(hookAccrued0 == mgrBal0);
        assert(hookAccrued1 == mgrBal1);
        assert(hook.totalAccruedProtocolFees() == hookAccrued0 + hookAccrued1);
    }

    /// @notice INV-02 & INV-03: Fee ordering, global ceiling, and protocol share cap always hold.
    function invariant_feeOrderingAndHardCeilings() public view {
        assert(hook.minFeePips() <= hook.defaultPoolFeeBps());
        assert(hook.defaultPoolFeeBps() <= hook.maxFeePips());
        assert(hook.maxFeePips() <= hook.MAX_FEE_PIPS());
        assert(hook.protocolFeeShareBps() <= hook.MAX_PROTOCOL_SHARE_BPS());
        assert(handler.lastReturnedFeePips() <= hook.MAX_FEE_PIPS());
    }

    /// @notice INV-04: Consumed nonces in `AdaptiveFeeHookVerifier` can never be replayed.
    function invariant_noNonceReplay() public view {
        assert(!handler.replayEverSucceeded());
    }

    /// @notice INV-05: `beforeSwap` called by `PoolManager` never reverts under arbitrary hookData.
    function invariant_failSafeLiveness() public view {
        assert(handler.totalBeforeSwapReverts() == 0);
    }
}
