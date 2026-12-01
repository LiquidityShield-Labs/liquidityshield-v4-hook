// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {SafeCast} from "@uniswap/v4-core/src/libraries/SafeCast.sol";
import {SafeCast as OzSafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency, CurrencyLibrary} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {
    BeforeSwapDelta,
    BeforeSwapDeltaLibrary
} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SignedMath} from "@openzeppelin/contracts/utils/math/SignedMath.sol";
import {AdaptiveFeeHookVerifier} from "./AdaptiveFeeHookVerifier.sol";

/// @title LiquidityShieldV4Hook
/// @notice Institutional Uniswap V4 `IHooks` dynamic-fee and protocol-fee-split hook backed by
///         `AdaptiveFeeHookVerifier`.
/// @dev Enforces strict `PoolManager` caller gating, `Hooks.validateHookPermissions` (`0x00C4`),
///      canonical `poolId` and `pool` binding, canonical 384-byte `hookData`, static-fee pool
///      bypass, calm `defaultPoolFeeBps` non-reverting fallback, `[minFeePips, maxFeePips]`
///      clamping, `lpFeePips` override (no double charge), `afterSwap` executed-delta protocol
///      fee accrual via ERC-6909 `poolManager.mint(...)`, `IUnlockCallback` (`burn` + `take`) fee
///      claiming, and zero-custody over LP liquidity.
contract LiquidityShieldV4Hook is IHooks, IUnlockCallback, ReentrancyGuard {
    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;
    using LPFeeLibrary for uint24;

    /// @notice Uniswap V4 `LPFeeLibrary.OVERRIDE_FEE_FLAG` bit (`1 << 22`).
    uint24 public constant OVERRIDE_FEE_FLAG = LPFeeLibrary.OVERRIDE_FEE_FLAG;

    /// @notice Maximum dynamic fee in pips (1_000_000 == 100%).
    uint24 public constant MAX_FEE_PIPS = LPFeeLibrary.MAX_LP_FEE;

    /// @notice Basis-points denominator for the atomic LP / protocol fee split (10_000 == 100%).
    uint16 public constant BPS_DENOMINATOR = 10_000;

    /// @notice Maximum protocol share of the dynamic fee (5_000 == 50%).
    uint16 public constant MAX_PROTOCOL_SHARE_BPS = 5_000;

    /// @notice Canonical ABI-encoded `hookData` byte length (`abi.encode(DynamicFeeOverride, bytes65)`).
    uint256 public constant CANONICAL_HOOK_DATA_LENGTH = 384;

    /// @dev Maximum representable positive `int128` delta (`2^127 - 1`).
    uint256 internal constant MAX_INT128_PROTOCOL_FEE = (uint256(1) << 127) - 1;

    bytes32 internal constant _TRANSIENT_META_SLOT_SEED =
        keccak256("LiquidityShieldV4Hook.pendingSwap.meta");
    bytes32 internal constant _TRANSIENT_NONCE_SLOT_SEED =
        keccak256("LiquidityShieldV4Hook.pendingSwap.nonce");
    bytes32 internal constant _UNLOCK_AUTHORIZED_SLOT =
        keccak256("LiquidityShieldV4Hook.unlockAuthorized");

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
        bytes32 indexed poolId,
        address indexed currency,
        address indexed recipient,
        uint256 amount
    );
    event ProtocolFeesClaimed(address indexed recipient, address indexed currency, uint256 amount);

    IPoolManager public immutable poolManager;
    AdaptiveFeeHookVerifier public immutable verifier;

    address public owner;
    address public protocolFeeRecipient;
    uint24 public minFeePips;
    uint24 public defaultPoolFeeBps;
    uint24 public maxFeePips;
    uint16 public protocolFeeShareBps;

    /// @notice Cumulative lifetime raw protocol fees accrued per pool (mixed-currency legacy telemetry; not decremented on claim).
    mapping(bytes32 => uint256) public accruedProtocolFees;
    /// @notice Claimable protocol fees accrued per currency (authoritative claimable balance; 1:1 with hook ERC-6909 balance).
    mapping(Currency => uint256) public accruedProtocolFeesByCurrency;
    /// @notice Cumulative lifetime raw protocol fees accrued per `(poolId, currency)` pair (currency-isolated telemetry).
    mapping(bytes32 poolId => mapping(Currency currency => uint256))
        public accruedProtocolFeesByPoolAndCurrency;
    /// @notice Cumulative mixed-unit unclaimed protocol fee sum across currencies (legacy summary; decremented on claim).
    uint256 public totalAccruedProtocolFees;

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyPoolManager() {
        if (msg.sender != address(poolManager)) revert UnauthorizedPoolManager(msg.sender);
        _;
    }

    constructor(
        IPoolManager _poolManager,
        AdaptiveFeeHookVerifier _verifier,
        address _owner,
        address _protocolFeeRecipient,
        uint24 _defaultPoolFeeBps,
        uint24 _minFeePips,
        uint24 _maxFeePips,
        uint16 _protocolFeeShareBps
    ) {
        if (address(_poolManager) == address(0)) revert InvalidPoolManager();
        if (address(_verifier) == address(0)) revert InvalidVerifier();
        if (_owner == address(0)) revert Unauthorized();
        if (_protocolFeeRecipient == address(0)) revert InvalidRecipient();
        if (_maxFeePips > MAX_FEE_PIPS) revert InvalidFeePips(_maxFeePips);
        if (_minFeePips > _defaultPoolFeeBps) revert InvalidFeePips(_minFeePips);
        if (_defaultPoolFeeBps > _maxFeePips) revert InvalidFeePips(_defaultPoolFeeBps);
        if (_protocolFeeShareBps > MAX_PROTOCOL_SHARE_BPS) {
            revert InvalidProtocolShare(_protocolFeeShareBps);
        }

        poolManager = _poolManager;
        verifier = _verifier;
        owner = _owner;
        protocolFeeRecipient = _protocolFeeRecipient;
        minFeePips = _minFeePips;
        defaultPoolFeeBps = _defaultPoolFeeBps;
        maxFeePips = _maxFeePips;
        protocolFeeShareBps = _protocolFeeShareBps;

        emit OwnershipTransferred(address(0), _owner);
        emit ProtocolFeeConfigUpdated(_protocolFeeRecipient, _protocolFeeShareBps);

        Hooks.validateHookPermissions(IHooks(address(this)), getHookPermissions());
    }

    /// @notice Returns the exact Uniswap V4 hook permissions encoded into this hook's address bits (`0x00C4`).
    function getHookPermissions() public pure returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: true,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    function setMinFeePips(uint24 newMinFeePips) external onlyOwner {
        if (newMinFeePips > defaultPoolFeeBps) revert InvalidFeePips(newMinFeePips);
        emit MinFeePipsUpdated(minFeePips, newMinFeePips);
        minFeePips = newMinFeePips;
    }

    function setDefaultPoolFeeBps(uint24 newDefaultFeeBps) external onlyOwner {
        if (newDefaultFeeBps < minFeePips || newDefaultFeeBps > maxFeePips) {
            revert InvalidFeePips(newDefaultFeeBps);
        }
        emit DefaultPoolFeeUpdated(defaultPoolFeeBps, newDefaultFeeBps);
        defaultPoolFeeBps = newDefaultFeeBps;
    }

    function setMaxFeePips(uint24 newMaxFeePips) external onlyOwner {
        if (newMaxFeePips > MAX_FEE_PIPS || newMaxFeePips < defaultPoolFeeBps) {
            revert InvalidFeePips(newMaxFeePips);
        }
        emit MaxFeePipsUpdated(maxFeePips, newMaxFeePips);
        maxFeePips = newMaxFeePips;
    }

    function setProtocolFeeConfig(address newRecipient, uint16 newShareBps) external onlyOwner {
        if (newRecipient == address(0)) revert InvalidRecipient();
        if (newShareBps > MAX_PROTOCOL_SHARE_BPS) revert InvalidProtocolShare(newShareBps);
        emit ProtocolFeeConfigUpdated(newRecipient, newShareBps);
        protocolFeeRecipient = newRecipient;
        protocolFeeShareBps = newShareBps;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert Unauthorized();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    /// @notice Withdraws accrued ERC-6909 protocol fees via `PoolManager.unlock` (`burn` + `take`)
    ///         in ERC-20 or native ETH (`Currency.wrap(address(0))`).
    function claimProtocolFees(Currency currency, uint256 amount) external nonReentrant {
        if (msg.sender != protocolFeeRecipient && msg.sender != owner) {
            revert Unauthorized();
        }
        if (amount == 0) revert InvalidAmount();

        uint256 available = accruedProtocolFeesByCurrency[currency];
        if (amount > available) {
            revert InsufficientAccruedFees(Currency.unwrap(currency), available, amount);
        }

        address recipient = protocolFeeRecipient;
        accruedProtocolFeesByCurrency[currency] = available - amount;
        totalAccruedProtocolFees -= amount;
        emit ProtocolFeesClaimed(recipient, Currency.unwrap(currency), amount);

        bytes32 unlockSlot = _UNLOCK_AUTHORIZED_SLOT;
        assembly ("memory-safe") {
            tstore(unlockSlot, 1)
        }
        bytes memory unlockResult = poolManager.unlock(abi.encode(currency, recipient, amount));
        assembly ("memory-safe") {
            tstore(unlockSlot, 0)
        }
        if (unlockResult.length != 0) revert InvalidAmount();
    }

    /// @notice Unlocks `PoolManager` solely when authorized by `claimProtocolFees` to burn ERC-6909
    ///         claims and transfer underlying ERC-20 or native ETH to `protocolFeeRecipient`.
    function unlockCallback(bytes calldata data)
        external
        override
        onlyPoolManager
        returns (bytes memory)
    {
        bytes32 unlockSlot = _UNLOCK_AUTHORIZED_SLOT;
        uint256 authorized;
        assembly ("memory-safe") {
            authorized := tload(unlockSlot)
            tstore(unlockSlot, 0)
        }
        if (authorized == 0) revert Unauthorized();

        (Currency currency, address recipient, uint256 amount) =
            abi.decode(data, (Currency, address, uint256));

        uint256 currencyId = currency.toId();
        uint256 remaining = amount;
        while (remaining > 0) {
            uint256 chunk =
                remaining > MAX_INT128_PROTOCOL_FEE ? MAX_INT128_PROTOCOL_FEE : remaining;
            poolManager.burn(address(this), currencyId, chunk);
            poolManager.take(currency, recipient, chunk);
            remaining -= chunk;
        }
        return "";
    }

    /// @notice Computes the canonical Uniswap V4 PoolId for a `PoolKey`.
    function computePoolId(PoolKey calldata key) public pure returns (bytes32) {
        return PoolId.unwrap(key.toId());
    }

    /// @notice Uniswap V4 `beforeSwap` hook entrypoint with strict PoolManager gating and calm fallback.
    function beforeSwap(
        address,
        PoolKey calldata key,
        SwapParams calldata,
        bytes calldata hookData
    )
        external
        override
        onlyPoolManager
        returns (bytes4 selector, BeforeSwapDelta beforeSwapDelta, uint24 lpFeeOverride)
    {
        bytes32 poolIdRaw = PoolId.unwrap(key.toId());

        if (!key.fee.isDynamicFee()) {
            _clearPendingSwapState(poolIdRaw);
            return (IHooks.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
        }

        uint24 fallbackFee = defaultPoolFeeBps;

        if (hookData.length == 0) {
            _clearPendingSwapState(poolIdRaw);
            emit DefensiveFeeFallbackTriggered(poolIdRaw, fallbackFee);
            return (
                IHooks.beforeSwap.selector,
                BeforeSwapDeltaLibrary.ZERO_DELTA,
                fallbackFee | OVERRIDE_FEE_FLAG
            );
        }

        // Non-reverting boundary: catches non-canonical length, malformed ABI, wrong pool,
        // cross-pool replay, expired block/timestamp, used/stale nonce, high-s, and bad signer.
        try this.verifyFeeOverrideAndSplit(poolIdRaw, hookData) returns (
            uint24 clampedFeePips,
            uint24 lpFeePips,
            uint24 protocolFeePips,
            uint64 nonce,
            address signer
        ) {
            _setPendingSwapState(
                poolIdRaw, clampedFeePips, lpFeePips, protocolFeePips, nonce, signer
            );
            return (
                IHooks.beforeSwap.selector,
                BeforeSwapDeltaLibrary.ZERO_DELTA,
                lpFeePips | OVERRIDE_FEE_FLAG
            );
        } catch {
            _clearPendingSwapState(poolIdRaw);
            emit DefensiveFeeFallbackTriggered(poolIdRaw, fallbackFee);
            return (
                IHooks.beforeSwap.selector,
                BeforeSwapDeltaLibrary.ZERO_DELTA,
                fallbackFee | OVERRIDE_FEE_FLAG
            );
        }
    }

    /// @notice Self-called inside `beforeSwap`'s `try/catch` so invalid `hookData` rolls back cleanly.
    function verifyFeeOverrideAndSplit(bytes32 poolIdRaw, bytes calldata hookData)
        external
        returns (
            uint24 clampedFeePips,
            uint24 lpFeePips,
            uint24 protocolFeePips,
            uint64 nonce,
            address signer
        )
    {
        if (msg.sender != address(this)) revert Unauthorized();
        if (hookData.length != CANONICAL_HOOK_DATA_LENGTH) {
            revert InvalidHookDataLength(hookData.length);
        }

        (AdaptiveFeeHookVerifier.DynamicFeeOverride memory overrideData, bytes memory signature65) =
            abi.decode(hookData, (AdaptiveFeeHookVerifier.DynamicFeeOverride, bytes));

        if (overrideData.pool != address(poolManager)) revert InvalidPoolManager();

        uint24 rawFeePips;
        (rawFeePips, signer) =
            verifier.verifyAndApplyFeeOverride(overrideData, poolIdRaw, signature65);

        clampedFeePips = rawFeePips;
        if (clampedFeePips < minFeePips) {
            clampedFeePips = minFeePips;
        } else if (clampedFeePips > maxFeePips) {
            clampedFeePips = maxFeePips;
        }

        protocolFeePips =
            OzSafeCast.toUint24((uint256(clampedFeePips) * protocolFeeShareBps) / BPS_DENOMINATOR);
        lpFeePips = clampedFeePips - protocolFeePips;
        nonce = overrideData.nonce;
    }

    /// @notice Uniswap V4 `afterSwap` hook accruing protocol fee on actual executed `unspecified`
    ///         volume via ERC-6909 `poolManager.mint`.
    function afterSwap(
        address,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata
    ) external override onlyPoolManager returns (bytes4 selector, int128 hookDeltaUnspecified) {
        bytes32 poolIdRaw = PoolId.unwrap(key.toId());
        (
            bool active,
            uint24 clampedFeePips,
            uint24 lpFeePips,
            uint24 protocolFeePips,
            uint64 nonce,
            address signer
        ) = _consumePendingSwapState(poolIdRaw);

        if (!active) {
            return (IHooks.afterSwap.selector, 0);
        }

        bool unspecifiedIsCurrency1 = (params.amountSpecified < 0) == params.zeroForOne;
        Currency unspecifiedCurrency = unspecifiedIsCurrency1 ? key.currency1 : key.currency0;
        int128 unspecifiedAmount = unspecifiedIsCurrency1 ? delta.amount1() : delta.amount0();

        uint256 absUnspecified = SignedMath.abs(int256(unspecifiedAmount));
        uint256 protocolFeeAmount =
            FullMath.mulDiv(absUnspecified, uint256(protocolFeePips), uint256(MAX_FEE_PIPS));

        if (protocolFeeAmount > MAX_INT128_PROTOCOL_FEE) {
            protocolFeeAmount = MAX_INT128_PROTOCOL_FEE;
        }

        if (protocolFeeAmount > 0) {
            accruedProtocolFees[poolIdRaw] += protocolFeeAmount;
            accruedProtocolFeesByPoolAndCurrency[poolIdRaw][unspecifiedCurrency] +=
                protocolFeeAmount;
            accruedProtocolFeesByCurrency[unspecifiedCurrency] += protocolFeeAmount;
            totalAccruedProtocolFees += protocolFeeAmount;

            emit ProtocolFeeAccrued(
                poolIdRaw,
                Currency.unwrap(unspecifiedCurrency),
                protocolFeeRecipient,
                protocolFeeAmount
            );
            emit DynamicFeeApplied(
                poolIdRaw,
                address(poolManager),
                clampedFeePips,
                lpFeePips,
                protocolFeePips,
                nonce,
                signer
            );

            poolManager.mint(address(this), unspecifiedCurrency.toId(), protocolFeeAmount);
            return (IHooks.afterSwap.selector, SafeCast.toInt128(protocolFeeAmount));
        }

        emit DynamicFeeApplied(
            poolIdRaw,
            address(poolManager),
            clampedFeePips,
            lpFeePips,
            protocolFeePips,
            nonce,
            signer
        );
        return (IHooks.afterSwap.selector, 0);
    }

    function _transientSlots(bytes32 poolIdRaw)
        internal
        pure
        returns (bytes32 metaSlot, bytes32 nonceSlot)
    {
        bytes32 metaSeed = _TRANSIENT_META_SLOT_SEED;
        bytes32 nonceSeed = _TRANSIENT_NONCE_SLOT_SEED;
        assembly ("memory-safe") {
            mstore(0x00, poolIdRaw)
            mstore(0x20, metaSeed)
            metaSlot := keccak256(0x00, 0x40)
            mstore(0x20, nonceSeed)
            nonceSlot := keccak256(0x00, 0x40)
        }
    }

    function _setPendingSwapState(
        bytes32 poolIdRaw,
        uint24 clampedFeePips,
        uint24 lpFeePips,
        uint24 protocolFeePips,
        uint64 nonce,
        address signer
    ) internal {
        (bytes32 metaSlot, bytes32 nonceSlot) = _transientSlots(poolIdRaw);
        uint256 metaWord = uint256(uint160(signer))
            | (uint256(clampedFeePips) << 160)
            | (uint256(lpFeePips) << 184)
            | (uint256(protocolFeePips) << 208)
            | (uint256(1) << 232);
        uint256 nonceWord = uint256(nonce);
        assembly ("memory-safe") {
            tstore(metaSlot, metaWord)
            tstore(nonceSlot, nonceWord)
        }
    }

    function _clearPendingSwapState(bytes32 poolIdRaw) internal {
        (bytes32 metaSlot, bytes32 nonceSlot) = _transientSlots(poolIdRaw);
        assembly ("memory-safe") {
            tstore(metaSlot, 0)
            tstore(nonceSlot, 0)
        }
    }

    function _consumePendingSwapState(bytes32 poolIdRaw)
        internal
        returns (
            bool active,
            uint24 clampedFeePips,
            uint24 lpFeePips,
            uint24 protocolFeePips,
            uint64 nonce,
            address signer
        )
    {
        (bytes32 metaSlot, bytes32 nonceSlot) = _transientSlots(poolIdRaw);
        uint256 metaWord;
        uint256 nonceWord;
        assembly ("memory-safe") {
            metaWord := tload(metaSlot)
            nonceWord := tload(nonceSlot)
            tstore(metaSlot, 0)
            tstore(nonceSlot, 0)
        }
        active = ((metaWord >> 232) & 1) != 0;
        if (active) {
            signer = address(SafeCast.toUint160(metaWord & uint256(type(uint160).max)));
            clampedFeePips = OzSafeCast.toUint24((metaWord >> 160) & 0xFFFFFF);
            lpFeePips = OzSafeCast.toUint24((metaWord >> 184) & 0xFFFFFF);
            protocolFeePips = OzSafeCast.toUint24((metaWord >> 208) & 0xFFFFFF);
            nonce = OzSafeCast.toUint64(nonceWord);
        }
    }

    function beforeInitialize(address, PoolKey calldata, uint160)
        external
        pure
        override
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function afterInitialize(address, PoolKey calldata, uint160, int24)
        external
        pure
        override
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function beforeAddLiquidity(address, PoolKey calldata, ModifyLiquidityParams calldata, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function afterAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure override returns (bytes4, BalanceDelta) {
        revert HookNotImplemented();
    }

    function beforeRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) external pure override returns (bytes4) {
        revert HookNotImplemented();
    }

    function afterRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure override returns (bytes4, BalanceDelta) {
        revert HookNotImplemented();
    }

    function beforeDonate(address, PoolKey calldata, uint256, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        revert HookNotImplemented();
    }

    function afterDonate(address, PoolKey calldata, uint256, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        revert HookNotImplemented();
    }
}
