// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20Minimal} from "@uniswap/v4-core/src/interfaces/external/IERC20Minimal.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {IAdaptiveFeeHookVerifier} from "../src/interfaces/IAdaptiveFeeHookVerifier.sol";
import {ILiquidityShieldV4Hook} from "../src/interfaces/ILiquidityShieldV4Hook.sol";
import {MinimalV4Router} from "../src/MinimalV4Router.sol";

interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function envUint(string calldata name) external view returns (uint256);
    function envOr(string calldata name, uint256 defaultValue) external view returns (uint256);
    function addr(uint256 privateKey) external pure returns (address);
    function sign(uint256 privateKey, bytes32 digest)
        external
        pure
        returns (uint8 v, bytes32 r, bytes32 s);
    function prank(address msgSender) external;
    function startPrank(address msgSender) external;
    function stopPrank() external;
    function deal(address to, uint256 give) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
    function startBroadcast(uint256 privateKey) external;
    function stopBroadcast() external;
}

interface IWETH {
    function deposit() external payable;
}

/// @title RunMainnetSmokeSwap
/// @notice End-to-end Ethereum Mainnet (Chain ID 1) smoke-test script for the live deployed
///         `LiquidityShieldV4Hook` (`0x2aceC208...40c4`) and `AdaptiveFeeHookVerifier`
///         (`0x10FaEd56...708e`).
///         - `dryRunFork()`: executes on a local Anvil Mainnet fork ($0 gas, zero live broadcast)
///           using real Mainnet `PoolManager`, `USDC`, `WETH`, `Hook`, and `Verifier`.
///         - `run()`: production Mainnet broadcast entrypoint using `PRIVATE_KEY` & `SIGNER_PK`.
contract RunMainnetSmokeSwap {
    using PoolIdLibrary for PoolKey;

    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    address public constant MAINNET_POOL_MANAGER = 0x000000000004444c5dc75cB358380D2e3dE08A90;
    address public constant MAINNET_HOOK = 0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4;
    address public constant MAINNET_VERIFIER = 0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e;
    address public constant MAINNET_COLD_OWNER = 0x70e0939CF2bCDF5229aAe5fa882b0789BA550122;

    // Canonical Mainnet tokens (sorted: USDC < WETH)
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48; // 6 decimals
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2; // 18 decimals

    // Well-funded Mainnet USDC holder used ONLY in local fork dry-run
    address internal constant FORK_USDC_WHALE = 0x37305B1cD40574E4C5Ce33f8e8306Be057fD7341;

    // keccak256("DynamicFeeApplied(bytes32,address,uint24,uint24,uint24,uint64,address)")
    bytes32 internal constant TOPIC_DYNAMIC_FEE_APPLIED =
        0x986cb0fba529c8b48325f72eaff582e880e53a373aa96352e8a5010d2d571cbc;

    // Tick ~200_000 corresponds to ~1 ETH ≈ $2,060 in raw USDC(6)/WETH(18) units:
    // sqrtPriceX96 = sqrt(1e18 / (2060 * 1e6)) * 2^96 ≈ 1.7455e33
    uint160 public constant INITIAL_SQRT_PRICE_X96 = 1_745_500_000_000_000_000_000_000_000_000_000;
    int24 public constant TICK_SPACING = 10;
    int24 public constant TICK_LOWER = 190_000;
    int24 public constant TICK_UPPER = 210_000;

    /// @notice Local Anvil Ethereum Mainnet fork dry-run ($0 cost, no live broadcast).
    function dryRunFork()
        external
        returns (
            address routerAddr,
            bytes32 poolId,
            int128 amountOutWeth,
            uint256 accruedProtocolFeeWeth,
            bool dynamicFeeEventSeen
        )
    {
        require(block.chainid == 1, "RunMainnetSmokeSwap: must run on Mainnet fork (chainId 1)");

        ILiquidityShieldV4Hook hook = ILiquidityShieldV4Hook(MAINNET_HOOK);
        IAdaptiveFeeHookVerifier verifier = IAdaptiveFeeHookVerifier(MAINNET_VERIFIER);

        // Deterministic fork-only test signer & trader
        uint256 forkSignerPk = 0xBEEF01;
        address forkSigner = vm.addr(forkSignerPk);
        address trader = address(0xCAFE01);

        // Authorize forkSigner on the forked Mainnet verifier via Cold Owner impersonation
        vm.prank(MAINNET_COLD_OWNER);
        verifier.setAuthorizedSigner(forkSigner, true);

        // Fund trader on fork with 2 ETH (wrap 1 ETH -> WETH) and 2,500 USDC
        vm.deal(trader, 2 ether);
        vm.prank(trader);
        IWETH(WETH).deposit{value: 1 ether}();

        vm.prank(FORK_USDC_WHALE);
        require(IERC20Minimal(USDC).transfer(trader, 2500e6), "Fork USDC transfer failed");

        vm.startPrank(trader);

        // 1. Deploy stateless MinimalV4Router
        MinimalV4Router router = new MinimalV4Router(IPoolManager(MAINNET_POOL_MANAGER));
        routerAddr = address(router);

        // 2. Initialize dynamic-fee USDC/WETH pool bound to live Mainnet LiquidityShieldV4Hook
        PoolKey memory key = router.buildPoolKey(USDC, WETH, TICK_SPACING, IHooks(MAINNET_HOOK));
        poolId = PoolId.unwrap(key.toId());
        router.initializePool(key, INITIAL_SQRT_PRICE_X96);

        // 3. Approve router & seed small liquidity (~$200 equivalent)
        IERC20Minimal(USDC).approve(routerAddr, type(uint256).max);
        IERC20Minimal(WETH).approve(routerAddr, type(uint256).max);
        router.modifyLiquidity(key, TICK_LOWER, TICK_UPPER, int256(1e13));

        // Verify zero residual tokens in router after seeding
        require(IERC20Minimal(USDC).balanceOf(routerAddr) == 0, "Router retained USDC after seed");
        require(IERC20Minimal(WETH).balanceOf(routerAddr) == 0, "Router retained WETH after seed");

        // 4. Sign canonical 384-byte EIP-712 DynamicFeeOverride (10 bps = 1000 pips)
        uint24 requestedFeePips = 1000;
        uint64 nonce = 1;
        bytes memory hookData = _signHookData(
            verifier,
            forkSignerPk,
            poolId,
            requestedFeePips,
            uint64(block.number + 5),
            uint64((block.timestamp + 120) * 1000),
            nonce
        );
        require(hookData.length == 384, "Non-canonical hookData length");

        // 5. Execute live swap (50 USDC -> WETH) and record logs
        uint256 accruedBefore = hook.accruedProtocolFeesByCurrency(Currency.wrap(WETH));
        vm.recordLogs();
        BalanceDelta swapDelta = router.swapExactIn(key, true, 50e6, hookData);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        vm.stopPrank();

        amountOutWeth = swapDelta.amount1();
        require(amountOutWeth > 0, "Swap output WETH == 0");

        uint256 accruedAfter = hook.accruedProtocolFeesByCurrency(Currency.wrap(WETH));
        accruedProtocolFeeWeth = accruedAfter - accruedBefore;
        require(accruedProtocolFeeWeth > 0, "No protocol fee accrued");
        require(verifier.usedNonces(poolId, nonce), "Nonce not consumed");

        // Verify zero residual tokens in router after swap
        require(IERC20Minimal(USDC).balanceOf(routerAddr) == 0, "Router retained USDC after swap");
        require(IERC20Minimal(WETH).balanceOf(routerAddr) == 0, "Router retained WETH after swap");

        // Assert DynamicFeeApplied event was emitted by MAINNET_HOOK for this poolId
        for (uint256 i = 0; i < logs.length; ++i) {
            if (
                logs[i].emitter == MAINNET_HOOK && logs[i].topics.length >= 2
                    && logs[i].topics[0] == TOPIC_DYNAMIC_FEE_APPLIED && logs[i].topics[1] == poolId
            ) {
                dynamicFeeEventSeen = true;
                break;
            }
        }
        require(dynamicFeeEventSeen, "DynamicFeeApplied event not emitted");
    }

    /// @notice Production Ethereum Mainnet broadcast entrypoint (requires PRIVATE_KEY & SIGNER_PK).
    function run() external {
        require(block.chainid == 1, "RunMainnetSmokeSwap: must run on Ethereum Mainnet");
        uint256 deployerPk = vm.envUint("PRIVATE_KEY");
        uint256 signerPk = vm.envUint("SIGNER_PK");
        uint256 swapUsdcAmount = vm.envOr("SWAP_USDC_AMOUNT", uint256(10e6)); // default 10 USDC
        int256 liquidityDelta = int256(vm.envOr("LIQUIDITY_DELTA", uint256(1e13)));
        uint24 feePips = uint24(vm.envOr("FEE_PIPS", uint256(1000)));
        uint64 nonce = uint64(vm.envOr("NONCE", uint256(1)));

        ILiquidityShieldV4Hook hook = ILiquidityShieldV4Hook(MAINNET_HOOK);
        IAdaptiveFeeHookVerifier verifier = IAdaptiveFeeHookVerifier(MAINNET_VERIFIER);

        vm.startBroadcast(deployerPk);
        MinimalV4Router router = new MinimalV4Router(IPoolManager(MAINNET_POOL_MANAGER));
        PoolKey memory key = router.buildPoolKey(USDC, WETH, TICK_SPACING, IHooks(MAINNET_HOOK));
        bytes32 poolId = PoolId.unwrap(key.toId());

        router.initializePool(key, INITIAL_SQRT_PRICE_X96);
        IERC20Minimal(USDC).approve(address(router), type(uint256).max);
        IERC20Minimal(WETH).approve(address(router), type(uint256).max);
        router.modifyLiquidity(key, TICK_LOWER, TICK_UPPER, liquidityDelta);

        bytes memory hookData = _signHookData(
            verifier,
            signerPk,
            poolId,
            feePips,
            uint64(block.number + 5),
            uint64((block.timestamp + 120) * 1000),
            nonce
        );
        router.swapExactIn(key, true, swapUsdcAmount, hookData);
        vm.stopBroadcast();

        require(
            hook.accruedProtocolFeesByCurrency(Currency.wrap(WETH)) > 0,
            "RunMainnetSmokeSwap: protocol fee not accrued"
        );
    }

    function _signHookData(
        IAdaptiveFeeHookVerifier verifier,
        uint256 signerPk,
        bytes32 poolId,
        uint24 feePips,
        uint64 validUntilBlock,
        uint64 validUntilTimestampMs,
        uint64 nonce
    ) internal view returns (bytes memory) {
        IAdaptiveFeeHookVerifier.DynamicFeeOverride memory data =
            IAdaptiveFeeHookVerifier.DynamicFeeOverride({
                chainId: block.chainid,
                pool: MAINNET_POOL_MANAGER,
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
