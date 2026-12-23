// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree} from "./properties/Actors.sol";
import {Test} from "./properties/Test.sol";

/// @notice Parses what tokenURI returns for all 3000 places, as a wallet would, instead of comparing a few
///         strings. The expected tiles are the README's list written out in full.
contract MetadataPropertiesTest is Test {
    string private constant TILES = "aperiodic-01 aperiodic-02 aperiodic-03 aperiodic-04 aperiodic-05 eintile-02 eintile-03 eintile-04 "
        "eintile-05 eintile-06 eintile-07 eintile-08 eintile-09 eintile-10 eintile-11 eintile-12 eintile-13 "
        "eintile-14 eintile-15 eintile-16 eintile-17 eintile-18 eintile-19 eintile-20 eintile-21 eintile-22 "
        "eintile-23 eintile-24";
    string private constant WORDS = "arc beam coil dart edge fold grid hat iris join kite loop mesh node orbit path";
    bytes private constant PREFIX = "data:application/json;base64,";

    Places private places;

    function setUp() public {
        places = new Places(actor("treasury actor"), Tree.leaf(address(this)));
    }

    function _sextet(uint8 c) private pure returns (uint256) {
        if (c >= 97) return c - 71; // a to z
        if (c >= 65) return c - 65; // A to Z
        if (c >= 48) return c + 4; // 0 to 9
        return c == 43 ? 62 : 63; // + and /
    }

    /// @dev Decodes the URI, and checks with the cheatcode encoder that it was canonical base64.
    function _json(Places from, uint256 id) private view returns (string memory) {
        bytes memory uri = bytes(from.tokenURI(id));
        for (uint256 i; i < PREFIX.length; ++i) {
            assertTrue(uri[i] == PREFIX[i], "data URI prefix");
        }
        uint256 size = uri.length - PREFIX.length;
        assertEq(size % 4, 0, "base64 length");
        uint256 padding = (uri[uri.length - 1] == "=" ? 1 : 0) + (uri[uri.length - 2] == "=" ? 1 : 0);
        bytes memory json = new bytes(size / 4 * 3 - padding);
        uint256 bits;
        uint256 have;
        uint256 at;
        for (uint256 i = PREFIX.length; at < json.length; ++i) {
            bits = (bits << 6) | _sextet(uint8(uri[i]));
            have += 6;
            if (have >= 8) {
                have -= 8;
                json[at++] = bytes1(uint8(bits >> have));
                bits &= (1 << have) - 1;
            }
        }
        assertEq(string.concat(string(PREFIX), vm.toBase64(json)), string(uri), "not canonical base64");
        assertEq(keccak256(json), from.contentHash(id), "contentHash is not over the displayed bytes");
        return string(json);
    }

    function _digit(string memory word) private pure returns (uint256) {
        string[] memory words = vm.split(WORDS, " ");
        for (uint256 i; i < words.length; ++i) {
            if (keccak256(bytes(words[i])) == keccak256(bytes(word))) return i;
        }
        revert("a word outside the list");
    }

    /// @dev External, so each place starts with fresh memory.
    function check(uint256 id) external {
        string memory json = _json(places, id);
        assertEq(vm.parseJsonKeys(json, "$").length, 5, "fields");
        assertEq(vm.parseJsonString(json, ".name"), string.concat("Place ", vm.toString(id)), "name");
        assertEq(vm.parseJsonString(json, ".tile"), vm.split(TILES, " ")[(id - 1) % 28], "tile");
        string[] memory words = vm.parseJsonStringArray(json, ".words");
        assertEq(words.length, 3, "three words");
        assertEq(256 * _digit(words[0]) + 16 * _digit(words[1]) + _digit(words[2]), id - 1, "words spell N-1");
        assertTrue(vm.contains(json, '"$PLACE":1,'), "$PLACE is the number 1");
        assertTrue(vm.contains(json, '"bound_key":null}'), "bound before claim");
    }

    function _checkRange(uint256 first, uint256 last) private {
        for (uint256 id = first; id <= last; ++id) {
            this.check(id);
        }
    }

    function test_places1To750() public {
        _checkRange(1, 750);
    }

    function test_places751To1500() public {
        _checkRange(751, 1500);
    }

    function test_places1501To2250() public {
        _checkRange(1501, 2250);
    }

    function test_places2251To3000() public {
        _checkRange(2251, 3000);
    }

    /// @dev Leading zeros, high bytes and any other address must read back as the claimant.
    function _bind(address claimant) private {
        Places fresh = new Places(actor("treasury actor"), Tree.leaf(claimant));
        vm.prank(claimant);
        fresh.claim(new bytes32[](0));
        string memory json = _json(fresh, 1);
        assertEq(vm.parseJsonAddress(json, ".bound_key"), claimant, "bound_key");
        string memory key = vm.parseJsonString(json, ".bound_key");
        assertEq(bytes(key).length, 42, "bound_key width");
        for (uint256 i; i < 42; ++i) {
            assertFalse(bytes(key)[i] >= "A" && bytes(key)[i] <= "F", "bound_key is lowercase");
        }
    }

    function test_boundKeyKeepsLeadingZerosAndFullWidth() public {
        _bind(address(1));
        _bind(address(type(uint160).max));
        _bind(address(uint160(0xab) << 152));
    }

    function testFuzz_boundKeyIsTheClaimant(uint160 claimant) public {
        // Nonzero, and never the low addresses the precompiles and cheatcodes use.
        _bind(address(uint160(bound(claimant, 0x10000, type(uint160).max))));
    }

    function testFuzz_idsOutsideTheCollectionRevertInEveryView(uint256 id) public {
        _outside(bound(id, 3001, type(uint256).max));
    }

    function test_firstIdsOutsideTheCollectionRevert() public {
        _outside(0);
        _outside(3001);
        _outside(type(uint256).max);
    }

    function _outside(uint256 id) private {
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.tokenURI(id);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.contentHash(id);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.ownerOf(id);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.getApproved(id);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.approve(address(1), id);
    }
}
