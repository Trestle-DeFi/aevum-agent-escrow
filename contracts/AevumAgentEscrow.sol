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

/// @notice ERC-8004 Identity Registry interface used by Aevum.
/// @dev ERC-8004 identifies agents by `agentId` and records the wallet that receives
///      payments in `getAgentWallet(agentId)`. There is no `isVerified(address)` function.
interface IERC8004Registry {
    function ownerOf(uint256 agentId) external view returns (address);
    function getAgentWallet(uint256 agentId) external view returns (address);
}

/// @title AevumAgentEscrow
/// @notice Conditional agent-to-agent escrow on QDay Aevum testnet (chain 44005),
///         settling tUSD8. Gasless funding uses EIP-3009, while ERC-8004 binds the
///         payee to a registered agent wallet. Guardrails include per-escrow spend
///         caps, session expiry, and an owner-controlled agent revocation switch.
/// @dev Compiled for Shanghai EVM (Aevum requirement). tUSD8 has 6 decimals.
contract AevumAgentEscrow {
    IERC3009 public immutable tusd8;
    IERC8004Registry public immutable payeeRegistry;
    address public immutable owner;

    struct Escrow {
        uint256 id;
        bytes32 orderId;
        address payer;
        address payee;
        uint256 payeeAgentId;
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
        bytes32 orderId;
        address payer;
        address payee;
        uint256 payeeAgentId;
        uint256 amount;
        uint256 maxPerTx;
        uint256 sessionExpiry;
        address sessionAgent;
    }

    struct EIP3009Auth {
        uint256 validAfter;
        uint256 validBefore;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    mapping(uint256 => Escrow) public escrows;
    mapping(bytes32 => uint256) public escrowByOrder;
    mapping(address => bool) public revokedAgents;
    uint256 public nextId;

    event EscrowCreated(
        uint256 indexed id,
        bytes32 indexed orderId,
        address indexed payer,
        address payee,
        uint256 payeeAgentId,
        uint256 amount
    );
    event EscrowReleased(uint256 indexed id, address indexed payee, uint256 amount);
    event EscrowRefunded(uint256 indexed id, address indexed payer, uint256 amount);
    event EscrowCancelled(uint256 indexed id, address indexed payer);
    event AgentRevoked(address indexed agent);

    error ZeroAddress();
    error ZeroAmount();
    error NotPayer();
    error NotOwner();
    error NotAuthorized();
    error AlreadySettled();
    error SessionExpired();
    error SessionNotExpired();
    error AgentRevokedError();
    error AgentNotRegistered();
    error PayeeWalletMismatch();
    error OverLimit();
    error InvalidExpiry();
    error InvalidOrderId();
    error OrderAlreadyUsed(bytes32 orderId);
    error TokenTransferFailed();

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

    /// @notice Returns the EIP-3009 nonce a payer must sign for these exact escrow terms.
    /// @dev The nonce commits to the escrow contract and every term in `cfg`, plus the
    ///      EIP-3009 validity window. A relayer cannot alter the payee, agent id, spend
    ///      cap, expiry, session agent, amount, or validity window without invalidating
    ///      the payer's signature.
    function authorizationNonce(EscrowConfig calldata cfg, uint256 validAfter, uint256 validBefore)
        public
        view
        returns (bytes32)
    {
        return keccak256(
            abi.encode(
                address(this),
                cfg.orderId,
                cfg.payer,
                cfg.payee,
                cfg.payeeAgentId,
                cfg.amount,
                cfg.maxPerTx,
                cfg.sessionExpiry,
                cfg.sessionAgent,
                validAfter,
                validBefore
            )
        );
    }

    /// @notice Gasless escrow creation. The payer signs an EIP-3009
    ///         `ReceiveWithAuthorization` off-chain; any relayer submits it and pays gas.
    /// @dev `receiveWithAuthorization` can only pull funds to this contract. The token
    ///      checks the EIP-712 signature and the escrow-specific nonce.
    function create(EscrowConfig calldata cfg, EIP3009Auth calldata auth)
        external
        returns (uint256 id)
    {
        if (cfg.orderId == bytes32(0)) revert InvalidOrderId();
        if (escrowByOrder[cfg.orderId] != 0) revert OrderAlreadyUsed(cfg.orderId);
        if (cfg.payer == address(0)) revert ZeroAddress();
        if (cfg.payee == address(0)) revert ZeroAddress();
        if (cfg.amount == 0) revert ZeroAmount();
        if (cfg.sessionExpiry <= block.timestamp) revert InvalidExpiry();
        if (cfg.sessionAgent != address(0) && revokedAgents[cfg.sessionAgent]) {
            revert AgentRevokedError();
        }

        id = nextId++;
        bytes32 tokenNonce = authorizationNonce(cfg, auth.validAfter, auth.validBefore);

        escrows[id] = Escrow({
            id: id,
            orderId: cfg.orderId,
            payer: cfg.payer,
            payee: cfg.payee,
            payeeAgentId: cfg.payeeAgentId,
            amount: cfg.amount,
            createdAt: block.timestamp,
            sessionExpiry: cfg.sessionExpiry,
            maxPerTx: cfg.maxPerTx,
            sessionAgent: cfg.sessionAgent,
            released: false,
            refunded: false,
            cancelled: false
        });
        escrowByOrder[cfg.orderId] = id;

        tusd8.receiveWithAuthorization(
            cfg.payer,
            address(this),
            cfg.amount,
            auth.validAfter,
            auth.validBefore,
            tokenNonce,
            auth.v,
            auth.r,
            auth.s
        );

        emit EscrowCreated(id, cfg.orderId, cfg.payer, cfg.payee, cfg.payeeAgentId, cfg.amount);
    }

    /// @notice Release funds to the payee after the conditions pass.
    /// @dev Callable by the payer or its delegated session agent. The payee must be the
    ///      wallet currently registered for `payeeAgentId` in ERC-8004.
    function release(uint256 id) external {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();
        if (msg.sender != e.payer && msg.sender != e.sessionAgent) revert NotAuthorized();
        if (block.timestamp > e.sessionExpiry) revert SessionExpired();
        if (e.sessionAgent != address(0) && revokedAgents[e.sessionAgent]) {
            revert AgentRevokedError();
        }
        if (e.amount > e.maxPerTx) revert OverLimit();
        try payeeRegistry.ownerOf(e.payeeAgentId) returns (address agentOwner) {
            if (agentOwner == address(0)) revert AgentNotRegistered();
        } catch {
            revert AgentNotRegistered();
        }
        if (payeeRegistry.getAgentWallet(e.payeeAgentId) != e.payee) {
            revert PayeeWalletMismatch();
        }

        e.released = true;
        if (!tusd8.transfer(e.payee, e.amount)) revert TokenTransferFailed();
        emit EscrowReleased(id, e.payee, e.amount);
    }

    /// @notice Refund the payer after the session expires.
    function refund(uint256 id) external {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();
        if (msg.sender != e.payer) revert NotPayer();
        if (block.timestamp <= e.sessionExpiry) revert SessionNotExpired();

        e.refunded = true;
        if (!tusd8.transfer(e.payer, e.amount)) revert TokenTransferFailed();
        emit EscrowRefunded(id, e.payer, e.amount);
    }

    /// @notice Emergency cancellation and refund. Only the contract owner may cancel.
    function cancel(uint256 id) external onlyOwner {
        Escrow storage e = escrows[id];
        if (e.payer == address(0)) revert ZeroAddress();
        if (e.released || e.refunded || e.cancelled) revert AlreadySettled();

        e.cancelled = true;
        if (!tusd8.transfer(e.payer, e.amount)) revert TokenTransferFailed();
        emit EscrowCancelled(id, e.payer);
    }

    /// @notice Instant kill-switch: revoke a session agent so all its escrows block.
    function revokeAgent(address agent) external onlyOwner {
        if (agent == address(0)) revert ZeroAddress();
        revokedAgents[agent] = true;
        emit AgentRevoked(agent);
    }
}
