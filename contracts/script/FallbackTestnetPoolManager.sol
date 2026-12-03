// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20Minimal} from "@uniswap/v4-core/src/interfaces/external/IERC20Minimal.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {BalanceDelta, toBalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";

/// @title FallbackTestnetPoolManager
/// @notice Minimal Uniswap v4 `PoolManager` fallback used ONLY when running on an isolated
///         local Anvil instance without a forked canonical `PoolManager`.
contract FallbackTestnetPoolManager {
    using PoolIdLibrary for PoolKey;
    using LPFeeLibrary for uint24;

    mapping(address owner => mapping(uint256 id => uint256 balance)) public balanceOf;
    mapping(bytes32 poolId => bool) public poolInitialized;
    mapping(bytes32 poolId => uint128) public poolLiquidity;

    Currency internal _syncedCurrency;

    function initialize(PoolKey memory key, uint160) external returns (int24 tick) {
        bytes32 id = PoolId.unwrap(key.toId());
        require(!poolInitialized[id], "ALREADY_INITIALIZED");
        poolInitialized[id] = true;
        return 0;
    }

    function unlock(bytes calldata data) external returns (bytes memory) {
        return IUnlockCallback(msg.sender).unlockCallback(data);
    }

    function modifyLiquidity(
        PoolKey memory key,
        ModifyLiquidityParams memory params,
        bytes calldata
    ) external returns (BalanceDelta callerDelta, BalanceDelta feesAccrued) {
        bytes32 id = PoolId.unwrap(key.toId());
        require(poolInitialized[id], "NOT_INITIALIZED");
        require(params.liquidityDelta > 0, "ONLY_ADD");
        uint128 liq = uint128(uint256(params.liquidityDelta));
        poolLiquidity[id] += liq;
        int128 owed = -int128(int256(uint256(liq) / 10));
        callerDelta = toBalanceDelta(owed, owed);
        feesAccrued = toBalanceDelta(0, 0);
    }

    function swap(PoolKey memory key, SwapParams memory params, bytes calldata hookData)
        external
        returns (BalanceDelta swapDelta)
    {
        bytes32 id = PoolId.unwrap(key.toId());
        require(poolInitialized[id], "NOT_INITIALIZED");
        require(params.amountSpecified < 0, "ONLY_EXACT_IN");

        uint256 amountIn = uint256(-params.amountSpecified);
        (,, uint24 lpFeeOverride) = key.hooks.beforeSwap(msg.sender, key, params, hookData);

        uint24 feePips = (lpFeeOverride & LPFeeLibrary.OVERRIDE_FEE_FLAG) != 0
            ? (lpFeeOverride & ~LPFeeLibrary.OVERRIDE_FEE_FLAG)
            : (key.fee.isDynamicFee() ? uint24(500) : key.fee);
        require(feePips <= LPFeeLibrary.MAX_LP_FEE, "FEE_TOO_HIGH");

        uint256 grossOut = amountIn;
        uint256 lpFee = FullMath.mulDiv(grossOut, feePips, 1_000_000);
        uint256 netOutBeforeProtocol = grossOut - lpFee;

        BalanceDelta rawDelta = params.zeroForOne
            ? toBalanceDelta(-int128(int256(amountIn)), int128(int256(netOutBeforeProtocol)))
            : toBalanceDelta(int128(int256(netOutBeforeProtocol)), -int128(int256(amountIn)));

        (, int128 hookDeltaUnspecified) = key.hooks.afterSwap(msg.sender, key, params, rawDelta, "");

        BalanceDelta hookDelta = params.zeroForOne
            ? toBalanceDelta(0, hookDeltaUnspecified)
            : toBalanceDelta(hookDeltaUnspecified, 0);

        swapDelta = rawDelta - hookDelta;
    }

    function sync(Currency currency) external {
        _syncedCurrency = currency;
    }

    function settle() external payable returns (uint256 paid) {
        paid = 0;
    }

    function take(Currency currency, address to, uint256 amount) external {
        if (amount > 0) {
            require(IERC20Minimal(Currency.unwrap(currency)).transfer(to, amount), "TAKE_FAILED");
        }
    }

    function mint(address to, uint256 id, uint256 amount) external {
        balanceOf[to][id] += amount;
    }

    function burn(address from, uint256 id, uint256 amount) external {
        require(balanceOf[from][id] >= amount, "INSUFFICIENT_6909");
        balanceOf[from][id] -= amount;
    }
}
