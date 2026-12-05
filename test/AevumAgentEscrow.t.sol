// SPDX-License-Identifier: MIT
pragma solidity ^0.8.37;

import {Test, console} from "forge-std/Test.sol";
import {AevumAgentEscrow} from "../contracts/AevumAgentEscrow.sol";

contract MockTUSD8 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes calldata authorization
    ) external returns (bool) {
        require(balanceOf[from] >= value, "insufficient balance");
        balanceOf[from] -= value;
        balanceOf[to] += value;
        return true;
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
    address relayer = address(0x3333);
    address sessionAgent = address(0x4444);
    address unverifiedPayee = address(0x5555);
    address other = address(0x6666);

    uint256 public constant AMOUNT = 100_000_000; // 100 tUSD8 (8 decimals)
    uint256 public constant MAX_PER_TX = 50_000_000; // 50 tUSD8

    function setUp() public {
        tusd8 = new MockTUSD8();
        registry = new MockERC8004Registry();
        escrow = new AevumAgentEscrow(address(tusd8), address(registry));

        tusd8.mint(payer, AMOUNT * 10);
        registry.setVerified(payee, true);
        registry.setVerified(unverifiedPayee, false);
    }

    function test_create_pulls_funds_via_eip3009() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        assertEq(escrow.escrows(id).payer, payer);
        assertEq(escrow.escrows(id).payee, payee);
        assertEq(escrow.escrows(id).amount, AMOUNT);
        assertEq(tusd8.balanceOf(address(escrow)), AMOUNT);
        assertEq(tusd8.balanceOf(payer), AMOUNT * 9);
    }

    function test_release_requires_verified_payee() public {
        uint256 id = escrow.create(
            payer, unverifiedPayee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.PayeeNotVerified.selector));
        escrow.release(id);
    }

    function test_release_succeeds_for_verified_payee() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        escrow.release(id);

        assertEq(tusd8.balanceOf(payee), AMOUNT);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
        assertTrue(escrow.escrows(id).released);
    }

    function test_release_blocks_over_limit() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        // amount (100) > maxPerTx (50) -> OverLimit
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.OverLimit.selector));
        escrow.release(id);
    }

    function test_release_blocks_expired_session() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp - 1 seconds,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.SessionExpired.selector));
        escrow.release(id);
    }

    function test_release_blocks_revoked_agent() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        escrow.revokeAgent(sessionAgent);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AgentRevokedError.selector));
        escrow.release(id);
    }

    function test_refund_after_expiry() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp - 1 seconds,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        escrow.refund(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
        assertEq(tusd8.balanceOf(address(escrow)), 0);
        assertTrue(escrow.escrows(id).refunded);
    }

    function test_refund_before_expiry_reverts() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.SessionExpired.selector));
        escrow.refund(id);
    }

    function test_revoke_agent_blocks_future_escrows() public {
        escrow.revokeAgent(sessionAgent);

        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AgentRevokedError.selector));
        escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );
    }

    function test_only_owner_can_revoke() public {
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.NotOwner.selector));
        escrow.revokeAgent(sessionAgent);
    }

    function test_cancel_refunds_payer() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        escrow.cancel(id);

        assertEq(tusd8.balanceOf(payer), AMOUNT * 10);
        assertTrue(escrow.escrows(id).cancelled);
    }

    function test_double_settle_reverts() public {
        uint256 id = escrow.create(
            payer, payee, AMOUNT, MAX_PER_TX, block.timestamp + 1 days,
            sessionAgent, block.timestamp, block.timestamp + 30 days, new bytes(0)
        );

        escrow.release(id);
        vm.expectRevert(abi.encodeWithSelector(AevumAgentEscrow.AlreadySettled.selector));
        escrow.refund(id);
    }
}
