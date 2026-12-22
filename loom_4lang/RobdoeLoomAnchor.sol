// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
contract RobdoeLoomAnchor {
    struct Seal { bytes32 prevRoot; bytes32 rootSha256; uint256 blockNumber; }
    mapping(bytes32 => Seal) public seals;
    event SealAnchored(bytes32 indexed rootSha256, bytes32 indexed prevRoot, uint256 blockNumber);
    function anchor(bytes32 prevRoot, bytes32 rootSha256, uint256 blockNumber) external {
        seals[rootSha256] = Seal(prevRoot, rootSha256, blockNumber);
        emit SealAnchored(rootSha256, prevRoot, blockNumber);
    }
}
