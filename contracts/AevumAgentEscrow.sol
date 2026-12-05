// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice EIP-3009 (USDC-style) signed transfers. tUSD8 on Aevum implements this.
interface IERC3009 {
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
    function transfer(address to, uint256 amount) external returns (bool);
    function balanceOf(address owner) external view returns (uint256);
}

/// @notice ERC-8004 identity registry for Confirmation of Payee.
interface IERC8004Registry {
    function isVerified(address agent) external view returns (bool);
}

/// @title AevumAgentEscrow
/// @notice Conditional agent-to-agent escrow on QDay Aevum testnet (chain 44005)
///         settling tUSD8. Gasless funding via EIP-3009 receiveWithAuthorization,
///         Confirmation-of-Payee gate via ERC-8004 registry, and on-chain guardrails
///         (maxPerTx, sessionExpiry, revokeAgent) for hackathon demo.
/// @dev Compiled for Shanghai EVM (Aevum requirement). tUSD8 has 6 decimals.
contract AevumAgentEscrow {
    IERC3009 public immutable tusd8;
    IERC8004Registry public immutable payeeRegistry;
    address public immutable owner;

    struct Escrow {
        uint256 id;
        address payer;
        address payee;
        uint256 amount;
        uint256 createdAt;
        uint256 sessionExpiry;
        uint256 maxPerTx;
        address sessionAgent;
        bool released;
        bool refunded;
        bool cancelled;
    }

    struct EscrowConfig {
        address payer;
        address payee;
        uint256 amount;
        uint256 maxPerTx;
        uint256 sessionExpiry;
        address sessionAgent;
    }

    struct EIP3009Auth {
        uint256 validAfter;
        uint256 validBefore;
        bytes32 nonce;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    mapping(uint256 => Escrow) public escrows;
    mapping(address => bool) public revokedAgents;
    uint256 public nextId;

    event EscrowCreated(uint256 indexed id, address indexed payer, address indexed payee, uint256 amount);
    event EscrowReleased(uint256 indexed id, address indexed payee, uint256 amount);
    event EscrowRefunded(uint256 indexed id, address indexed payer, uint256 amount);
    event EscrowCancelled(uint256 indexed id, address indexed payer);
    event AgentRevoked(address indexed agent);

    error ZeroAddress();
    error ZeroAmount();
    error NotPayer();
    error NotOwner();
    error AlreadySettled();
    error SessionExpired();
    error AgentRevokedError();
    error PayeeNotVerified();
    error OverLimit();
    error InvalidExpiry();
    error AuthorizationFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address tusd8_, address registry_) {
        if (tusd8_ == address(0)) revert ZeroAddress();
        if (registry_ == address(0)) revert ZeroAddress();
        tusd8 = IERC3009(tusd8_);
        payeeRegistry = IERC8004Registry(registry_);
        owner = msg.sender;
        nextId = 1;
    }

    /// @notice Gasless escrow creation. Payer signs an EIP-3009 ReceiveWithAuthorization
    ///         off-chain; any relayer (msg.sender) submits it and pays gas. Tokens are pulled
    ///         from payer into this contract via tUSD8.receiveWithAuthorization.
    /// @dev The signed nonce binds the authorization to this escrow id so it can't be reused.
    function create(
        EscrowConfig calldata cfg,
        EIP3009Auth calldata auth
    ) external returns (uint256 id) {
        if (cfg.payer == address(0)) revert ZeroAddress();
        if (cfg.payee == address(0)) revert ZeroAddress();
        if (cfg.amount == 0) revert ZeroAmount();
        if (cfg.sessionExpiry <= block.timestamp) revert InvalidExpiry();
        if (cfg.sessionAgent != address(0) && revokedAgents[cfg.sessionAgent]) revert AgentRevokedError();

        id = nextId++;
        bytes32 escrowNonce = keccak256(abi.encode(address(this), id, auth.nonce));

        tusd8.receiveWithAuthorization(
            cfg.payer, address(this), cfg.amount, auth.validAfter, auth.validBefore,
            escrowNonce, auth.v, auth.r, auth.s
        );

        escrows[id] = Escrow({
            id: id,
            payer: cfg.payer,
            payee: cfg.payee,
            amount: cfg.amount,
            createdAt: block.timestamp,
            sessionExpiry: cfg.sessionExpiry,
            maxPerTx: cfg.maxPerTx,
            sessionAgent: cfg.sessionAgent,
            released: false,
            refunded: false,
            cancelled: false
        });
        emit EscrowCreated(id, cfg.payer, cfg.payee, cfg.amount);
    }

    /// @notice Release funds to payee. Requires: unsettled, within sessionExpiry,
    ///         sessionAgent not revoked, amount within maxPerTx, and payee verified
    ///         in the ERC-8004 registry (Confirmation of Payee).
    function release(uint256 id) external {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();
        if (block.timestamp > e.sessionExpiry) revert SessionExpired();
        if (e.sessionAgent != address(0) && revokedAgents[e.sessionAgent]) revert AgentRevokedError();
        if (e.amount > e.maxPerTx) revert OverLimit();
        if (!payeeRegistry.isVerified(e.payee)) revert PayeeNotVerified();

        e.released = true;
        tusd8.transfer(e.payee, e.amount);
        emit EscrowReleased(id, e.payee, e.amount);
    }

    /// @notice Refund payer. Only payer may call, only after sessionExpiry has passed.
    function refund(uint256 id) external {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();
        if (msg.sender != e.payer) revert NotPayer();
        if (block.timestamp <= e.sessionExpiry) revert SessionExpired();

        e.refunded = true;
        tusd8.transfer(e.payer, e.amount);
        emit EscrowRefunded(id, e.payer, e.amount);
    }

    /// @notice Cancel and refund. Payer or owner may cancel an unsettled escrow.
    function cancel(uint256 id) external {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();
        if (msg.sender != e.payer && msg.sender != owner) revert NotPayer();

        e.cancelled = true;
        tusd8.transfer(e.payer, e.amount);
        emit EscrowCancelled(id, e.payer);
    }

    /// @notice Instant kill-switch: revoke a session agent so all its escrows block.
    function revokeAgent(address agent) external onlyOwner {
        if (agent == address(0)) revert ZeroAddress();
        revokedAgents[agent] = true;
        emit AgentRevoked(agent);
    }
}
