// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AevumAgentEscrow} from "../../contracts/AevumAgentEscrow.sol";
import {Signing} from "../Signing.sol";

interface ITUSD8 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function balanceOf(address owner) external view returns (uint256);
    function authorizationState(address authorizer, bytes32 nonce) external view returns (bool);
}

interface IERC8004Registry {
    function ownerOf(uint256 agentId) external view returns (address);
    function getAgentWallet(uint256 agentId) external view returns (address);
}

/// @notice Integration test against the real tUSD8 and ERC-8004 contracts on Aevum.
/// @dev Set AEVUM_RPC_URL=https://rpc-test.qday.info to run the live fork case.
contract AevumForkTest is Test {
    ITUSD8 constant TUSD8 = ITUSD8(0x456569838f1d43009A91ebA4263147Afd7233483);
    IERC8004Registry constant REGISTRY =
        IERC8004Registry(0xF45E7f39Caba1d2055f613970575a7e7069636Be);

    struct Flow {
        AevumAgentEscrow escrow;
        address buyer;
        uint256 buyerKey;
        address payee;
        uint256 payeeBalanceBefore;
    }

    function test_real_tusd8_and_erc8004_flow() public {
        string memory rpc = vm.envOr("AEVUM_RPC_URL", string(""));
        if (bytes(rpc).length != 0) vm.createSelectFork(rpc);
        if (block.chainid != 44005) return;

        Flow memory flow = _prepare();
        uint256 id = _create(flow);
        assertEq(TUSD8.balanceOf(address(flow.escrow)), 5e6);
        _releaseAndAssert(flow, id);
    }

    function _prepare() internal returns (Flow memory flow) {
        (flow.buyer, flow.buyerKey) = makeAddrAndKey("fork-buyer");
        flow.escrow = new AevumAgentEscrow(address(TUSD8), address(REGISTRY));
        deal(address(TUSD8), flow.buyer, 10e6);

        uint256 agentId = 1;
        flow.payee = REGISTRY.getAgentWallet(agentId);
        flow.payeeBalanceBefore = TUSD8.balanceOf(flow.payee);
        assertTrue(REGISTRY.ownerOf(agentId) != address(0));
        assertTrue(flow.payee != address(0));
    }

    function _create(Flow memory flow) internal returns (uint256 id) {
        AevumAgentEscrow.EscrowConfig memory cfg = AevumAgentEscrow.EscrowConfig({
            orderId: keccak256("fork-order"),
            payer: flow.buyer,
            payee: flow.payee,
            payeeAgentId: 1,
            amount: 5e6,
            maxPerTx: 10e6,
            sessionExpiry: block.timestamp + 1 hours,
            sessionAgent: flow.buyer
        });
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 30 minutes;
        bytes32 nonce = flow.escrow.authorizationNonce(cfg, validAfter, validBefore);
        Signing.Auth memory auth = Signing.Auth({
            from: flow.buyer,
            to: address(flow.escrow),
            value: cfg.amount,
            validAfter: validAfter,
            validBefore: validBefore,
            nonce: nonce
        });
        (uint8 v, bytes32 r, bytes32 s) =
            Signing.signReceive(vm, flow.buyerKey, TUSD8.DOMAIN_SEPARATOR(), auth);

        vm.prank(makeAddr("relayer"));
        id = flow.escrow
            .create(
                cfg,
                AevumAgentEscrow.EIP3009Auth({
                    validAfter: validAfter, validBefore: validBefore, v: v, r: r, s: s
                })
            );
    }

    function _releaseAndAssert(Flow memory flow, uint256 id) internal {
        vm.prank(flow.buyer);
        flow.escrow.release(id);

        assertEq(TUSD8.balanceOf(flow.payee), flow.payeeBalanceBefore + 5e6);
        assertEq(TUSD8.balanceOf(address(flow.escrow)), 0);
    }
}
