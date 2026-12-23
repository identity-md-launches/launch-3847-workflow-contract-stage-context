// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest} from "./Support.sol";

contract ProofsTest is PlaceTest {
    // Consecutive local accounts keep the address order distinct from the leaf hash order.
    function _member(uint160 index) private pure returns (address) {
        return address(uint160(SELLER) + index);
    }

    function test_oddLeafPromotionAccountBindingAndLowestAvailableId() public {
        address first = _member(0);
        address second = _member(1);
        address last = _member(2);
        bytes32 branch = _pair(_leaf(first), _leaf(second));
        Places places = new Places(TREASURY, _pair(branch, _leaf(last)));
        bytes32[] memory proof = new bytes32[](2);
        proof[0] = _leaf(second);
        proof[1] = _leaf(last);
        vm.expectRevert(Places.InvalidProof.selector);
        vm.prank(second);
        places.claim(proof); // Another eligible account's proof.

        bytes32[] memory shortProof = new bytes32[](1);
        shortProof[0] = branch;
        vm.prank(last);
        require(places.claim(shortProof) == 1, "odd leaf");
        vm.prank(last);
        places.transferFrom(last, first, 1);
        vm.prank(first);
        require(places.claim(proof) == 2, "buyer still eligible");
        proof[0] = _leaf(first);
        vm.prank(second);
        require(places.claim(proof) == 3, "next ID");
        require(places.boundKey(1) == last && places.ownerOf(1) == first, "claimant vs owner");
        require(places.balanceOf(first) == 2 && places.balanceOf(address(places)) == 2997, "inventory");
        require(places.claimedCount() == 3 && places.ownerOf(4) == address(places), "order");
    }

    function test_rejectsPaddedOrDoubleHashedLeaf() public {
        Places padded = new Places(TREASURY, keccak256(abi.encode(SELLER)));
        Places twice = new Places(TREASURY, keccak256(abi.encode(_leaf(SELLER))));
        vm.expectRevert(Places.InvalidProof.selector);
        _claim(padded, SELLER);
        vm.expectRevert(Places.InvalidProof.selector);
        _claim(twice, SELLER);
    }

    function testFuzz_rejectsMutatedSibling(bytes32 mutation) public {
        Places places = new Places(TREASURY, _pair(_leaf(SELLER), _leaf(BUYER)));
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = _leaf(BUYER) ^ (mutation | bytes32(uint256(1)));
        vm.expectRevert(Places.InvalidProof.selector);
        vm.prank(SELLER);
        places.claim(proof);
        require(!places.hasClaimed(SELLER) && places.claimedCount() == 0, "claim consumed");
    }

    function test_fullInventoryStopsAt3000EvenWithAnotherValidProof() public {
        // Build a real tree and claim every place without modifying contract storage via cheatcodes.
        bytes32[][] memory levels = new bytes32[][](13);
        levels[0] = new bytes32[](3001);
        for (uint160 i; i < 3001; ++i) {
            levels[0][i] = _leaf(_member(i));
        }
        for (uint256 depth = 1; depth < levels.length; ++depth) {
            bytes32[] memory children = levels[depth - 1];
            levels[depth] = new bytes32[]((children.length + 1) / 2);
            for (uint256 i = 0; i < children.length; i += 2) {
                levels[depth][i / 2] = i + 1 < children.length ? _pair(children[i], children[i + 1]) : children[i];
            }
        }
        Places places = new Places(TREASURY, levels[12][0]);
        for (uint160 i; i < 3000; ++i) {
            bytes32[] memory proof = _proof(levels, i);
            vm.prank(_member(i));
            require(places.claim(proof) == i + 1, "wrong assignment");
        }
        require(places.ownerOf(3000) == _member(2999), "last place");
        require(places.balanceOf(address(places)) == 0 && places.claimedCount() == 3000, "inventory");
        bytes32[] memory finalProof = _proof(levels, 3000);
        vm.expectRevert(Places.SoldOut.selector);
        vm.prank(_member(3000));
        places.claim(finalProof);
        require(!places.hasClaimed(_member(3000)) && places.totalSupply() == 3000, "overissued");
    }

    function _proof(bytes32[][] memory levels, uint256 index) private pure returns (bytes32[] memory proof) {
        uint256 length = 0;
        for (uint256 depth; depth + 1 < levels.length; ++depth) {
            if (((index >> depth) ^ 1) < levels[depth].length) ++length;
        }
        proof = new bytes32[](length);
        uint256 cursor = 0;
        for (uint256 depth; depth + 1 < levels.length; ++depth) {
            uint256 sibling = (index >> depth) ^ 1;
            if (sibling < levels[depth].length) proof[cursor++] = levels[depth][sibling];
        }
    }
}
