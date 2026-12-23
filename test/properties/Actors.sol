// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../../src/PersonalSuperpositionToken.sol";

/// @dev A Merkle tree by the published rule: odd nodes move up unchanged, smaller hash first.
library Tree {
    function leaf(address account) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(account));
    }

    function pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return uint256(a) < uint256(b) ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    /// @notice The root over `accounts`, in the order given, and the bottom-up proof of entry `index`.
    function build(address[] memory accounts, uint256 index)
        internal
        pure
        returns (bytes32 root, bytes32[] memory proof)
    {
        bytes32[] memory nodes = new bytes32[](accounts.length);
        for (uint256 i; i < nodes.length; ++i) {
            nodes[i] = leaf(accounts[i]);
        }
        bytes32[] memory found = new bytes32[](32);
        uint256 depth;
        while (nodes.length > 1) {
            uint256 sibling = index ^ 1;
            if (sibling < nodes.length) found[depth++] = nodes[sibling];
            bytes32[] memory parents = new bytes32[]((nodes.length + 1) / 2);
            for (uint256 i; i < parents.length; ++i) {
                parents[i] = 2 * i + 1 == nodes.length ? nodes[2 * i] : pair(nodes[2 * i], nodes[2 * i + 1]);
            }
            nodes = parents;
            index /= 2;
        }
        root = nodes[0];
        proof = new bytes32[](depth);
        for (uint256 i; i < depth; ++i) {
            proof[i] = found[i];
        }
    }
}

/// @dev A contract wallet that accepts ETH and places, and records each arrival in an event.
contract Vault {
    event Received(address from, uint256 value);
    event Place(address operator, address from, uint256 id, bytes data);

    receive() external payable {
        emit Received(msg.sender, msg.value);
    }

    function onERC721Received(address operator, address from, uint256 id, bytes calldata data)
        external
        returns (bytes4)
    {
        emit Place(operator, from, id, data);
        return 0x150b7a02;
    }
}

/// @dev Accepts places and refuses ETH.
contract Refuser {
    error NoEther();

    receive() external payable {
        revert NoEther();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return 0x150b7a02;
    }
}

/// @dev Accepts ETH but has no ERC-721 receiver function.
contract Mute {
    receive() external payable {}
}

/// @dev On every payment and receipt, tries to pass each place it holds to an accomplice.
contract Thief {
    address public immutable accomplice;
    uint256 public attempts;
    uint256 public successes;

    constructor(address accomplice_) {
        accomplice = accomplice_;
    }

    receive() external payable {
        _steal(Places(msg.sender));
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        _steal(Places(msg.sender));
        return 0x150b7a02;
    }

    function _steal(Places places) private {
        uint256 last = places.claimedCount();
        for (uint256 id = 1; id <= last; ++id) {
            if (places.ownerOf(id) != address(this)) continue;
            ++attempts;
            try places.transferFrom(address(this), accomplice, id) {
                ++successes;
            } catch {}
        }
    }
}
