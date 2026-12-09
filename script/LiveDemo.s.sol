// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";

interface ITUSD8 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function balanceOf(address owner) external view returns (uint256);
}

interface IERC8004Registry {
    function getAgentWallet(uint256 agentId) external view returns (address);
}

/// @notice Step-driven driver for the live Aevum testnet demo (chain ID 44005).
/// @dev One broadcast per invocation. Select the step with DEMO_STEP:
///        create  - payer signs EIP-3009 and funds a new escrow (env: DEMO_AMOUNT,
///                  DEMO_MAX_PER_TX, DEMO_EXPIRY_SECS, DEMO_SESSION_AGENT,
///                  DEMO_ORDER_ID, DEMO_LABEL)
///        release - payer settles an escrow (env: DEMO_ESCROW_ID)
///        refund  - payer refunds an expired escrow (env: DEMO_ESCROW_ID)
///        revoke  - owner revokes a session agent (env: DEMO_SESSION_AGENT)
///      Keys come from DEMO_PAYER_PRIVATE_KEY / DEMO_OWNER_PRIVATE_KEY and fall
///      back to DEPLOYER_PRIVATE_KEY. Run with --legacy on Aevum.
contract LiveDemo is Script {
    address constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address constant REGISTRY = 0xF45E7f39Caba1d2055f613970575a7e7069636Be;
    bytes32 constant RECEIVE_TYPEHASH = keccak256(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    error WrongChain();
    error UnknownStep(string step);
    error InsufficientPayerBalance(uint256 available, uint256 required);
    error NotContractOwner();

    function run() external {
        if (block.chainid != 44005) revert WrongChain();

        string memory step = vm.envString("DEMO_STEP");
        uint256 payerKey = vm.envOr("DEMO_PAYER_PRIVATE_KEY", uint256(0));
        if (payerKey == 0) payerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        uint256 ownerKey = vm.envOr("DEMO_OWNER_PRIVATE_KEY", uint256(0));
        if (ownerKey == 0) ownerKey = payerKey;

        if (_eq(step, "create")) {
            _create(payerKey);
        } else if (_eq(step, "release")) {
            _release(payerKey);
        } else if (_eq(step, "refund")) {
            _refund(payerKey);
        } else if (_eq(step, "revoke")) {
            _revoke(ownerKey);
        } else {
            revert UnknownStep(step);
        }
    }

    function _create(uint256 payerKey) internal {
        AevumAgentEscrow escrow = _escrow();
        address payer = vm.addr(payerKey);

        AevumAgentEscrow.EscrowConfig memory cfg = _buildConfig(payer);
        _checkBalance(payer, cfg.amount);

        AevumAgentEscrow.EIP3009Auth memory auth;
        auth.validAfter = 0;
        auth.validBefore = block.timestamp + 30 minutes;
        (auth.v, auth.r, auth.s) =
            _signAuthorization(escrow, cfg, auth.validAfter, auth.validBefore, payerKey);

        console.log("== create ==");
        _logConfig(cfg);

        vm.broadcast(payerKey);
        uint256 id = escrow.create(cfg, auth);

        _logAfter(escrow, id, payer);
    }

    function _release(uint256 payerKey) internal {
        AevumAgentEscrow escrow = _escrow();
        uint256 id = vm.envUint("DEMO_ESCROW_ID");
        console.log("== release ==");
        console.log("escrow id:      ", id);
        vm.broadcast(payerKey);
        escrow.release(id);
        _logAfter(escrow, id, vm.addr(payerKey));
    }

    function _refund(uint256 payerKey) internal {
        AevumAgentEscrow escrow = _escrow();
        uint256 id = vm.envUint("DEMO_ESCROW_ID");
        console.log("== refund ==");
        console.log("escrow id:      ", id);
        vm.broadcast(payerKey);
        escrow.refund(id);
        _logAfter(escrow, id, vm.addr(payerKey));
    }

    function _revoke(uint256 ownerKey) internal {
        AevumAgentEscrow escrow = _escrow();
        address agent = vm.envAddress("DEMO_SESSION_AGENT");
        if (vm.addr(ownerKey) != escrow.owner()) revert NotContractOwner();
        console.log("== revoke ==");
        console.log("agent:          ", agent);
        console.log("caller (owner): ", vm.addr(ownerKey));
        vm.broadcast(ownerKey);
        escrow.revokeAgent(agent);
    }

    function _buildConfig(address payer)
        internal
        view
        returns (AevumAgentEscrow.EscrowConfig memory cfg)
    {
        cfg.orderId = _orderId();
        cfg.payer = payer;
        cfg.payee = IERC8004Registry(REGISTRY).getAgentWallet(1);
        cfg.payeeAgentId = 1;
        cfg.amount = vm.envUint("DEMO_AMOUNT");
        cfg.maxPerTx = vm.envUint("DEMO_MAX_PER_TX");
        cfg.sessionExpiry = block.timestamp + vm.envOr("DEMO_EXPIRY_SECS", uint256(3600));
        cfg.sessionAgent = vm.envOr("DEMO_SESSION_AGENT", address(0));
    }

    function _orderId() internal view returns (bytes32) {
        string memory explicit = vm.envOr("DEMO_ORDER_ID", string(""));
        if (bytes(explicit).length > 0) return vm.parseBytes32(explicit);
        string memory label = vm.envOr("DEMO_LABEL", string("escrow"));
        return keccak256(
            abi.encodePacked(
                "aevum-live-", label, "-", block.chainid, "-", block.number, "-", gasleft()
            )
        );
    }

    function _checkBalance(address payer, uint256 amount) internal view {
        uint256 available = ITUSD8(TUSD8).balanceOf(payer);
        if (available < amount) revert InsufficientPayerBalance(available, amount);
    }

    function _logConfig(AevumAgentEscrow.EscrowConfig memory cfg) internal view {
        console.log("orderId:        ", vm.toString(cfg.orderId));
        console.log("payer:          ", cfg.payer);
        console.log("payee:          ", cfg.payee);
        console.log("amount:         ", cfg.amount);
        console.log("maxPerTx:       ", cfg.maxPerTx);
        console.log("sessionExpiry:  ", cfg.sessionExpiry);
        console.log("sessionAgent:   ", cfg.sessionAgent);
    }

    function _logAfter(AevumAgentEscrow escrow, uint256 id, address payer) internal view {
        console.log("escrow id:      ", id);
        console.log("payer tUSD8:    ", ITUSD8(TUSD8).balanceOf(payer));
        console.log("escrow tUSD8:   ", ITUSD8(TUSD8).balanceOf(address(escrow)));
    }

    function _escrow() internal view returns (AevumAgentEscrow) {
        return AevumAgentEscrow(
            vm.envOr("ESCROW_ADDRESS", address(0x9eD90e296D078Ec4621Dc18d4737dDe951551c88))
        );
    }

    function _signAuthorization(
        AevumAgentEscrow escrow,
        AevumAgentEscrow.EscrowConfig memory cfg,
        uint256 validAfter,
        uint256 validBefore,
        uint256 payerKey
    ) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 tokenNonce = escrow.authorizationNonce(cfg, validAfter, validBefore);
        bytes32 structHash = keccak256(
            abi.encode(
                RECEIVE_TYPEHASH,
                cfg.payer,
                address(escrow),
                cfg.amount,
                validAfter,
                validBefore,
                tokenNonce
            )
        );
        bytes32 digest =
            keccak256(abi.encodePacked("\x19\x01", ITUSD8(TUSD8).DOMAIN_SEPARATOR(), structHash));
        return vm.sign(payerKey, digest);
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
