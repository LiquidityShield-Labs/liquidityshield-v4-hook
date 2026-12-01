// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title AdaptiveFeeHookVerifier
/// @notice On-chain EIP-712 / EIP-2 secp256k1 verifier for off-chain topological DynamicFeeOverride
///         commitments signed by `defi_shadow_listener` (Uniswap V4 LVR Shield Hook).
/// @dev Matches Rust `SignedHookCommitment` 7-field EIP-712 schema byte-for-byte:
///      - EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)
///      - name = "LiquidityShieldV4Hook", version = "1"
///      - DynamicFeeOverride(uint256 chainId,address pool,bytes32 poolId,uint24 feePips,uint64 validUntilBlock,uint64 validUntilTimestampMs,uint64 nonce)
contract AdaptiveFeeHookVerifier {
    /// @notice EIP-712 domain typehash.
    bytes32 public constant EIP712_DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );

    /// @notice Precomputed domain name hash (`keccak256("LiquidityShieldV4Hook")`).
    bytes32 public constant DOMAIN_NAME_HASH = keccak256("LiquidityShieldV4Hook");

    /// @notice Precomputed domain version hash (`keccak256("1")`).
    bytes32 public constant DOMAIN_VERSION_HASH = keccak256("1");

    /// @notice EIP-712 struct typehash with canonical Uniswap V4 poolId binding.
    bytes32 public constant DYNAMIC_FEE_TYPEHASH = keccak256(
        "DynamicFeeOverride(uint256 chainId,address pool,bytes32 poolId,uint24 feePips,uint64 validUntilBlock,uint64 validUntilTimestampMs,uint64 nonce)"
    );

    /// @dev Half curve order `secp256k1.n / 2` for EIP-2 canonical low-s malleability protection.
    uint256 internal constant SECP256K1N_HALF =
        0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    /// @notice Uniswap V4 / LVR dynamic fee upper bound in pips (1_000_000 == 100%).
    uint24 public constant MAX_FEE_PIPS = 1_000_000;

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
    event MinValidNonceUpdated(
        bytes32 indexed poolId,
        uint64 previousMinNonce,
        uint64 newMinNonce
    );
    event DynamicFeeOverrideVerified(
        address indexed pool,
        address indexed signer,
        uint24 feePips,
        uint64 nonce,
        bytes32 digest
    );

    uint256 private immutable _CACHED_CHAIN_ID;
    bytes32 private immutable _CACHED_DOMAIN_SEPARATOR;

    address public owner;
    mapping(address => bool) public authorizedSigners;
    mapping(address => bool) public authorizedCallers;
    mapping(bytes32 poolId => mapping(uint64 nonce => bool used)) public usedNonces;
    mapping(bytes32 poolId => uint64 minNonce) public minValidNonce;

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyAuthorizedCaller() {
        if (!authorizedCallers[msg.sender] && msg.sender != owner) {
            revert UnauthorizedCaller(msg.sender);
        }
        _;
    }

    constructor(address initialOwner, address[] memory initialSigners) {
        if (initialOwner == address(0)) revert ZeroAddress();
        owner = initialOwner;
        emit OwnershipTransferred(address(0), initialOwner);
        emit CallerAuthorizationUpdated(initialOwner, true);
        authorizedCallers[initialOwner] = true;

        for (uint256 i = 0; i < initialSigners.length; ++i) {
            address s = initialSigners[i];
            if (s != address(0)) {
                emit SignerAuthorizationUpdated(s, true);
                authorizedSigners[s] = true;
            }
        }

        _CACHED_CHAIN_ID = block.chainid;
        _CACHED_DOMAIN_SEPARATOR = _buildDomainSeparator(block.chainid);
    }

    function setAuthorizedSigner(address signer, bool authorized) external onlyOwner {
        if (signer == address(0)) revert ZeroAddress();
        emit SignerAuthorizationUpdated(signer, authorized);
        authorizedSigners[signer] = authorized;
    }

    function setAuthorizedCaller(address caller, bool authorized) external onlyOwner {
        if (caller == address(0)) revert ZeroAddress();
        authorizedCallers[caller] = authorized;
        emit CallerAuthorizationUpdated(caller, authorized);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    /// @notice Raises the minimum accepted nonce for `poolId`, invalidating older unconsumed nonces.
    function setMinValidNonce(bytes32 poolId, uint64 minNonce) external onlyOwner {
        if (poolId == bytes32(0)) revert ZeroPoolId();
        uint64 currentMin = minValidNonce[poolId];
        if (minNonce < currentMin) {
            revert InvalidMinValidNonce(poolId, currentMin, minNonce);
        }
        emit MinValidNonceUpdated(poolId, currentMin, minNonce);
        minValidNonce[poolId] = minNonce;
    }

    /// @notice Returns EIP-712 DOMAIN_SEPARATOR bound to `block.chainid` and `address(this)`.
    /// @dev Recomputes dynamically if chain forks (`block.chainid != _CACHED_CHAIN_ID`).
    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        if (block.chainid == _CACHED_CHAIN_ID) {
            return _CACHED_DOMAIN_SEPARATOR;
        }
        return _buildDomainSeparator(block.chainid);
    }

    function _buildDomainSeparator(uint256 chainId) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                EIP712_DOMAIN_TYPEHASH,
                DOMAIN_NAME_HASH,
                DOMAIN_VERSION_HASH,
                chainId,
                address(this)
            )
        );
    }

    /// @notice Computes the exact EIP-712 structHash with canonical poolId binding.
    function hashDynamicFeeOverride(
        DynamicFeeOverride calldata overrideData
    ) public pure returns (bytes32) {
        return keccak256(
            abi.encode(
                DYNAMIC_FEE_TYPEHASH,
                overrideData.chainId,
                overrideData.pool,
                overrideData.poolId,
                overrideData.feePips,
                overrideData.validUntilBlock,
                overrideData.validUntilTimestampMs,
                overrideData.nonce
            )
        );
    }

    /// @notice Computes `\x19\x01 || DOMAIN_SEPARATOR || structHash` digest.
    function hashTypedDataV4(
        DynamicFeeOverride calldata overrideData
    ) public view returns (bytes32) {
        return keccak256(
            abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), hashDynamicFeeOverride(overrideData))
        );
    }

    /// @notice Pure/view cryptographic & cross-pool replay verification (no state mutation).
    function verifyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) public view returns (address signer, bytes32 digest) {
        _validateOverrideEnvelope(overrideData, expectedPoolId);
        digest = hashTypedDataV4(overrideData);
        signer = _recoverAuthorizedSigner(digest, signature65);
    }

    /// @notice Pure/view cryptographic & replay verification (binds against `overrideData.poolId`).
    function verifyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes calldata signature65
    ) public view returns (address signer, bytes32 digest) {
        return verifyFeeOverride(overrideData, overrideData.poolId, signature65);
    }

    /// @notice Verifies the signature and consumes unordered nonce for `expectedPoolId`.
    function consumeFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) external onlyAuthorizedCaller returns (uint24 feePips, address signer) {
        return _applyFeeOverride(overrideData, expectedPoolId, signature65);
    }

    /// @notice Verifies the signature and consumes unordered nonce for `overrideData.poolId`.
    function consumeFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes calldata signature65
    ) external onlyAuthorizedCaller returns (uint24 feePips, address signer) {
        return _applyFeeOverride(overrideData, overrideData.poolId, signature65);
    }

    /// @notice Verifies cross-pool `expectedPoolId`, consumes unordered nonce, and returns fee override.
    function verifyAndApplyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) external onlyAuthorizedCaller returns (uint24 feePips, address signer) {
        return _applyFeeOverride(overrideData, expectedPoolId, signature65);
    }

    /// @notice Alias entrypoint matching external hook integration specs (`verifyAndApplyFeeOverride`).
    function verifyAndApplyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes calldata signature65
    ) external onlyAuthorizedCaller returns (uint24 feePips, address signer) {
        return _applyFeeOverride(overrideData, overrideData.poolId, signature65);
    }

    function _applyFeeOverride(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId,
        bytes calldata signature65
    ) internal returns (uint24 feePips, address signer) {
        bytes32 digest;
        (signer, digest) = verifyFeeOverride(overrideData, expectedPoolId, signature65);

        usedNonces[overrideData.poolId][overrideData.nonce] = true;
        feePips = overrideData.feePips;

        emit DynamicFeeOverrideVerified(
            overrideData.pool,
            signer,
            overrideData.feePips,
            overrideData.nonce,
            digest
        );
    }

    function _validateOverrideEnvelope(
        DynamicFeeOverride calldata overrideData,
        bytes32 expectedPoolId
    ) internal view {
        if (overrideData.chainId != block.chainid) {
            revert InvalidChainId(block.chainid, overrideData.chainId);
        }
        if (overrideData.pool == address(0)) {
            revert InvalidPoolAddress();
        }
        if (overrideData.poolId == bytes32(0) || overrideData.poolId != expectedPoolId) {
            revert InvalidPoolId(expectedPoolId, overrideData.poolId);
        }
        if (overrideData.feePips > MAX_FEE_PIPS) {
            revert InvalidFeePips(overrideData.feePips);
        }
        if (block.number > overrideData.validUntilBlock) {
            revert SignatureExpiredBlock(block.number, overrideData.validUntilBlock);
        }
        uint256 nowMs = block.timestamp * 1000;
        if (nowMs > overrideData.validUntilTimestampMs) {
            revert SignatureExpiredTimestamp(nowMs, overrideData.validUntilTimestampMs);
        }
        if (overrideData.nonce == 0) {
            revert InvalidNonceZero();
        }
        uint64 minNonce = minValidNonce[overrideData.poolId];
        if (overrideData.nonce < minNonce) {
            revert NonceBelowMinimum(overrideData.poolId, minNonce, overrideData.nonce);
        }
        if (usedNonces[overrideData.poolId][overrideData.nonce]) {
            revert NonceAlreadyUsed(overrideData.poolId, overrideData.nonce);
        }
    }

    function _recoverAuthorizedSigner(
        bytes32 digest,
        bytes calldata signature65
    ) internal view returns (address signer) {
        if (signature65.length != 65) {
            revert InvalidSignatureLength(signature65.length);
        }
        bytes32 r = bytes32(signature65[0:32]);
        bytes32 s = bytes32(signature65[32:64]);
        uint8 v = uint8(signature65[64]);
        if (v < 27) {
            v += 27;
        }
        if (v != 27 && v != 28) {
            revert InvalidSignatureV(v);
        }
        if (uint256(s) > SECP256K1N_HALF) {
            revert SignatureSNotLow(s);
        }

        signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) {
            revert InvalidRecoveredSigner();
        }
        if (!authorizedSigners[signer]) {
            revert SignerNotAuthorized(signer);
        }
    }
}
