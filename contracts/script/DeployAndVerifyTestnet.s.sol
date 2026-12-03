// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20Minimal} from "@uniswap/v4-core/src/interfaces/external/IERC20Minimal.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {AdaptiveFeeHookVerifier} from "../src/AdaptiveFeeHookVerifier.sol";
import {LiquidityShieldV4Hook} from "../src/LiquidityShieldV4Hook.sol";

/// @notice Minimal Foundry cheatcode interface avoiding external `forge-std` dependencies.
interface Vm {
    function envOr(string calldata name, uint256 defaultValue) external view returns (uint256);
    function envOr(string calldata name, address defaultValue) external view returns (address);
    function addr(uint256 privateKey) external pure returns (address);
    function sign(uint256 privateKey, bytes32 digest)
        external
        pure
        returns (uint8 v, bytes32 r, bytes32 s);
    function getCode(string calldata artifactPath) external view returns (bytes memory);
    function startBroadcast(uint256 privateKey) external;
    function stopBroadcast() external;
}

/// @title TestnetMockERC20
/// @notice Minimal mintable ERC-20 test token for public testnet verification pools.
contract TestnetMockERC20 is IERC20Minimal {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;

    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public override allowance;

    constructor(string memory name_, string memory symbol_) {
        name = name_;
        symbol = symbol_;
    }

    function mint(address to, uint256 amount) external {
        require(to != address(0), "ZERO_ADDRESS");
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function approve(address spender, uint256 amount) external override returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address recipient, uint256 amount) external override returns (bool) {
        return _transfer(msg.sender, recipient, amount);
    }

    function transferFrom(address sender, address recipient, uint256 amount)
        external
        override
        returns (bool)
    {
        uint256 allowed = allowance[sender][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "INSUFFICIENT_ALLOWANCE");
            allowance[sender][msg.sender] = allowed - amount;
        }
        return _transfer(sender, recipient, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal returns (bool) {
        require(to != address(0), "ZERO_ADDRESS");
        require(balanceOf[from] >= amount, "INSUFFICIENT_BALANCE");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}

/// @title TestnetScenarioExecutor
/// @notice Executes pool initialization, liquidity seeding, and 5 verification swap scenarios
///         against a live Uniswap v4 `PoolManager` via `IUnlockCallback`.
contract TestnetScenarioExecutor is IUnlockCallback {
    using PoolIdLibrary for PoolKey;

    uint160 internal constant MIN_SQRT_PRICE_LIMIT = 4_295_128_740;
    uint160 internal constant MAX_SQRT_PRICE_LIMIT =
        1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341;
    uint160 internal constant SQRT_PRICE_1_1 = 79_228_162_514_264_337_593_543_950_336;

    enum Action {
        SeedLiquidity,
        ExecuteSwap
    }

    IPoolManager public immutable poolManager;
    LiquidityShieldV4Hook public immutable hook;
    AdaptiveFeeHookVerifier public immutable verifier;
    address public immutable owner;
    PoolKey public poolKey;
    bytes32 public immutable poolId;

    event TestnetSuiteInitialized(
        address indexed poolManager,
        address indexed hook,
        address indexed verifier,
        bytes32 poolId,
        address currency0,
        address currency1,
        int24 initialTick,
        uint128 liquiditySeeded
    );

    event ScenarioReceipt(
        uint8 indexed scenarioId,
        string label,
        bool zeroForOne,
        uint256 amountIn,
        uint256 amountOut,
        uint24 requestedFeePips,
        uint24 appliedTotalFeePips,
        uint24 lpFeePips,
        uint24 protocolFeePips,
        uint256 protocolFeeAccrued,
        bool fallbackTriggered,
        uint64 nonce
    );

    error UnauthorizedCallback();
    error InsufficientSwapOutput();

    constructor(
        IPoolManager _poolManager,
        LiquidityShieldV4Hook _hook,
        AdaptiveFeeHookVerifier _verifier,
        Currency _currency0,
        Currency _currency1,
        address _owner
    ) {
        poolManager = _poolManager;
        hook = _hook;
        verifier = _verifier;
        owner = _owner;
        poolKey = PoolKey({
            currency0: _currency0,
            currency1: _currency1,
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 10,
            hooks: IHooks(address(_hook))
        });
        poolId = PoolId.unwrap(poolKey.toId());
    }

    function initializeAndSeedLiquidity(uint128 liquidityAmount)
        external
        returns (int24 initialTick)
    {
        initialTick = poolManager.initialize(poolKey, SQRT_PRICE_1_1);
        poolManager.unlock(
            abi.encode(Action.SeedLiquidity, liquidityAmount, false, uint256(0), bytes(""))
        );
        emit TestnetSuiteInitialized(
            address(poolManager),
            address(hook),
            address(verifier),
            poolId,
            Currency.unwrap(poolKey.currency0),
            Currency.unwrap(poolKey.currency1),
            initialTick,
            liquidityAmount
        );
    }

    function runScenarioSwap(
        uint8 scenarioId,
        string calldata label,
        bool zeroForOne,
        uint256 amountIn,
        uint24 requestedFeePips,
        uint64 nonce,
        bytes calldata hookData
    ) external returns (uint256 amountOut, uint256 protocolFeeDelta) {
        Currency outCurrency = zeroForOne ? poolKey.currency1 : poolKey.currency0;
        uint256 accruedBefore = hook.accruedProtocolFeesByCurrency(outCurrency);

        bytes memory res = poolManager.unlock(
            abi.encode(Action.ExecuteSwap, uint128(0), zeroForOne, amountIn, hookData)
        );
        amountOut = abi.decode(res, (uint256));
        if (amountOut == 0) revert InsufficientSwapOutput();

        uint256 accruedAfter = hook.accruedProtocolFeesByCurrency(outCurrency);
        protocolFeeDelta = accruedAfter - accruedBefore;

        bool fallbackTriggered = (protocolFeeDelta == 0 && hook.protocolFeeShareBps() > 0);
        uint24 appliedTotalFeePips;
        uint24 protocolFeePips;
        uint24 lpFeePips;

        if (fallbackTriggered) {
            appliedTotalFeePips = hook.defaultPoolFeeBps();
            protocolFeePips = 0;
            lpFeePips = appliedTotalFeePips;
        } else {
            uint24 minFee = hook.minFeePips();
            uint24 maxFee = hook.maxFeePips();
            appliedTotalFeePips = requestedFeePips < minFee
                ? minFee
                : (requestedFeePips > maxFee ? maxFee : requestedFeePips);
            protocolFeePips = uint24(
                (uint256(appliedTotalFeePips) * uint256(hook.protocolFeeShareBps()))
                    / uint256(hook.BPS_DENOMINATOR())
            );
            lpFeePips = appliedTotalFeePips - protocolFeePips;
        }

        emit ScenarioReceipt(
            scenarioId,
            label,
            zeroForOne,
            amountIn,
            amountOut,
            requestedFeePips,
            appliedTotalFeePips,
            lpFeePips,
            protocolFeePips,
            protocolFeeDelta,
            fallbackTriggered,
            nonce
        );
    }

    function unlockCallback(bytes calldata data) external override returns (bytes memory) {
        if (msg.sender != address(poolManager)) revert UnauthorizedCallback();

        (
            Action action,
            uint128 liquidityAmount,
            bool zeroForOne,
            uint256 amountIn,
            bytes memory hookData
        ) = abi.decode(data, (Action, uint128, bool, uint256, bytes));

        if (action == Action.SeedLiquidity) {
            (BalanceDelta callerDelta,) = poolManager.modifyLiquidity(
                poolKey,
                ModifyLiquidityParams({
                    tickLower: -600,
                    tickUpper: 600,
                    liquidityDelta: int256(uint256(liquidityAmount)),
                    salt: bytes32(0)
                }),
                ""
            );
            _settleDelta(poolKey.currency0, callerDelta.amount0());
            _settleDelta(poolKey.currency1, callerDelta.amount1());
            return "";
        }

        BalanceDelta swapDelta = poolManager.swap(
            poolKey,
            SwapParams({
                zeroForOne: zeroForOne,
                amountSpecified: -int256(amountIn),
                sqrtPriceLimitX96: zeroForOne ? MIN_SQRT_PRICE_LIMIT : MAX_SQRT_PRICE_LIMIT
            }),
            hookData
        );

        _settleDelta(poolKey.currency0, swapDelta.amount0());
        _settleDelta(poolKey.currency1, swapDelta.amount1());

        int128 rawOut = zeroForOne ? swapDelta.amount1() : swapDelta.amount0();
        uint256 amountOut = rawOut > 0 ? uint256(int256(rawOut)) : 0;
        return abi.encode(amountOut);
    }

    function _settleDelta(Currency currency, int128 delta) internal {
        if (delta < 0) {
            uint256 amountOwed = uint256(int256(-delta));
            poolManager.sync(currency);
            require(
                IERC20Minimal(Currency.unwrap(currency)).transfer(address(poolManager), amountOwed),
                "SETTLE_TRANSFER_FAILED"
            );
            poolManager.settle();
        } else if (delta > 0) {
            poolManager.take(currency, address(this), uint256(int256(delta)));
        }
    }
}

/// @title DeployAndVerifyTestnet
/// @notice End-to-end deterministic deployment and 5-scenario live verification suite for
///         Base Sepolia (84532), Arbitrum Sepolia (421614), and local Anvil forks.
contract DeployAndVerifyTestnet {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    /// @notice Canonical deterministic CREATE2 deployer used by Foundry `new {salt: ...}`.
    address internal constant CREATE2_FACTORY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    /// @notice Canonical Uniswap v4 PoolManager addresses across public networks.
    address internal constant BASE_SEPOLIA_POOL_MANAGER =
        0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408;
    address internal constant ARBITRUM_SEPOLIA_POOL_MANAGER =
        0xFB3e0C6F74eB1a21CC1Da29aeC80D2Dfe6C9a317;
    address internal constant MAINNET_POOL_MANAGER = 0x000000000004444c5dc75cB358380D2e3dE08A90;

    /// @notice Exact LiquidityShieldV4Hook permission bitmask (`0x00C4`).
    uint160 internal constant TARGET_HOOK_FLAGS =
        Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    /// @dev Default Anvil account #0 key used ONLY when `PRIVATE_KEY` env var is unset in local dry-run.
    uint256 internal constant ANVIL_DEFAULT_PK =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;

    uint24 internal constant DEFAULT_POOL_FEE_BPS = 500; // 5 bps
    uint24 internal constant MIN_FEE_PIPS = 100; // 1 bps
    uint24 internal constant MAX_FEE_PIPS = 10_000; // 100 bps
    uint16 internal constant PROTOCOL_FEE_SHARE_BPS = 1500; // 15.00%
    uint256 internal constant SWAP_AMOUNT_IN = 1000 ether;
    uint128 internal constant INITIAL_LIQUIDITY = 10_000_000 ether;

    function run() external {
        uint256 deployerPk = vm.envOr("PRIVATE_KEY", ANVIL_DEFAULT_PK);
        address deployer = vm.addr(deployerPk);

        uint256 oraclePk = vm.envOr("ORACLE_SIGNER_PRIVATE_KEY", uint256(0));
        if (oraclePk == 0) {
            oraclePk = uint256(
                keccak256(abi.encodePacked(deployerPk, "LIQUIDITYSHIELD_TESTNET_ORACLE_V1"))
            );
        }
        address oracleSigner = vm.addr(oraclePk);

        uint256 attackerPk = uint256(keccak256("LIQUIDITYSHIELD_TESTNET_UNAUTHORIZED_SIGNER"));
        require(vm.addr(attackerPk) != oracleSigner, "DeployTestnet: attacker == oracle");

        address configuredPoolManager = vm.envOr("POOL_MANAGER", address(0));

        vm.startBroadcast(deployerPk);
        (
            IPoolManager poolManager,
            AdaptiveFeeHookVerifier verifier,
            LiquidityShieldV4Hook hook,
            Currency currency0,
            Currency currency1,
            TestnetScenarioExecutor executor
        ) = _deployAndSeedStack(deployer, oracleSigner, configuredPoolManager);

        _executeAndVerifyFiveScenarios(poolManager, verifier, executor, oraclePk, attackerPk);

        // Final Zero-Principal Custody Verification
        require(address(hook).balance == 0, "ZeroCustody: hook ETH != 0");
        require(
            IERC20Minimal(Currency.unwrap(currency0)).balanceOf(address(hook)) == 0,
            "ZeroCustody: hook token0 != 0"
        );
        require(
            IERC20Minimal(Currency.unwrap(currency1)).balanceOf(address(hook)) == 0,
            "ZeroCustody: hook token1 != 0"
        );
        vm.stopBroadcast();
    }

    function _deployAndSeedStack(
        address deployer,
        address oracleSigner,
        address configuredPoolManager
    )
        internal
        returns (
            IPoolManager poolManager,
            AdaptiveFeeHookVerifier verifier,
            LiquidityShieldV4Hook hook,
            Currency currency0,
            Currency currency1,
            TestnetScenarioExecutor executor
        )
    {
        poolManager = _resolveOrDeployPoolManager(configuredPoolManager);

        address[] memory initialSigners = new address[](1);
        initialSigners[0] = oracleSigner;
        verifier = new AdaptiveFeeHookVerifier(deployer, initialSigners);

        (bytes32 hookSalt, address predictedHook, bytes memory hookInitCode) = _mineHookSalt(
            CREATE2_FACTORY,
            poolManager,
            verifier,
            deployer,
            deployer,
            DEFAULT_POOL_FEE_BPS,
            MIN_FEE_PIPS,
            MAX_FEE_PIPS,
            PROTOCOL_FEE_SHARE_BPS
        );

        (bool deployedOk,) = CREATE2_FACTORY.call(abi.encodePacked(hookSalt, hookInitCode));
        require(deployedOk && predictedHook.code.length > 0, "DeployTestnet: Hook CREATE2 failed");
        hook = LiquidityShieldV4Hook(predictedHook);
        require(
            (uint160(address(hook)) & Hooks.ALL_HOOK_MASK) == TARGET_HOOK_FLAGS,
            "DeployTestnet: Hook mask != 0x00C4"
        );

        verifier.setAuthorizedCaller(address(hook), true);

        (currency0, currency1) = _deploySortedTestTokens();

        executor = new TestnetScenarioExecutor(
            poolManager, hook, verifier, currency0, currency1, deployer
        );

        TestnetMockERC20(Currency.unwrap(currency0)).mint(address(executor), 100_000_000 ether);
        TestnetMockERC20(Currency.unwrap(currency1)).mint(address(executor), 100_000_000 ether);

        executor.initializeAndSeedLiquidity(INITIAL_LIQUIDITY);
    }

    function _executeAndVerifyFiveScenarios(
        IPoolManager poolManager,
        AdaptiveFeeHookVerifier verifier,
        TestnetScenarioExecutor executor,
        uint256 oraclePk,
        uint256 attackerPk
    ) internal {
        bytes32 poolId = executor.poolId();
        uint64 validBlock = uint64(block.number + 500);
        uint64 validTsMs = uint64((block.timestamp + 3600) * 1000);

        // Scenario 1: Benign Flow (Baseline 5 bps valid EIP-712 payload)
        bytes memory hookData1 = _signOverride(
            verifier,
            oraclePk,
            address(poolManager),
            poolId,
            DEFAULT_POOL_FEE_BPS,
            validBlock,
            validTsMs,
            1
        );
        (uint256 out1, uint256 fee1) = executor.runScenarioSwap(
            1,
            "Benign Flow (Baseline 5 bps)",
            true,
            SWAP_AMOUNT_IN,
            DEFAULT_POOL_FEE_BPS,
            1,
            hookData1
        );
        require(verifier.usedNonces(poolId, 1), "Scenario 1: nonce 1 not consumed");
        require(fee1 > 0 && out1 > 0, "Scenario 1: expected protocol fee & output");

        // Scenario 2: Adverse/Toxic Flow Protection (100 bps dynamic fee override)
        bytes memory hookData2 = _signOverride(
            verifier, oraclePk, address(poolManager), poolId, MAX_FEE_PIPS, validBlock, validTsMs, 2
        );
        (uint256 out2, uint256 fee2) = executor.runScenarioSwap(
            2,
            "Toxic Flow Shield (100 bps Override)",
            true,
            SWAP_AMOUNT_IN,
            MAX_FEE_PIPS,
            2,
            hookData2
        );
        require(verifier.usedNonces(poolId, 2), "Scenario 2: nonce 2 not consumed");
        require(out2 < out1 && (out1 - out2) > 9 ether, "Scenario 2: insufficient fee delta");
        require(fee2 > fee1 * 15, "Scenario 2: expected ~20x protocol fee uplift");

        // Scenario 3: Expired Signature Fallback (Liveness Guarantee)
        uint64 expiredBlock = block.number > 1 ? uint64(block.number - 1) : 0;
        uint64 expiredTsMs = uint64((block.timestamp > 60 ? block.timestamp - 60 : 0) * 1000);
        bytes memory hookData3 = _signOverride(
            verifier,
            oraclePk,
            address(poolManager),
            poolId,
            MAX_FEE_PIPS,
            expiredBlock,
            expiredTsMs,
            3
        );
        (uint256 out3, uint256 fee3) = executor.runScenarioSwap(
            3,
            "Expired Signature Fallback (5 bps)",
            true,
            SWAP_AMOUNT_IN,
            MAX_FEE_PIPS,
            3,
            hookData3
        );
        require(!verifier.usedNonces(poolId, 3), "Scenario 3: expired nonce consumed");
        require(out3 > out2 && fee3 == 0, "Scenario 3: expected calm fallback");

        // Scenario 4a: Replay Defense (Re-submitting consumed Scenario 2 payload)
        (uint256 out4a, uint256 fee4a) = executor.runScenarioSwap(
            4,
            "Replay Defense (Reused Nonce Fallback)",
            true,
            SWAP_AMOUNT_IN,
            MAX_FEE_PIPS,
            2,
            hookData2
        );
        require(out4a > out2 && fee4a == 0, "Scenario 4a: replay was not rejected to fallback");

        // Scenario 4b: Unauthorized Signer Defense
        bytes memory hookData4b = _signOverride(
            verifier,
            attackerPk,
            address(poolManager),
            poolId,
            MAX_FEE_PIPS,
            validBlock,
            validTsMs,
            4
        );
        (uint256 out4b, uint256 fee4b) = executor.runScenarioSwap(
            5,
            "Invalid Signer Defense (Fallback)",
            true,
            SWAP_AMOUNT_IN,
            MAX_FEE_PIPS,
            4,
            hookData4b
        );
        require(!verifier.usedNonces(poolId, 4), "Scenario 4b: unauthorized nonce consumed");
        require(out4b > out2 && fee4b == 0, "Scenario 4b: unauthorized signer not rejected");

        // Scenario 5: Empty hookData Permissionless Swap
        (uint256 out5, uint256 fee5) = executor.runScenarioSwap(
            6, "Empty hookData Permissionless Swap", true, SWAP_AMOUNT_IN, 0, 0, ""
        );
        require(out5 > out2 && fee5 == 0, "Scenario 5: empty hookData fallback failed");
    }

    function _resolveOrDeployPoolManager(address configured) internal returns (IPoolManager) {
        if (configured != address(0)) {
            require(configured.code.length > 0, "DeployTestnet: configured PoolManager has no code");
            return IPoolManager(configured);
        }

        if (block.chainid == 84_532 && BASE_SEPOLIA_POOL_MANAGER.code.length > 0) {
            return IPoolManager(BASE_SEPOLIA_POOL_MANAGER);
        }
        if (block.chainid == 421_614 && ARBITRUM_SEPOLIA_POOL_MANAGER.code.length > 0) {
            return IPoolManager(ARBITRUM_SEPOLIA_POOL_MANAGER);
        }
        if (block.chainid == 1 && MAINNET_POOL_MANAGER.code.length > 0) {
            return IPoolManager(MAINNET_POOL_MANAGER);
        }

        bytes memory fallbackBytecode =
            vm.getCode("FallbackTestnetPoolManager.sol:FallbackTestnetPoolManager");
        address fallbackAddr;
        assembly ("memory-safe") {
            fallbackAddr := create(0, add(fallbackBytecode, 0x20), mload(fallbackBytecode))
        }
        require(fallbackAddr != address(0), "DeployTestnet: fallback PoolManager deploy failed");
        return IPoolManager(fallbackAddr);
    }

    function _mineHookSalt(
        address create2Deployer,
        IPoolManager poolManager,
        AdaptiveFeeHookVerifier verifier,
        address owner,
        address feeRecipient,
        uint24 defaultFeeBps,
        uint24 minFeePips,
        uint24 maxFeePips,
        uint16 protocolShareBps
    ) internal view returns (bytes32 salt, address predicted, bytes memory creationCode) {
        creationCode = abi.encodePacked(
            vm.getCode("LiquidityShieldV4Hook.sol:LiquidityShieldV4Hook"),
            abi.encode(
                poolManager,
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

        for (uint256 s = 0;; ++s) {
            bytes32 candidate = bytes32(s);
            address candidateAddr = address(
                uint160(
                    uint256(
                        keccak256(
                            abi.encodePacked(bytes1(0xff), create2Deployer, candidate, initCodeHash)
                        )
                    )
                )
            );
            if (
                (uint160(candidateAddr) & Hooks.ALL_HOOK_MASK) == TARGET_HOOK_FLAGS
                    && candidateAddr.code.length == 0
            ) {
                return (candidate, candidateAddr, creationCode);
            }
        }
    }

    function _deploySortedTestTokens() internal returns (Currency currency0, Currency currency1) {
        TestnetMockERC20 tokenA = new TestnetMockERC20("LiquidityShield Test USD", "lsUSD");
        TestnetMockERC20 tokenB = new TestnetMockERC20("LiquidityShield Test ETH", "lsWETH");
        if (address(tokenA) < address(tokenB)) {
            currency0 = Currency.wrap(address(tokenA));
            currency1 = Currency.wrap(address(tokenB));
        } else {
            currency0 = Currency.wrap(address(tokenB));
            currency1 = Currency.wrap(address(tokenA));
        }
    }

    function _signOverride(
        AdaptiveFeeHookVerifier verifier,
        uint256 signerPk,
        address poolManagerAddr,
        bytes32 poolId,
        uint24 feePips,
        uint64 validUntilBlock,
        uint64 validUntilTimestampMs,
        uint64 nonce
    ) internal view returns (bytes memory) {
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
