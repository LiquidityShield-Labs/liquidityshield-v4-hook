// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {BalanceDelta, toBalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {AdaptiveFeeHookVerifier} from "../src/AdaptiveFeeHookVerifier.sol";
import {LiquidityShieldV4Hook} from "../src/LiquidityShieldV4Hook.sol";
import {LiquidityShieldTestBase, MockPoolManager} from "./helpers/TestHarness.sol";

/// @title FuzzingTest
/// @notice Property-based fuzz and boundary test suite covering EIP-712 verification,
///         EIP-2 low-s malleability, clamping, LP/protocol fee splitting, ERC-6909 accrual,
///         and non-reverting `DefensiveFeeFallbackTriggered` liveness.
contract FuzzingTest is LiquidityShieldTestBase {
    using PoolIdLibrary for PoolKey;

    MockPoolManager public poolManager;
    AdaptiveFeeHookVerifier public verifier;
    LiquidityShieldV4Hook public hook;

    address public constant OWNER = address(0x70E0);
    address public constant FEE_RECIPIENT = address(0x70E0);
    address public signer;

    PoolKey public dynamicPoolKey;
    PoolKey public staticPoolKey;
    bytes32 public dynamicPoolId;

    function setUp() public {
        signer = vm.addr(TEST_SIGNER_PK);
        address[] memory signers = new address[](1);
        signers[0] = signer;

        poolManager = new MockPoolManager();
        verifier = new AdaptiveFeeHookVerifier(OWNER, signers);
        hook = _deployHookWithFlags(
            poolManager,
            verifier,
            OWNER,
            FEE_RECIPIENT,
            500, // defaultPoolFeeBps = 5 bps
            100, // minFeePips = 1 bps
            10_000, // maxFeePips = 100 bps
            1500 // protocolFeeShareBps = 15%
        );

        vm.prank(OWNER);
        verifier.setAuthorizedCaller(address(hook), true);
        vm.prank(OWNER);
        verifier.setAuthorizedCaller(address(this), true);

        dynamicPoolKey = PoolKey({
            currency0: Currency.wrap(address(0x1111)),
            currency1: Currency.wrap(address(0x2222)),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 10,
            hooks: IHooks(address(hook))
        });
        staticPoolKey = PoolKey({
            currency0: Currency.wrap(address(0x1111)),
            currency1: Currency.wrap(address(0x2222)),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        dynamicPoolId = PoolId.unwrap(dynamicPoolKey.toId());
    }

    function test_hookPermissionsMaskIs0x00C4() public view {
        Hooks.Permissions memory perms = hook.getHookPermissions();
        assert(!perms.beforeInitialize);
        assert(!perms.afterInitialize);
        assert(!perms.beforeAddLiquidity);
        assert(!perms.afterAddLiquidity);
        assert(!perms.beforeRemoveLiquidity);
        assert(!perms.afterRemoveLiquidity);
        assert(perms.beforeSwap);
        assert(perms.afterSwap);
        assert(!perms.beforeDonate);
        assert(!perms.afterDonate);
        assert(!perms.beforeSwapReturnDelta);
        assert(perms.afterSwapReturnDelta);
        assert((uint160(address(hook)) & Hooks.ALL_HOOK_MASK) == 0x00C4);
    }

    function testFuzz_validHookDataClampsSplitsAndAccruesERC6909(
        uint24 rawFeePips,
        uint64 nonce,
        uint64 outAmountRaw
    ) public {
        if (nonce == 0) nonce = 1;
        uint24 validFee = uint24(uint256(rawFeePips) % (verifier.MAX_FEE_PIPS() + 1));
        uint128 outAmount = uint128(1_000_000 + (uint256(outAmountRaw) % 1_000_000_000_000));

        bytes memory hookData = _buildCanonicalHookData(
            verifier,
            TEST_SIGNER_PK,
            address(poolManager),
            dynamicPoolId,
            validFee,
            uint64(block.number + 2),
            uint64(block.timestamp * 1000 + 60_000),
            nonce
        );
        assert(hookData.length == hook.CANONICAL_HOOK_DATA_LENGTH());

        SwapParams memory params =
            SwapParams({zeroForOne: true, amountSpecified: -1_000_000, sqrtPriceLimitX96: 0});
        BalanceDelta delta = toBalanceDelta(int128(-1_000_000), int128(outAmount));

        (bytes4 sel,, uint24 lpFeeOverride, bytes4 afterSel, int128 hookDelta) = poolManager.executeSwap(
            IHooks(address(hook)), address(this), dynamicPoolKey, params, delta, hookData, ""
        );
        assert(sel == IHooks.beforeSwap.selector);
        assert(afterSel == IHooks.afterSwap.selector);

        // Verify exact clamping and LP/protocol split without double charging
        uint24 clamped = validFee < hook.minFeePips()
            ? hook.minFeePips()
            : (validFee > hook.maxFeePips() ? hook.maxFeePips() : validFee);
        uint24 expectedProtocolFee =
            uint24((uint256(clamped) * hook.protocolFeeShareBps()) / hook.BPS_DENOMINATOR());
        uint24 expectedLpFee = clamped - expectedProtocolFee;

        assert((lpFeeOverride & hook.OVERRIDE_FEE_FLAG()) != 0);
        assert((lpFeeOverride & ~hook.OVERRIDE_FEE_FLAG()) == expectedLpFee);

        uint256 expectedAccrued =
            (uint256(outAmount) * uint256(expectedProtocolFee)) / uint256(hook.MAX_FEE_PIPS());
        assert(uint256(int256(hookDelta)) == expectedAccrued);
        assert(hook.accruedProtocolFeesByCurrency(dynamicPoolKey.currency1) == expectedAccrued);

        if (expectedAccrued > 0) {
            vm.prank(FEE_RECIPIENT);
            hook.claimProtocolFees(dynamicPoolKey.currency1, expectedAccrued);
            assert(hook.accruedProtocolFeesByCurrency(dynamicPoolKey.currency1) == 0);
            assert(
                poolManager.takenAmounts(FEE_RECIPIENT, Currency.unwrap(dynamicPoolKey.currency1))
                    == expectedAccrued
            );
        }
    }

    function testFuzz_emptyOrMalformedHookDataTriggersCalmFallback(bytes memory badHookData)
        public
    {
        if (badHookData.length == 384) {
            badHookData[0] = bytes1(uint8(badHookData[0]) ^ 0xFF);
        }
        SwapParams memory params =
            SwapParams({zeroForOne: true, amountSpecified: -100_000, sqrtPriceLimitX96: 0});

        (bytes4 sel,, uint24 lpFeeOverride) = poolManager.callBeforeSwap(
            IHooks(address(hook)), address(this), dynamicPoolKey, params, badHookData
        );
        assert(sel == IHooks.beforeSwap.selector);
        assert(lpFeeOverride == (hook.defaultPoolFeeBps() | hook.OVERRIDE_FEE_FLAG()));
    }

    function test_staticFeePoolBypassesHookOverride() public {
        SwapParams memory params =
            SwapParams({zeroForOne: true, amountSpecified: -100_000, sqrtPriceLimitX96: 0});
        (bytes4 sel,, uint24 lpFeeOverride) = poolManager.callBeforeSwap(
            IHooks(address(hook)), address(this), staticPoolKey, params, ""
        );
        assert(sel == IHooks.beforeSwap.selector);
        assert(lpFeeOverride == 0);
    }

    function testFuzz_verifierRejectsExpiredBlockAndTimestamp(uint64 nonce) public {
        if (nonce == 0) nonce = 1;
        uint64 validUntilBlock = uint64(block.number);
        uint64 validUntilTs = uint64(block.timestamp * 1000 + 60_000);

        AdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            AdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: address(poolManager),
                poolId: dynamicPoolId,
                feePips: 1500,
                validUntilBlock: validUntilBlock,
                validUntilTimestampMs: validUntilTs,
                nonce: nonce
            });
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(TEST_SIGNER_PK, verifier.hashTypedDataV4(data));
        bytes memory sig = abi.encodePacked(r, s, v);

        // Expire block
        vm.roll(block.number + 1);
        bool revertedBlock;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig) {
            revertedBlock = false;
        } catch (bytes memory err) {
            revertedBlock = bytes4(err) == AdaptiveFeeHookVerifier.SignatureExpiredBlock.selector;
        }
        assert(revertedBlock);

        // Reset block, expire timestamp
        data.validUntilBlock = uint64(block.number + 10);
        data.validUntilTimestampMs = uint64(block.timestamp * 1000);
        (v, r, s) = vm.sign(TEST_SIGNER_PK, verifier.hashTypedDataV4(data));
        sig = abi.encodePacked(r, s, v);
        vm.warp(block.timestamp + 1);

        bool revertedTs;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig) {
            revertedTs = false;
        } catch (bytes memory err) {
            revertedTs = bytes4(err) == AdaptiveFeeHookVerifier.SignatureExpiredTimestamp.selector;
        }
        assert(revertedTs);
    }

    function testFuzz_verifierRejectsReplayAndMinNonce(uint64 nonce) public {
        nonce = uint64(2 + (uint256(nonce) % (type(uint64).max - 10)));
        AdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            AdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: address(poolManager),
                poolId: dynamicPoolId,
                feePips: 1000,
                validUntilBlock: uint64(block.number + 5),
                validUntilTimestampMs: uint64(block.timestamp * 1000 + 60_000),
                nonce: nonce
            });
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(TEST_SIGNER_PK, verifier.hashTypedDataV4(data));
        bytes memory sig = abi.encodePacked(r, s, v);

        verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig);

        bool revertedReplay;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig) {
            revertedReplay = false;
        } catch (bytes memory err) {
            revertedReplay = bytes4(err) == AdaptiveFeeHookVerifier.NonceAlreadyUsed.selector;
        }
        assert(revertedReplay);

        vm.prank(OWNER);
        verifier.setMinValidNonce(dynamicPoolId, nonce + 5);

        data.nonce = nonce + 1;
        (v, r, s) = vm.sign(TEST_SIGNER_PK, verifier.hashTypedDataV4(data));
        sig = abi.encodePacked(r, s, v);

        bool revertedMinNonce;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig) {
            revertedMinNonce = false;
        } catch (bytes memory err) {
            revertedMinNonce = bytes4(err) == AdaptiveFeeHookVerifier.NonceBelowMinimum.selector;
        }
        assert(revertedMinNonce);
    }

    function testFuzz_verifierRejectsFeeAboveMaxAndHighS(uint24 excessFee) public {
        uint24 invalidFee = uint24(verifier.MAX_FEE_PIPS() + 1 + (uint256(excessFee) % 100_000));
        AdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            AdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: address(poolManager),
                poolId: dynamicPoolId,
                feePips: invalidFee,
                validUntilBlock: uint64(block.number + 5),
                validUntilTimestampMs: uint64(block.timestamp * 1000 + 60_000),
                nonce: 1
            });

        bool revertedFee;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, new bytes(65)) {
            revertedFee = false;
        } catch (bytes memory err) {
            revertedFee = bytes4(err) == AdaptiveFeeHookVerifier.InvalidFeePips.selector;
        }
        assert(revertedFee);

        // Test EIP-2 high-s rejection
        data.feePips = 500;
        bytes32 highS = bytes32(
            uint256(0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) + 1
        );
        bytes memory highSSig = abi.encodePacked(bytes32(uint256(1)), highS, uint8(27));

        bool revertedHighS;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, highSSig) {
            revertedHighS = false;
        } catch (bytes memory err) {
            revertedHighS = bytes4(err) == AdaptiveFeeHookVerifier.SignatureSNotLow.selector;
        }
        assert(revertedHighS);
    }

    function test_accessControlAndGovernanceCeilings() public {
        SwapParams memory params =
            SwapParams({zeroForOne: true, amountSpecified: -100, sqrtPriceLimitX96: 0});

        // Direct beforeSwap outside PoolManager must revert with UnauthorizedPoolManager
        bool revertedCaller;
        try hook.beforeSwap(address(this), dynamicPoolKey, params, "") {
            revertedCaller = false;
        } catch (bytes memory err) {
            revertedCaller = bytes4(err) == LiquidityShieldV4Hook.UnauthorizedPoolManager.selector;
        }
        assert(revertedCaller);

        // Protocol share > MAX_PROTOCOL_SHARE_BPS (5_000) must revert
        vm.prank(OWNER);
        bool revertedShare;
        try hook.setProtocolFeeConfig(FEE_RECIPIENT, 5001) {
            revertedShare = false;
        } catch (bytes memory err) {
            revertedShare = bytes4(err) == LiquidityShieldV4Hook.InvalidProtocolShare.selector;
        }
        assert(revertedShare);

        // Disabled hook callbacks must revert with HookNotImplemented
        bool revertedInit;
        try hook.beforeInitialize(address(this), dynamicPoolKey, 0) {
            revertedInit = false;
        } catch (bytes memory err) {
            revertedInit = bytes4(err) == LiquidityShieldV4Hook.HookNotImplemented.selector;
        }
        assert(revertedInit);

        ModifyLiquidityParams memory liqParams =
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 1, salt: 0});
        bool revertedAddLiq;
        try hook.beforeAddLiquidity(address(this), dynamicPoolKey, liqParams, "") {
            revertedAddLiq = false;
        } catch (bytes memory err) {
            revertedAddLiq = bytes4(err) == LiquidityShieldV4Hook.HookNotImplemented.selector;
        }
        assert(revertedAddLiq);
    }

    function testFuzz_exactOutputSwapAccruesProtocolFeeOnInputCurrency(
        uint24 rawFeePips,
        uint64 nonce,
        uint64 inAmountRaw,
        bool zeroForOne
    ) public {
        if (nonce == 0) nonce = 1;
        uint24 validFee = uint24(uint256(rawFeePips) % (verifier.MAX_FEE_PIPS() + 1));
        uint128 inAmount = uint128(1_000_000 + (uint256(inAmountRaw) % 1_000_000_000_000));

        bytes memory hookData = _buildCanonicalHookData(
            verifier,
            TEST_SIGNER_PK,
            address(poolManager),
            dynamicPoolId,
            validFee,
            uint64(block.number + 2),
            uint64(block.timestamp * 1000 + 60_000),
            nonce
        );

        // Exact-output swap: amountSpecified > 0, so unspecified currency is the INPUT currency
        SwapParams memory params = SwapParams({
            zeroForOne: zeroForOne, amountSpecified: int256(500_000), sqrtPriceLimitX96: 0
        });
        BalanceDelta delta = zeroForOne
            ? toBalanceDelta(-int128(inAmount), int128(500_000))
            : toBalanceDelta(int128(500_000), -int128(inAmount));

        (bytes4 sel,, uint24 lpFeeOverride, bytes4 afterSel, int128 hookDelta) = poolManager.executeSwap(
            IHooks(address(hook)), address(this), dynamicPoolKey, params, delta, hookData, ""
        );
        assert(sel == IHooks.beforeSwap.selector);
        assert(afterSel == IHooks.afterSwap.selector);

        uint24 clamped = validFee < hook.minFeePips()
            ? hook.minFeePips()
            : (validFee > hook.maxFeePips() ? hook.maxFeePips() : validFee);
        uint24 expectedProtocolFee =
            uint24((uint256(clamped) * hook.protocolFeeShareBps()) / hook.BPS_DENOMINATOR());
        uint24 expectedLpFee = clamped - expectedProtocolFee;

        assert((lpFeeOverride & hook.OVERRIDE_FEE_FLAG()) != 0);
        assert((lpFeeOverride & ~hook.OVERRIDE_FEE_FLAG()) == expectedLpFee);

        Currency expectedUnspecified =
            zeroForOne ? dynamicPoolKey.currency0 : dynamicPoolKey.currency1;
        uint256 expectedAccrued =
            (uint256(inAmount) * uint256(expectedProtocolFee)) / uint256(hook.MAX_FEE_PIPS());
        assert(uint256(int256(hookDelta)) == expectedAccrued);
        assert(hook.accruedProtocolFeesByCurrency(expectedUnspecified) == expectedAccrued);
    }

    function test_ownershipRotationRevokesOldAuthorizedCaller() public {
        address newOwner = address(0x9001);
        address newRecipient = address(0x9002);

        // Rotate ownership on both contracts
        vm.startPrank(OWNER);
        hook.transferOwnership(newOwner);
        verifier.transferOwnership(newOwner);
        vm.stopPrank();

        // New owner executes the 3-step hygiene checklist: revoke old owner caller + update recipient
        vm.startPrank(newOwner);
        verifier.setAuthorizedCaller(OWNER, false);
        hook.setProtocolFeeConfig(newRecipient, hook.protocolFeeShareBps());
        vm.stopPrank();

        assert(hook.owner() == newOwner);
        assert(verifier.owner() == newOwner);
        assert(hook.protocolFeeRecipient() == newRecipient);
        assert(!verifier.authorizedCallers(OWNER));

        // Verify revoked previous owner can no longer call verifyAndApplyFeeOverride directly
        AdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            AdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: address(poolManager),
                poolId: dynamicPoolId,
                feePips: 500,
                validUntilBlock: uint64(block.number + 5),
                validUntilTimestampMs: uint64(block.timestamp * 1000 + 60_000),
                nonce: 999
            });
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(TEST_SIGNER_PK, verifier.hashTypedDataV4(data));
        bytes memory sig = abi.encodePacked(r, s, v);

        vm.prank(OWNER);
        bool revertedOldOwner;
        try verifier.verifyAndApplyFeeOverride(data, dynamicPoolId, sig) {
            revertedOldOwner = false;
        } catch (bytes memory err) {
            revertedOldOwner = bytes4(err) == AdaptiveFeeHookVerifier.UnauthorizedCaller.selector;
        }
        assert(revertedOldOwner);
    }
}
