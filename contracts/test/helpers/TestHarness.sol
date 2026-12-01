// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {AdaptiveFeeHookVerifier} from "../../src/AdaptiveFeeHookVerifier.sol";
import {LiquidityShieldV4Hook} from "../../src/LiquidityShieldV4Hook.sol";

/// @notice Minimal Foundry cheatcode interface avoiding external `forge-std` dependencies.
interface Vm {
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest)
        external
        returns (uint8 v, bytes32 r, bytes32 s);
    function prank(address msgSender) external;
    function startPrank(address msgSender) external;
    function stopPrank() external;
    function roll(uint256 newBlockNumber) external;
    function warp(uint256 newTimestamp) external;
}

/// @title MockPoolManager
/// @notice Minimal deterministic Uniswap V4 `PoolManager` stub tracking ERC-6909 balances and
///         invoking `IHooks` swap and unlock callbacks for invariant & fuzz verification.
contract MockPoolManager {
    mapping(address owner => mapping(uint256 id => uint256 balance)) public balanceOf;
    mapping(address recipient => mapping(address currency => uint256 amount)) public takenAmounts;

    function mint(address to, uint256 id, uint256 amount) external {
        balanceOf[to][id] += amount;
    }

    function burn(address from, uint256 id, uint256 amount) external {
        require(balanceOf[from][id] >= amount, "INSUFFICIENT_6909");
        balanceOf[from][id] -= amount;
    }

    function take(Currency currency, address to, uint256 amount) external {
        takenAmounts[to][Currency.unwrap(currency)] += amount;
    }

    function unlock(bytes calldata data) external returns (bytes memory) {
        return IUnlockCallback(msg.sender).unlockCallback(data);
    }

    function callBeforeSwap(
        IHooks hook,
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    ) external returns (bytes4, BeforeSwapDelta, uint24) {
        return hook.beforeSwap(sender, key, params, hookData);
    }

    function callAfterSwap(
        IHooks hook,
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData
    ) external returns (bytes4, int128) {
        return hook.afterSwap(sender, key, params, delta, hookData);
    }

    function executeSwap(
        IHooks hook,
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData,
        bytes calldata afterHookData
    )
        external
        returns (
            bytes4 beforeSel,
            BeforeSwapDelta beforeDelta,
            uint24 lpFeeOverride,
            bytes4 afterSel,
            int128 hookDeltaUnspecified
        )
    {
        (beforeSel, beforeDelta, lpFeeOverride) = hook.beforeSwap(sender, key, params, hookData);
        (afterSel, hookDeltaUnspecified) = hook.afterSwap(sender, key, params, delta, afterHookData);
    }
}

/// @title LiquidityShieldTestBase
/// @notice Shared CREATE2 `0x00C4` hook deployment and EIP-712 signing helpers for Foundry tests.
abstract contract LiquidityShieldTestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    /// @notice Exact Uniswap V4 hook permission mask for `LiquidityShieldV4Hook` (`0x00C4`).
    uint160 internal constant TARGET_HOOK_FLAGS =
        Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    /// @dev Test-only deterministic Foundry private key (NOT a production key).
    uint256 internal constant TEST_SIGNER_PK = 0xA11CE;

    function _deployHookWithFlags(
        MockPoolManager poolManager,
        AdaptiveFeeHookVerifier verifier,
        address owner,
        address feeRecipient,
        uint24 defaultFeeBps,
        uint24 minFeePips,
        uint24 maxFeePips,
        uint16 protocolShareBps
    ) internal returns (LiquidityShieldV4Hook hook) {
        bytes memory creationCode = abi.encodePacked(
            type(LiquidityShieldV4Hook).creationCode,
            abi.encode(
                IPoolManager(address(poolManager)),
                verifier,
                owner,
                feeRecipient,
                defaultFeeBps,
                minFeePips,
                maxFeePips,
                protocolShareBps
            )
        );
        bytes32 initCodeHash = keccak256(creationCode);

        bytes32 salt;
        for (uint256 s = 0;; ++s) {
            bytes32 candidate = bytes32(s);
            address predicted = address(
                uint160(
                    uint256(
                        keccak256(
                            abi.encodePacked(bytes1(0xff), address(this), candidate, initCodeHash)
                        )
                    )
                )
            );
            if ((uint160(predicted) & Hooks.ALL_HOOK_MASK) == TARGET_HOOK_FLAGS) {
                salt = candidate;
                break;
            }
        }

        hook = new LiquidityShieldV4Hook{salt: salt}(
            IPoolManager(address(poolManager)),
            verifier,
            owner,
            feeRecipient,
            defaultFeeBps,
            minFeePips,
            maxFeePips,
            protocolShareBps
        );
    }

    function _buildCanonicalHookData(
        AdaptiveFeeHookVerifier verifier,
        uint256 signerPk,
        address poolManagerAddr,
        bytes32 poolId,
        uint24 feePips,
        uint64 validUntilBlock,
        uint64 validUntilTimestampMs,
        uint64 nonce
    ) internal returns (bytes memory) {
        AdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            AdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: poolManagerAddr,
                poolId: poolId,
                feePips: feePips,
                validUntilBlock: validUntilBlock,
                validUntilTimestampMs: validUntilTimestampMs,
                nonce: nonce
            });
        bytes32 digest = verifier.hashTypedDataV4(data);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPk, digest);
        return abi.encode(data, abi.encodePacked(r, s, v));
    }
}
