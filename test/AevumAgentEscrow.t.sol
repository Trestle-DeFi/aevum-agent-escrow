// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";
import {MockTUSD8} from "./MockTUSD8.sol";
import {MockERC8004Registry} from "./MockERC8004Registry.sol";
import {Signing} from "./Signing.sol";

contract AevumAgentEscrowTest is Test {
    AevumAgentEscrow public escrow;
    MockTUSD8 public tusd8;
    MockERC8004Registry public registry;

    address public payer;
    uint256 public payerKey;
    address public payee = address(0x2222);
    address public other = address(0x3333);
    address public sessionAgent = address(0x4444);

    uint256 public constant PAYEE_AGENT_ID = 42;
    uint256 public constant AMOUNT = 100_000_000; // 100 tUSD8 (6 decimals)
    uint256 public constant MAX_PER_TX = 200_000_000; // 200 tUSD8
    bytes32 public constant ORDER_ID = keccak256("order-1");

    function setUp() public {
        (payer, payerKey) = makeAddrAndKey("payer");
        tusd8 = new MockTUSD8();
        registry = new MockERC8004Registry();
        escrow = new AevumAgentEscrow(address(tusd8), address(registry));

        tusd8.mint(payer, AMOUNT * 10);
        registry.setAgent(PAYEE_AGENT_ID, other, payee);
    }

    function makeConfig(
        bytes32 orderId,
        address configuredPayee,
        uint256 payeeAgentId,
        uint256 amount,
        uint256 maxPerTx,
        uint256 sessionExpiry,
        address configuredSessionAgent
    ) internal view returns (AevumAgentEscrow.EscrowConfig memory) {
        return AevumAgentEscrow.EscrowConfig({
            orderId: orderId,
            payer: payer,
            payee: configuredPayee,
            payeeAgentId: payeeAgentId,
            amount: amount,
            maxPerTx: maxPerTx,
            sessionExpiry: sessionExpiry,
            sessionAgent: configuredSessionAgent
        });
    }

    function defaultConfig() internal view returns (AevumAgentEscrow.EscrowConfig memory) {
        return makeConfig(
            ORDER_ID,
            payee,
            PAYEE_AGENT_ID,
            AMOUNT,
            MAX_PER_TX,
            block.timestamp + 1 days,
            sessionAgent
        );
    }

    function sign(AevumAgentEscrow.EscrowConfig memory cfg, uint256 validAfter, uint256 validBefore)
        internal
        view
        returns (AevumAgentEscrow.EIP3009Auth memory)
    {
        bytes32 nonce = escrow.authorizationNonce(cfg, validAfter, validBefore);
        Signing.Auth memory auth = Signing.Auth({
            from: cfg.payer,
            to: address(escrow),
            value: cfg.amount,
            validAfter: validAfter,
            validBefore: validBefore,
            nonce: nonce
        });
        (uint8 v, bytes32 r, bytes32 s) =
            Signing.signReceive(vm, payerKey, tusd8.DOMAIN_SEPARATOR(), auth);
        return AevumAgentEscrow.EIP3009Auth({
            validAfter: validAfter, validBefore: validBefore, v: v, r: r, s: s
        });
    }

    function createSigned(AevumAgentEscrow.EscrowConfig memory cfg) internal returns (uint256) {
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;
        return escrow.create(cfg, sign(cfg, validAfter, validBefore));
    }

    function test_create_pulls_exact_amount_via_eip3009() public {
        uint256 id = createSigned(defaultConfig());

        assertEq(id, 1);
        assertEq(escrow.escrowByOrder(ORDER_ID), 1);
        assertEq(tusd8.balanceOf(address(escrow)), AMOUNT);
        assertEq(tusd8.balanceOf(payer), AMOUNT * 9);
    }

    function test_create_rejects_zero_order_id() public {
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        cfg.orderId = bytes32(0);
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        vm.expectRevert(AevumAgentEscrow.InvalidOrderId.selector);
        escrow.create(cfg, auth);
    }

    function test_create_rejects_duplicate_order_id() public {
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        createSigned(cfg);
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        vm.expectRevert(
            abi.encodeWithSelector(AevumAgentEscrow.OrderAlreadyUsed.selector, ORDER_ID)
        );
        escrow.create(cfg, auth);
    }

    function test_authorization_is_bound_to_spend_cap() public {
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        cfg.maxPerTx = MAX_PER_TX + 1;

        vm.expectRevert(MockTUSD8.InvalidSignature.selector);
        escrow.create(cfg, auth);
    }

    function test_authorization_is_bound_to_payee() public {
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        cfg.payee = other;

        vm.expectRevert(MockTUSD8.InvalidSignature.selector);
        escrow.create(cfg, auth);
    }

    function test_authorization_is_bound_to_amount() public {
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        cfg.amount = AMOUNT - 1;

        vm.expectRevert(MockTUSD8.InvalidSignature.selector);
        escrow.create(cfg, auth);
    }

    function test_release_succeeds_for_registered_agent_wallet() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(payer);
        escrow.release(id);

        assertEq(tusd8.balanceOf(payee), AMOUNT);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
    }

    function test_delegated_session_agent_can_release() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(sessionAgent);
        escrow.release(id);

        assertEq(tusd8.balanceOf(payee), AMOUNT);
    }

    function test_release_rejects_unauthorized_caller() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(other);
        vm.expectRevert(AevumAgentEscrow.NotAuthorized.selector);
        escrow.release(id);
    }

    function test_release_requires_registered_agent() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeConfig(
            ORDER_ID, payee, 999, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        uint256 id = createSigned(cfg);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.AgentNotRegistered.selector);
        escrow.release(id);
    }

    function test_release_requires_matching_agent_wallet() public {
        registry.setAgent(PAYEE_AGENT_ID, other, address(0x9999));
        uint256 id = createSigned(defaultConfig());

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.PayeeWalletMismatch.selector);
        escrow.release(id);
    }

    function test_release_blocks_over_limit() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeConfig(
            ORDER_ID,
            payee,
            PAYEE_AGENT_ID,
            AMOUNT,
            10_000_000,
            block.timestamp + 1 days,
            sessionAgent
        );
        uint256 id = createSigned(cfg);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.OverLimit.selector);
        escrow.release(id);
    }

    function test_release_blocks_expired_session() public {
        uint256 id = createSigned(defaultConfig());

        vm.warp(block.timestamp + 2 days);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.SessionExpired.selector);
        escrow.release(id);
    }

    function test_release_blocks_revoked_agent() public {
        uint256 id = createSigned(defaultConfig());

        escrow.revokeAgent(sessionAgent);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.AgentRevokedError.selector);
        escrow.release(id);
    }

    function test_refund_after_expiry() public {
        uint256 id = createSigned(defaultConfig());

        vm.warp(block.timestamp + 2 days);

        vm.prank(payer);
        escrow.refund(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
    }

    function test_refund_before_expiry_reverts() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.SessionNotExpired.selector);
        escrow.refund(id);
    }

    function test_only_payer_can_refund() public {
        uint256 id = createSigned(defaultConfig());
        vm.warp(block.timestamp + 2 days);

        vm.prank(other);
        vm.expectRevert(AevumAgentEscrow.NotPayer.selector);
        escrow.refund(id);
    }

    function test_revoke_agent_blocks_future_escrows() public {
        escrow.revokeAgent(sessionAgent);
        AevumAgentEscrow.EscrowConfig memory cfg = defaultConfig();
        AevumAgentEscrow.EIP3009Auth memory auth = sign(cfg, 0, block.timestamp + 1 hours);

        vm.expectRevert(AevumAgentEscrow.AgentRevokedError.selector);
        escrow.create(cfg, auth);
    }

    function test_only_owner_can_revoke() public {
        vm.prank(other);
        vm.expectRevert(AevumAgentEscrow.NotOwner.selector);
        escrow.revokeAgent(sessionAgent);
    }

    function test_owner_can_cancel_and_refund() public {
        uint256 id = createSigned(defaultConfig());

        escrow.cancel(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
    }

    function test_payer_cannot_cancel_before_expiry() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.NotOwner.selector);
        escrow.cancel(id);
    }

    function test_double_settle_reverts() public {
        uint256 id = createSigned(defaultConfig());

        vm.prank(payer);
        escrow.release(id);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.AlreadySettled.selector);
        escrow.refund(id);
    }

    function test_failed_token_transfer_rolls_back_release() public {
        uint256 id = createSigned(defaultConfig());
        tusd8.setTransferShouldSucceed(false);

        vm.prank(payer);
        vm.expectRevert(AevumAgentEscrow.TokenTransferFailed.selector);
        escrow.release(id);

        tusd8.setTransferShouldSucceed(true);
        vm.prank(payer);
        escrow.release(id);

        assertEq(tusd8.balanceOf(payee), AMOUNT);
    }

    function test_constructor_rejects_zero_addresses() public {
        vm.expectRevert(AevumAgentEscrow.ZeroAddress.selector);
        new AevumAgentEscrow(address(0), address(registry));

        vm.expectRevert(AevumAgentEscrow.ZeroAddress.selector);
        new AevumAgentEscrow(address(tusd8), address(0));
    }
}
