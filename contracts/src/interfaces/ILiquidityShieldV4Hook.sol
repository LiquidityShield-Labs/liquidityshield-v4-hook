// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {IAdaptiveFeeHookVerifier} from "./IAdaptiveFeeHookVerifier.sol";

/// @title ILiquidityShieldV4Hook
/// @notice Public interface for the LiquidityShield Uniswap V4 `IHooks` dynamic-fee and
///         protocol-fee-split hook (`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` on Mainnet).
interface ILiquidityShieldV4Hook is IHooks, IUnlockCallback {
    error Unauthorized();
    error UnauthorizedPoolManager(address caller);
    error HookNotImplemented();
    error InvalidVerifier();
    error InvalidPoolManager();
    error InvalidFeePips(uint24 feePips);
    error InvalidProtocolShare(uint16 shareBps);
    error InvalidRecipient();
    error InvalidAmount();
    error InvalidHookDataLength(uint256 length);
    error InsufficientAccruedFees(address currency, uint256 available, uint256 requested);

    event DynamicFeeApplied(
        bytes32 indexed poolId,
        address indexed pool,
        uint24 totalFeePips,
        uint24 lpFeePips,
        uint24 protocolFeePips,
        uint64 nonce,
        address indexed signer
    );

    event DefensiveFeeFallbackTriggered(bytes32 indexed poolId, uint24 fallbackFeePips);
    event MinFeePipsUpdated(uint24 previousMinFeePips, uint24 newMinFeePips);
    event MaxFeePipsUpdated(uint24 previousMaxFeePips, uint24 newMaxFeePips);
    event DefaultPoolFeeUpdated(uint24 previousFeeBps, uint24 newFeeBps);
    event ProtocolFeeConfigUpdated(address indexed recipient, uint16 shareBps);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event ProtocolFeeAccrued(
        bytes32 indexed poolId, address indexed currency, address indexed recipient, uint256 amount
    );
    event ProtocolFeesClaimed(address indexed recipient, address indexed currency, uint256 amount);

    function OVERRIDE_FEE_FLAG() external view returns (uint24);
    function MAX_FEE_PIPS() external view returns (uint24);
    function BPS_DENOMINATOR() external view returns (uint16);
    function MAX_PROTOCOL_SHARE_BPS() external view returns (uint16);
    function CANONICAL_HOOK_DATA_LENGTH() external view returns (uint256);

    function poolManager() external view returns (IPoolManager);
    function verifier() external view returns (IAdaptiveFeeHookVerifier);
    function owner() external view returns (address);
    function protocolFeeRecipient() external view returns (address);
    function minFeePips() external view returns (uint24);
    function defaultPoolFeeBps() external view returns (uint24);
    function maxFeePips() external view returns (uint24);
    function protocolFeeShareBps() external view returns (uint16);

    function accruedProtocolFees(bytes32 poolId) external view returns (uint256);
    function accruedProtocolFeesByCurrency(Currency currency) external view returns (uint256);
    function accruedProtocolFeesByPoolAndCurrency(bytes32 poolId, Currency currency)
        external
        view
        returns (uint256);
    function totalAccruedProtocolFees() external view returns (uint256);

    function getHookPermissions() external pure returns (Hooks.Permissions memory);
    function computePoolId(PoolKey calldata key) external pure returns (bytes32);

    function setMinFeePips(uint24 newMinFeePips) external;
    function setDefaultPoolFeeBps(uint24 newDefaultFeeBps) external;
    function setMaxFeePips(uint24 newMaxFeePips) external;
    function setProtocolFeeConfig(address newRecipient, uint16 newShareBps) external;
    function transferOwnership(address newOwner) external;
    function claimProtocolFees(Currency currency, uint256 amount) external;

    function verifyFeeOverrideAndSplit(bytes32 poolIdRaw, bytes calldata hookData)
        external
        returns (
            uint24 clampedFeePips,
            uint24 lpFeePips,
            uint24 protocolFeePips,
            uint64 nonce,
            address signer
        );
}
