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

/// @notice Local-only end-to-end demo against an Aevum fork.
/// @dev These are Anvil's public default test keys. This script refuses to run on
///      any chain except the starter kit's local fork (chain ID 440050).
contract ForkDemo is Script {
    uint256 internal constant BUYER_KEY =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant RELAYER_KEY =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    address internal constant REGISTRY = 0xF45E7f39Caba1d2055f613970575a7e7069636Be;
    bytes32 internal constant RECEIVE_TYPEHASH = keccak256(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    error WrongChain();
    error InsufficientBuyerBalance(uint256 available, uint256 required);

    function run() external {
        if (block.chainid != 440050) revert WrongChain();

        address escrowAddress = vm.envAddress("FORK_ESCROW_ADDRESS");
        AevumAgentEscrow escrow = AevumAgentEscrow(escrowAddress);
        address buyer = vm.addr(BUYER_KEY);
        address payee = IERC8004Registry(REGISTRY).getAgentWallet(1);

        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 30 minutes;
        uint256 amount = 5e6;
        uint256 buyerBalance = ITUSD8(TUSD8).balanceOf(buyer);
        if (buyerBalance < amount) {
            revert InsufficientBuyerBalance(buyerBalance, amount);
        }

        AevumAgentEscrow.EscrowConfig memory cfg = AevumAgentEscrow.EscrowConfig({
            orderId: keccak256("fork-demo-script-1"),
            payer: buyer,
            payee: payee,
            payeeAgentId: 1,
            amount: amount,
            maxPerTx: 10e6,
            sessionExpiry: block.timestamp + 1 hours,
            sessionAgent: buyer
        });

        (uint8 v, bytes32 r, bytes32 s) = _signAuthorization(escrow, cfg, validAfter, validBefore);

        vm.broadcast(RELAYER_KEY);
        uint256 id = escrow.create(
            cfg,
            AevumAgentEscrow.EIP3009Auth({
                validAfter: validAfter, validBefore: validBefore, v: v, r: r, s: s
            })
        );

        vm.broadcast(BUYER_KEY);
        escrow.release(id);

        console.log("Local fork demo escrow id:", id);
        console.log("Buyer:", buyer);
        console.log("ERC-8004 agent 1 wallet:", payee);
    }

    function _signAuthorization(
        AevumAgentEscrow escrow,
        AevumAgentEscrow.EscrowConfig memory cfg,
        uint256 validAfter,
        uint256 validBefore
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
        return vm.sign(BUYER_KEY, digest);
    }
}
