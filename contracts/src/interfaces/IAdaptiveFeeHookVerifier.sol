// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IAdaptiveFeeHookVerifier
/// @notice Public interface for the on-chain EIP-712 / EIP-2 secp256k1 verifier
///         (`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` on Ethereum Mainnet).
interface IAdaptiveFeeHookVerifier {
    struct DynamicFeeOverride {
        uint256 chainId;
        address pool;
        bytes32 poolId;
        uint24 feePips;
        uint64 validUntilBlock;
        uint64 validUntilTimestampMs;
        uint64 nonce;
    }

    error Unauthorized();
    error UnauthorizedCaller(address caller);
    error ZeroAddress();
    error ZeroPoolId();
    error InvalidChainId(uint256 expected, uint256 actual);
    error InvalidPoolAddress();
    error InvalidPoolId(bytes32 expected, bytes32 actual);
    error InvalidFeePips(uint24 feePips);
    error SignatureExpiredBlock(uint256 currentBlock, uint64 validUntilBlock);
    error SignatureExpiredTimestamp(uint256 currentTimestampMs, uint64 validUntilTimestampMs);
    error InvalidNonceZero();
    error NonceBelowMinimum(bytes32 poolId, uint64 minValid, uint64 provided);
    error NonceAlreadyUsed(bytes32 poolId, uint64 nonce);
    error InvalidMinValidNonce(bytes32 poolId, uint64 currentMin, uint64 providedMin);
    error InvalidSignatureLength(uint256 length);
    error InvalidSignatureV(uint8 v);
    error SignatureSNotLow(bytes32 s);
    error InvalidRecoveredSigner();
    error SignerNotAuthorized(address recovered);

    event SignerAuthorizationUpdated(address indexed signer, bool authorized);
    event CallerAuthorizationUpdated(address indexed caller, bool authorized);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event MinValidNonceUpdated(bytes32 indexed poolId, uint64 previousMinNonce, uint64 newMinNonce);
    event DynamicFeeOverrideVerified(
        address indexed pool, address indexed signer, uint24 feePips, uint64 nonce, bytes32 digest
    );

    function EIP712_DOMAIN_TYPEHASH() external view returns (bytes32);
    function DOMAIN_NAME_HASH() external view returns (bytes32);
    function DOMAIN_VERSION_HASH() external view returns (bytes32);
    function DYNAMIC_FEE_TYPEHASH() external view returns (bytes32);
    function MAX_FEE_PIPS() external view returns (uint24);

    function owner() external view returns (address);
    function authorizedSigners(address signer) external view returns (bool);
    function authorizedCallers(address caller) external view returns (bool);
    function usedNonces(bytes32 poolId, uint64 nonce) external view returns (bool);
    function minValidNonce(bytes32 poolId) external view returns (uint64);
    function DOMAIN_SEPARATOR() external view returns (bytes32);

    function setAuthorizedSigner(address signer, bool authorized) external;
    function setAuthorizedCaller(address caller, bool authorized) external;
    function transferOwnership(address newOwner) external;
    function setMinValidNonce(bytes32 poolId, uint64 minNonce) external;

    function hashDynamicFeeOverride(DynamicFeeOverride calldata overrideData)
        external
        pure
        returns (bytes32);
    function hashTypedDataV4(DynamicFeeOverride calldata overrideData)
        external
        view
        returns (bytes32);

    function verifyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) external view returns (address signer, bytes32 digest);

    function verifyFeeOverride(DynamicFeeOverride calldata overrideData, bytes calldata signature65)
        external
        view
        returns (address signer, bytes32 digest);

    function consumeFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) external returns (uint24 feePips, address signer);

    function consumeFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes calldata signature65
    ) external returns (uint24 feePips, address signer);

    function verifyAndApplyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) external returns (uint24 feePips, address signer);

    function verifyAndApplyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes calldata signature65
    ) external returns (uint24 feePips, address signer);
}
