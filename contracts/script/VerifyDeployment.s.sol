// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {ILiquidityShieldV4Hook} from "../src/interfaces/ILiquidityShieldV4Hook.sol";
import {IAdaptiveFeeHookVerifier} from "../src/interfaces/IAdaptiveFeeHookVerifier.sol";

/// @title VerifyDeployment
/// @notice Deterministic Ethereum Mainnet (Chain ID 1) verification script
///         validating the live deployed `LiquidityShieldV4Hook` (`0x2ace...40c4`)
///         and `AdaptiveFeeHookVerifier` (`0x10Fa...708e`) configuration and invariants.
contract VerifyDeployment {
    uint256 public constant MAINNET_CHAIN_ID = 1;
    address public constant MAINNET_POOL_MANAGER = 0x000000000004444c5dc75cB358380D2e3dE08A90;
    address public constant MAINNET_HOOK = 0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4;
    address public constant MAINNET_VERIFIER = 0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e;
    address public constant MAINNET_COLD_OWNER = 0x70e0939CF2bCDF5229aAe5fa882b0789BA550122;
    address public constant MAINNET_ATTESTOR_SIGNER = 0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336;
    uint160 public constant EXPECTED_HOOK_MASK = 0x00C4;

    function run() external view {
        require(block.chainid == MAINNET_CHAIN_ID, "VerifyDeployment: Not Ethereum Mainnet");

        ILiquidityShieldV4Hook hook = ILiquidityShieldV4Hook(MAINNET_HOOK);
        IAdaptiveFeeHookVerifier verifier = IAdaptiveFeeHookVerifier(MAINNET_VERIFIER);

        // Verify deployed bytecode exists and permission bits match 0x00C4
        require(MAINNET_HOOK.code.length > 0, "VerifyDeployment: Hook not deployed");
        require(MAINNET_VERIFIER.code.length > 0, "VerifyDeployment: Verifier not deployed");
        require(
            (uint160(MAINNET_HOOK) & Hooks.ALL_HOOK_MASK) == EXPECTED_HOOK_MASK,
            "VerifyDeployment: Hook mask mismatch"
        );

        // Verify Hook immutables, governance, and live Mainnet fee configuration
        require(
            address(hook.poolManager()) == MAINNET_POOL_MANAGER,
            "VerifyDeployment: PoolManager mismatch"
        );
        require(address(hook.verifier()) == MAINNET_VERIFIER, "VerifyDeployment: Verifier mismatch");
        require(hook.owner() == MAINNET_COLD_OWNER, "VerifyDeployment: Hook owner mismatch");
        require(
            hook.protocolFeeRecipient() == MAINNET_COLD_OWNER,
            "VerifyDeployment: Fee recipient mismatch"
        );
        require(hook.minFeePips() == 100, "VerifyDeployment: minFeePips != 100");
        require(hook.defaultPoolFeeBps() == 500, "VerifyDeployment: defaultPoolFeeBps != 500");
        require(hook.maxFeePips() == 10_000, "VerifyDeployment: maxFeePips != 10_000");
        require(hook.protocolFeeShareBps() == 1500, "VerifyDeployment: protocolFeeShareBps != 1500");
        require(hook.MAX_FEE_PIPS() == 1_000_000, "VerifyDeployment: MAX_FEE_PIPS mismatch");
        require(
            hook.MAX_PROTOCOL_SHARE_BPS() == 5000,
            "VerifyDeployment: MAX_PROTOCOL_SHARE_BPS mismatch"
        );
        require(
            hook.CANONICAL_HOOK_DATA_LENGTH() == 384,
            "VerifyDeployment: CANONICAL_HOOK_DATA_LENGTH mismatch"
        );

        // Verify Verifier ownership, caller gating, and signer authorization
        require(verifier.owner() == MAINNET_COLD_OWNER, "VerifyDeployment: Verifier owner mismatch");
        require(
            verifier.authorizedSigners(MAINNET_ATTESTOR_SIGNER),
            "VerifyDeployment: Signer not authorized"
        );
        require(
            verifier.authorizedCallers(MAINNET_HOOK), "VerifyDeployment: Hook caller not authorized"
        );

        // Verify zero native ETH custody
        require(MAINNET_HOOK.balance == 0, "VerifyDeployment: Hook non-zero ETH balance");
        require(MAINNET_VERIFIER.balance == 0, "VerifyDeployment: Verifier non-zero ETH balance");
    }
}
