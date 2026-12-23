// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @dev The project vendors no libraries. This declares the few forge-std names the property tests use.
interface VmProps {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function deal(address account, uint256 balance) external;
    function prank(address sender) external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata data) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
    function snapshotState() external returns (uint256);
    function revertToState(uint256 id) external returns (bool);
    function revertToStateAndDelete(uint256 id) external returns (bool);
    function computeCreateAddress(address deployer, uint256 nonce) external pure returns (address);
    function getNonce(address account) external view returns (uint64);
    function toBase64(bytes calldata data) external pure returns (string memory);
    function toString(uint256 value) external pure returns (string memory);
    function split(string calldata input, string calldata delimiter) external pure returns (string[] memory);
    function contains(string calldata subject, string calldata search) external returns (bool);
    function parseJsonKeys(string calldata json, string calldata key) external pure returns (string[] memory);
    function parseJsonString(string calldata json, string calldata key) external pure returns (string memory);
    function parseJsonStringArray(string calldata json, string calldata key) external pure returns (string[] memory);
    function parseJsonUint(string calldata json, string calldata key) external pure returns (uint256);
    function parseJsonAddress(string calldata json, string calldata key) external pure returns (address);
    function assertTrue(bool condition, string calldata reason) external pure;
    function assertFalse(bool condition, string calldata reason) external pure;
    function assertEq(uint256 a, uint256 b, string calldata reason) external pure;
    function assertEq(address a, address b, string calldata reason) external pure;
    function assertEq(bytes32 a, bytes32 b, string calldata reason) external pure;
    function assertEq(string calldata a, string calldata b, string calldata reason) external pure;
    function assertEq(bytes calldata a, bytes calldata b, string calldata reason) external pure;
}

abstract contract Test {
    VmProps internal constant vm = VmProps(address(uint160(uint256(keccak256("hevm cheat code")))));

    function assertTrue(bool condition, string memory reason) internal pure {
        vm.assertTrue(condition, reason);
    }

    function assertFalse(bool condition, string memory reason) internal pure {
        vm.assertFalse(condition, reason);
    }

    function assertEq(uint256 a, uint256 b, string memory reason) internal pure {
        vm.assertEq(a, b, reason);
    }

    function assertEq(address a, address b, string memory reason) internal pure {
        vm.assertEq(a, b, reason);
    }

    function assertEq(bytes32 a, bytes32 b, string memory reason) internal pure {
        vm.assertEq(a, b, reason);
    }

    function assertEq(string memory a, string memory b, string memory reason) internal pure {
        vm.assertEq(a, b, reason);
    }

    function assertEq(bytes memory a, bytes memory b, string memory reason) internal pure {
        vm.assertEq(a, b, reason);
    }

    /// @dev Wraps into [low, high] without discarding a run.
    function bound(uint256 value, uint256 low, uint256 high) internal pure returns (uint256) {
        uint256 size = high - low + 1;
        return size == 0 ? value : low + value % size;
    }

    /// @dev Local actors only. None of these is a deployment parameter.
    function actor(string memory label) internal pure returns (address) {
        return address(uint160(uint256(keccak256(bytes(label)))));
    }
}
