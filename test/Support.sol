// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken} from "../src/PersonalSuperpositionToken.sol";

interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function deal(address account, uint256 balance) external;
    function prank(address sender) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata data) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
}

abstract contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    // Local test actors only. None of these are deployment parameters.
    address internal constant SELLER = address(bytes20(keccak256("local seller")));
    address internal constant BUYER = address(bytes20(keccak256("local buyer")));
    address internal constant OPERATOR = address(bytes20(keccak256("local operator")));

    function _equal(string memory actual, string memory expected) internal pure {
        require(keccak256(bytes(actual)) == keccak256(bytes(expected)), "strings differ");
    }

    function _topic(address account) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }
}

abstract contract PlaceTest is TestBase {
    address internal constant TREASURY = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    bytes32 internal constant ROOT = 0x994fd80a624ff4d46c9f1ef16a202ca22b935a087f9ec448b405507c4588efdc;

    function _leaf(address account) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(bytes20(account)));
    }

    function _pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(bytes.concat(a, b)) : keccak256(bytes.concat(b, a));
    }

    function _claim(PersonalSuperpositionToken collection, address account) internal returns (uint256) {
        vm.prank(account);
        return collection.claim(new bytes32[](0));
    }
}
