// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";

contract MockTUSD8 {
    mapping(address => uint256) public balanceOf;
    mapping(bytes32 => bool) public authorizationState;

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
    ) external {
        require(balanceOf[from] >= value, "insufficient balance");
        require(!authorizationState[nonce], "nonce already used");
        authorizationState[nonce] = true;
        balanceOf[from] -= value;
        balanceOf[to] += value;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "insufficient balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }
}

contract MockERC8004Registry {
    mapping(address => bool) public verified;

    function isVerified(address agent) external view returns (bool) {
        return verified[agent];
    }

    function setVerified(address agent, bool v) external {
        verified[agent] = v;
    }
}

contract AevumAgentEscrowTest is Test {
    AevumAgentEscrow public escrow;
    MockTUSD8 public tusd8;
    MockERC8004Registry public registry;

    address payer = address(0x1111);
    address payee = address(0x2222);
    address other = address(0x3333);
    address sessionAgent = address(0x4444);
    address unverifiedPayee = address(0x5555);

    uint256 public constant AMOUNT = 100_000_000; // 100 tUSD8 (6 decimals)
    uint256 public constant MAX_PER_TX = 200_000_000; // 200 tUSD8 (>= amount so release can succeed)

    function setUp() public {
        tusd8 = new MockTUSD8();
        registry = new MockERC8004Registry();
        escrow = new AevumAgentEscrow(address(tusd8), address(registry));

        tusd8.mint(payer, AMOUNT * 10);
        registry.setVerified(payee, true);
        registry.setVerified(unverifiedPayee, false);
    }

    function makeCfg(
        address _payer,
        address _payee,
        uint256 _amount,
        uint256 _maxPerTx,
        uint256 _sessionExpiry,
        address _sessionAgent
    ) internal pure returns (AevumAgentEscrow.EscrowConfig memory) {
        return AevumAgentEscrow.EscrowConfig({
            payer: _payer,
            payee: _payee,
            amount: _amount,
            maxPerTx: _maxPerTx,
            sessionExpiry: _sessionExpiry,
            sessionAgent: _sessionAgent
        });
    }

    function makeAuth(
        uint256 _validAfter,
        uint256 _validBefore,
        bytes32 _nonce,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) internal pure returns (AevumAgentEscrow.EIP3009Auth memory) {
        return AevumAgentEscrow.EIP3009Auth({
            validAfter: _validAfter,
            validBefore: _validBefore,
            nonce: _nonce,
            v: _v,
            r: _r,
            s: _s
        });
    }

    function test_create_pulls_funds_via_eip3009() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(1)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        assertEq(tusd8.balanceOf(address(escrow)), AMOUNT);
        assertEq(tusd8.balanceOf(payer), AMOUNT * 9);
        assertEq(id, 1);
    }

    function test_release_requires_verified_payee() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, unverifiedPayee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(2)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.PayeeNotVerified.selector));
        escrow.release(id);
    }

    function test_release_succeeds_for_verified_payee() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(3)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        escrow.release(id);

        assertEq(tusd8.balanceOf(payee), AMOUNT);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
    }

    function test_release_blocks_over_limit() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, 10_000_000, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(4)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.OverLimit.selector));
        escrow.release(id);
    }

    function test_release_blocks_expired_session() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(5)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        vm.warp(block.timestamp + 2 days);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.SessionExpired.selector));
        escrow.release(id);
    }

    function test_release_blocks_revoked_agent() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(6)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        escrow.revokeAgent(sessionAgent);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AgentRevokedError.selector));
        escrow.release(id);
    }

    function test_refund_after_expiry() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(7)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        vm.warp(block.timestamp + 2 days);

        vm.prank(payer);
        escrow.refund(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
    }

    function test_refund_before_expiry_reverts() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(8)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.SessionExpired.selector));
        escrow.refund(id);
    }

    function test_revoke_agent_blocks_future_escrows() public {
        escrow.revokeAgent(sessionAgent);

        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(9)), 0, bytes32(0), bytes32(0)
        );

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AgentRevokedError.selector));
        escrow.create(cfg, auth);
    }

    function test_only_owner_can_revoke() public {
        vm.prank(other);
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.NotOwner.selector));
        escrow.revokeAgent(sessionAgent);
    }

    function test_cancel_refunds_payer() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(10)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        escrow.cancel(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
    }

    function test_double_settle_reverts() public {
        AevumAgentEscrow.EscrowConfig memory cfg = makeCfg(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days, sessionAgent
        );
        AevumAgentEscrow.EIP3009Auth memory auth = makeAuth(
            block.timestamp, block.timestamp + 30 days, bytes32(uint256(11)), 0, bytes32(0), bytes32(0)
        );

        uint256 id = escrow.create(cfg, auth);

        escrow.release(id);
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AlreadySettled.selector));
        escrow.refund(id);
    }
}
