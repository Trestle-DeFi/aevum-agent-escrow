// SPDX-License-Identifier: MIT
pragma solidity ^0.8.37;

interface IERC8004Registry {
    function isVerified(address agent) external view returns (bool);
}
