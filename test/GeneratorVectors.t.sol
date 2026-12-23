// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree} from "./properties/Actors.sol";
import {Test} from "./properties/Test.sol";

/// @notice The published generator and the contract must agree, or a listed account cannot claim. These
///         vectors are the unedited output of `node tools/generate-tree.mjs` for eight unsorted entries, one of
///         them a duplicate: seven leaves, so the last one moves up unpaired. All are local test accounts.
contract GeneratorVectorsTest is Test {
    bytes32 private constant ROOT = 0x1aa40ac64c232c9ee5101b0063eca507777e098abd840ce0d84028142359cc26;
    address[7] private members;
    bytes[7] private proofs;

    function setUp() public {
        members[0] = address(uint160(0x00e4f964df6995f4ec0cbcba38870689fec10e0e34));
        proofs[0] = abi.encode(
            bytes32(0x6a171ed35abcc02eae78b3c1e8e9bd6575aefd4f4430c4643036a62b0c4019f0),
            bytes32(0xb78c41305b66f41868a543459567fcebb45fcb7b1950a88c26620398a67ef30f),
            bytes32(0x61c14d40565a51c17c0ae382f851812f038675e83f6f9fecdb4d48f9efc9788d)
        );
        members[1] = address(uint160(0x00e4f964df6995f4fc0cbcba38870689fec10e0e34));
        proofs[1] = abi.encode(
            bytes32(0x72d797ea588b75860a29a7643e94cc933bff591409f343a8c0e2e4caf675e344),
            bytes32(0xb78c41305b66f41868a543459567fcebb45fcb7b1950a88c26620398a67ef30f),
            bytes32(0x61c14d40565a51c17c0ae382f851812f038675e83f6f9fecdb4d48f9efc9788d)
        );
        members[2] = address(uint160(0x00e4f964df6995f50c0cbcba38870689fec10e0e34));
        proofs[2] = abi.encode(
            bytes32(0x23e272df54bf8b41dd320af258c96c72ebe20f25c4d79c316661ee820f564dd4),
            bytes32(0x30cb5fd1dc241b7b5381b8a4399036e50b9053432dd76f4ec244ed1cc344abc1),
            bytes32(0x61c14d40565a51c17c0ae382f851812f038675e83f6f9fecdb4d48f9efc9788d)
        );
        members[3] = address(uint160(0x00e4f964df6995f51c0cbcba38870689fec10e0e34));
        proofs[3] = abi.encode(
            bytes32(0x89fd6ab53d7e9ea6244d3644854ee70dc0e5c2141658e626340f29135a5de943),
            bytes32(0x30cb5fd1dc241b7b5381b8a4399036e50b9053432dd76f4ec244ed1cc344abc1),
            bytes32(0x61c14d40565a51c17c0ae382f851812f038675e83f6f9fecdb4d48f9efc9788d)
        );
        members[4] = address(uint160(0x00e4f964df6995f52c0cbcba38870689fec10e0e34));
        proofs[4] = abi.encode(
            bytes32(0xf4a844955eae74d321bf3b8bd2e8ee49c4fb3a5c396a77fb6e07f810ce98c437),
            bytes32(0x11b5cbc257203b12403e2c3b4bdc5ee8484b549a47041d96a8c26ada2714c179),
            bytes32(0xb5ed43bee1f41b7d943a31d7f5ce2ed826e0d23164eaea2b2f2cb97bd089a0e3)
        );
        members[5] = address(uint160(0x00e4f964df6995f53c0cbcba38870689fec10e0e34));
        proofs[5] = abi.encode(
            bytes32(0xc1ac6fb3dc4a669d03757988dede5b927204d5aea3d576a5b9350ec1813c6fc0),
            bytes32(0x11b5cbc257203b12403e2c3b4bdc5ee8484b549a47041d96a8c26ada2714c179),
            bytes32(0xb5ed43bee1f41b7d943a31d7f5ce2ed826e0d23164eaea2b2f2cb97bd089a0e3)
        );
        members[6] = address(uint160(0x00e4f964df6995f54c0cbcba38870689fec10e0e34));
        proofs[6] = abi.encode(
            bytes32(0x3a335c36b7cfd7e584a5a21b08fbea126d935f1cea7cc7928698fb214e0708e3),
            bytes32(0xb5ed43bee1f41b7d943a31d7f5ce2ed826e0d23164eaea2b2f2cb97bd089a0e3)
        );
    }

    /// @dev Each proof is stored as its elements back to back.
    function _proof(uint256 index) private view returns (bytes32[] memory proof) {
        bytes memory packed = proofs[index];
        proof = new bytes32[](packed.length / 32);
        for (uint256 i; i < proof.length; ++i) {
            bytes32 word;
            assembly ("memory-safe") {
                word := mload(add(add(packed, 32), mul(i, 32)))
            }
            proof[i] = word;
        }
    }

    function test_everyListedAccountClaimsWithItsGeneratedProof() public {
        Places places = new Places(actor("treasury actor"), ROOT);
        // Last first, so a place follows the order of claims and not the order of the list.
        for (uint256 i = members.length; i > 0; --i) {
            vm.prank(members[i - 1]);
            assertEq(places.claim(_proof(i - 1)), members.length + 1 - i, "place");
        }
        assertEq(places.balanceOf(address(places)), 3000 - members.length, "inventory");
    }

    function test_noProofWorksForAnyOtherAccount() public {
        Places places = new Places(actor("treasury actor"), ROOT);
        for (uint256 i; i < members.length; ++i) {
            for (uint256 j; j < members.length; ++j) {
                if (i == j) continue;
                vm.expectRevert(Places.InvalidProof.selector);
                vm.prank(members[i]);
                places.claim(_proof(j));
            }
        }
        assertEq(places.claimedCount(), 0, "claimed with a borrowed proof");
    }

    function test_solidityTreeOfTheSuiteMatchesTheGenerator() public view {
        address[] memory list = new address[](members.length);
        for (uint256 i; i < list.length; ++i) {
            list[i] = members[i];
        }
        for (uint256 i; i < list.length; ++i) {
            (bytes32 root, bytes32[] memory proof) = Tree.build(list, i);
            assertEq(root, ROOT, "root");
            assertEq(keccak256(abi.encodePacked(proof)), keccak256(proofs[i]), "proof");
        }
    }
}
