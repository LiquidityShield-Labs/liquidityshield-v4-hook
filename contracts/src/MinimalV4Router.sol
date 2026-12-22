// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";

/// @title MinimalV4Router
/// @notice Stateless, non-custodial Uniswap v4 router for pool initialization, liquidity
///         provisioning, and signed `hookData` swaps. Pulls owed inputs directly from `payer`
///         via `transferFrom` and sends outputs directly to `recipient`, leaving zero residual
///         token balances in this contract.
contract MinimalV4Router is IUnlockCallback {
    uint160 internal constant MIN_SQRT_PRICE_LIMIT = 4_295_128_740;
    uint160 internal constant MAX_SQRT_PRICE_LIMIT =
        1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341;

    IPoolManager public immutable poolManager;

    error OnlyPoolManager();
    error TransferFromFailed();

    struct CallbackData {
        uint8 mode; // 0 = modifyLiquidity, 1 = swap
        address payer;
        address recipient;
        PoolKey key;
        int24 tickLower;
        int24 tickUpper;
        int256 liquidityDelta;
        bool zeroForOne;
        int256 amountSpecified;
        bytes hookData;
    }

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    function buildPoolKey(address tokenA, address tokenB, int24 tickSpacing, IHooks hook)
        external
        pure
        returns (PoolKey memory key)
    {
        (address t0, address t1) = tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
        key = PoolKey({
            currency0: Currency.wrap(t0),
            currency1: Currency.wrap(t1),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: tickSpacing,
            hooks: hook
        });
    }

    function initializePool(PoolKey calldata key, uint160 sqrtPriceX96) external returns (int24) {
        return poolManager.initialize(key, sqrtPriceX96);
    }

    function modifyLiquidity(
        PoolKey calldata key,
        int24 tickLower,
        int24 tickUpper,
        int256 liquidityDelta
    ) external returns (BalanceDelta delta) {
        bytes memory res = poolManager.unlock(
            abi.encode(
                CallbackData({
                    mode: 0,
                    payer: msg.sender,
                    recipient: msg.sender,
                    key: key,
                    tickLower: tickLower,
                    tickUpper: tickUpper,
                    liquidityDelta: liquidityDelta,
                    zeroForOne: false,
                    amountSpecified: 0,
                    hookData: ""
                })
            )
        );
        delta = abi.decode(res, (BalanceDelta));
    }

    function swapExactIn(
        PoolKey calldata key,
        bool zeroForOne,
        uint256 amountIn,
        bytes calldata hookData
    ) external returns (BalanceDelta delta) {
        bytes memory res = poolManager.unlock(
            abi.encode(
                CallbackData({
                    mode: 1,
                    payer: msg.sender,
                    recipient: msg.sender,
                    key: key,
                    tickLower: 0,
                    tickUpper: 0,
                    liquidityDelta: 0,
                    zeroForOne: zeroForOne,
                    amountSpecified: -int256(amountIn),
                    hookData: hookData
                })
            )
        );
        delta = abi.decode(res, (BalanceDelta));
    }

    function unlockCallback(bytes calldata raw) external override returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();

        CallbackData memory cb = abi.decode(raw, (CallbackData));
        BalanceDelta delta;

        if (cb.mode == 0) {
            (delta,) = poolManager.modifyLiquidity(
                cb.key,
                ModifyLiquidityParams({
                    tickLower: cb.tickLower,
                    tickUpper: cb.tickUpper,
                    liquidityDelta: cb.liquidityDelta,
                    salt: bytes32(0)
                }),
                ""
            );
        } else {
            delta = poolManager.swap(
                cb.key,
                SwapParams({
                    zeroForOne: cb.zeroForOne,
                    amountSpecified: cb.amountSpecified,
                    sqrtPriceLimitX96: cb.zeroForOne ? MIN_SQRT_PRICE_LIMIT : MAX_SQRT_PRICE_LIMIT
                }),
                cb.hookData
            );
        }

        _settle(cb.key.currency0, delta.amount0(), cb.payer, cb.recipient);
        _settle(cb.key.currency1, delta.amount1(), cb.payer, cb.recipient);
        return abi.encode(delta);
    }

    function _settle(Currency currency, int128 amountDelta, address payer, address recipient)
        internal
    {
        if (amountDelta < 0) {
            uint256 owed = uint256(int256(-amountDelta));
            poolManager.sync(currency);
            _safeTransferFrom(Currency.unwrap(currency), payer, address(poolManager), owed);
            poolManager.settle();
        } else if (amountDelta > 0) {
            poolManager.take(currency, recipient, uint256(int256(amountDelta)));
        }
    }

    function _safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        (bool ok, bytes memory ret) =
            token.call(abi.encodeWithSelector(0x23b872dd, from, to, amount));
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) {
            revert TransferFromFailed();
        }
    }
}
