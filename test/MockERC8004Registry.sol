// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Test double for the ERC-8004 Identity Registry interface used by Aevum.
contract MockERC8004Registry {
    mapping(uint256 => address) public agentOwners;
    mapping(uint256 => address) public agentWallets;

    function ownerOf(uint256 agentId) external view returns (address) {
        return agentOwners[agentId];
    }

    function getAgentWallet(uint256 agentId) external view returns (address) {
        return agentWallets[agentId];
    }

    function setAgent(uint256 agentId, address owner, address wallet) external {
        agentOwners[agentId] = owner;
        agentWallets[agentId] = wallet;
    }
}
