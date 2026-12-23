// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LaunchToken} from "../src/LaunchToken.sol";
import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree} from "./properties/Actors.sol";
import {Test} from "./properties/Test.sol";

/// @dev Deploys through CREATE2 as the launch factory does, so the constructor's sender is a contract.
contract Factory {
    function deploy(address treasury, bytes32 root) external payable returns (address created) {
        bytes memory code = abi.encodePacked(type(Places).creationCode, abi.encode(treasury, root));
        assembly ("memory-safe") {
            created := create2(callvalue(), add(code, 32), mload(code), 1)
        }
    }
}

/// @notice Reads the deployed bytecode, so an administrative function under any name would be found.
contract SurfaceTest is Test {
    Places private places;

    function setUp() public {
        places = new Places(actor("treasury actor"), Tree.leaf(address(this)));
    }

    /// @dev Every selector the dispatcher compares: PUSH4 selector, EQ, PUSH2 target, JUMPI.
    function _selectors(bytes memory code) private pure returns (bytes4[] memory found) {
        bytes4[] memory buffer = new bytes4[](64);
        uint256 count;
        for (uint256 i; i + 9 < code.length; ++i) {
            uint8 op = uint8(code[i]);
            if (op == 0x63 && code[i + 5] == 0x14 && code[i + 6] == 0x61 && code[i + 9] == 0x57) {
                buffer[count++] = bytes4(bytes.concat(code[i + 1], code[i + 2], code[i + 3], code[i + 4]));
            }
            if (op >= 0x60 && op <= 0x7f) i += op - 0x5f;
        }
        found = new bytes4[](count);
        for (uint256 i; i < count; ++i) {
            found[i] = buffer[i];
        }
    }

    function _assertExactly(bytes memory code, string memory signatures) private pure {
        string[] memory expected = vm.split(signatures, " ");
        bytes4[] memory found = _selectors(code);
        assertEq(found.length, expected.length, "number of functions");
        for (uint256 i; i < expected.length; ++i) {
            bytes4 selector = bytes4(keccak256(bytes(expected[i])));
            bool present;
            for (uint256 j; j < found.length; ++j) {
                if (found[j] == selector) present = true;
            }
            assertTrue(present, expected[i]);
        }
    }

    function test_collectionHasExactlyTheSpecifiedFunctions() public view {
        _assertExactly(
            address(places).code,
            "approve(address,uint256) balanceOf(address) boundKey(uint256) claim(bytes32[]) claimedCount() "
            "claimedTokenId(address) contentHash(uint256) getApproved(uint256) hasClaimed(address) "
            "isApprovedForAll(address,address) merkleRoot() name() ownerOf(uint256) royaltyInfo(uint256,uint256) "
            "safeTransferFrom(address,address,uint256) safeTransferFrom(address,address,uint256,bytes) "
            "setApprovalForAll(address,bool) supportsInterface(bytes4) symbol() tokenURI(uint256) totalSupply() "
            "transferFrom(address,address,uint256) treasury()"
        );
    }

    function test_launchTokenHasExactlyTheErc20Functions() public {
        _assertExactly(
            address(new LaunchToken()).code,
            "allowance(address,address) approve(address,uint256) balanceOf(address) decimals() name() symbol() "
            "totalSupply() transfer(address,uint256) transferFrom(address,address,uint256)"
        );
    }

    /// @dev No DELEGATECALL, CALLCODE, SELFDESTRUCT, CREATE or CREATE2 where execution can reach.
    function test_runtimesCannotDelegateDestroyOrDeploy() public {
        bytes[2] memory codes = [address(places).code, address(new LaunchToken()).code];
        for (uint256 k; k < codes.length; ++k) {
            bool reachable = true;
            for (uint256 i; i < codes[k].length; ++i) {
                uint8 op = uint8(codes[k][i]);
                if (op == 0x5b) reachable = true;
                if (op >= 0x60 && op <= 0x7f) {
                    i += op - 0x5f;
                    continue;
                }
                if (reachable) {
                    assertTrue(op != 0xf4 && op != 0xf2 && op != 0xff && op != 0xf0 && op != 0xf5, "forbidden opcode");
                }
                if (op == 0x00 || op == 0x56 || op == 0xf3 || op == 0xfd || op == 0xfe) reachable = false;
            }
        }
    }

    function testFuzz_unknownSelectorsRevert(bytes4 selector, bytes calldata tail) public {
        bytes4[] memory known = _selectors(address(places).code);
        for (uint256 i; i < known.length; ++i) {
            if (known[i] == selector) return;
        }
        (bool ok,) = address(places).call(abi.encodePacked(selector, tail));
        assertFalse(ok, "answered an unknown selector");
    }

    /// @dev Only the three transfers may carry ETH. Each call here succeeds without it.
    function test_everyOtherWriteRefusesOneWei() public {
        vm.deal(address(this), 1 ether);
        bytes[3] memory calls = [
            abi.encodeCall(Places.claim, (new bytes32[](0))),
            abi.encodeCall(Places.approve, (address(1), 1)),
            abi.encodeCall(Places.setApprovalForAll, (address(1), true))
        ];
        for (uint256 i; i < calls.length; ++i) {
            (bool paid,) = address(places).call{value: 1}(calls[i]);
            assertFalse(paid, "accepted ETH");
            (bool free,) = address(places).call(calls[i]);
            assertTrue(free, "refused without ETH");
        }
        assertEq(address(places).balance, 0, "kept ETH");
    }

    function test_supportsOnlyTheFiveInterfaces() public view {
        // ERC-165 requires false for 0xffffffff. Enumerable and receiver are not implemented.
        bytes4[5] memory no = [bytes4(0xffffffff), 0x00000000, 0x780e9d63, 0x150b7a02, 0x36372b07];
        for (uint256 i; i < no.length; ++i) {
            assertFalse(places.supportsInterface(no[i]), "claims an interface it lacks");
        }
    }

    function testFuzz_supportsNoOtherInterface(bytes4 id) public view {
        bool known = id == 0x01ffc9a7 || id == 0x80ac58cd || id == 0x5b5e139f || id == 0x2a55205a || id == 0x49064906;
        assertTrue(places.supportsInterface(id) == known, "interface answer");
    }

    function test_factoryGetsNoPlaceNorRole() public {
        Factory factory = new Factory();
        Places fresh = Places(factory.deploy(address(this), Tree.leaf(address(this))));
        assertTrue(address(fresh).code.length != 0, "constructor failed");
        assertEq(fresh.balanceOf(address(factory)), 0, "factory balance");
        assertEq(fresh.ownerOf(1), address(fresh), "first place");
        assertEq(fresh.ownerOf(3000), address(fresh), "last place");
        assertEq(fresh.treasury(), address(this), "treasury");
        vm.expectRevert(Places.InvalidProof.selector);
        vm.prank(address(factory));
        fresh.claim(new bytes32[](0));
    }

    function test_constructorRefusesEtherAndItselfAsTreasury() public {
        Factory factory = new Factory();
        vm.deal(address(this), 1);
        assertEq(factory.deploy{value: 1}(address(this), Tree.leaf(address(this))), address(0), "payable constructor");
        address next = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
        vm.expectRevert(Places.InvalidAddress.selector);
        new Places(next, Tree.leaf(address(this)));
    }
}
