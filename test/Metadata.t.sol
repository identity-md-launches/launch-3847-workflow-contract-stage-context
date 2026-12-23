// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest, Vm} from "./Support.sol";

contract MetadataTest is PlaceTest {
    Places private places;

    function setUp() public {
        places = new Places(TREASURY, ROOT);
    }

    function _check(uint256 id, string memory json, string memory base64) private view {
        _equal(places.tokenURI(id), string.concat("data:application/json;base64,", base64));
        require(places.contentHash(id) == keccak256(bytes(json)), "raw JSON hash");
    }

    function test_claimChangesBindingOnceAndTransferPreservesExactBytes() public {
        require(places.boundKey(1) == address(0), "initial binding");
        _check(
            1,
            '{"name":"Place 1","tile":"aperiodic-01","words":["arc","arc","arc"],"$PLACE":1,"bound_key":null}',
            "eyJuYW1lIjoiUGxhY2UgMSIsInRpbGUiOiJhcGVyaW9kaWMtMDEiLCJ3b3JkcyI6WyJhcmMiLCJhcmMiLCJhcmMiXSwiJFBMQUNFIjoxLCJib3VuZF9rZXkiOm51bGx9"
        );
        bytes32 secondHash = places.contentHash(2);
        _claim(places, TREASURY);
        _check(
            1,
            '{"name":"Place 1","tile":"aperiodic-01","words":["arc","arc","arc"],"$PLACE":1,"bound_key":"0x293a101c65a367263141e0f354f1c6fcd190cef3"}',
            "eyJuYW1lIjoiUGxhY2UgMSIsInRpbGUiOiJhcGVyaW9kaWMtMDEiLCJ3b3JkcyI6WyJhcmMiLCJhcmMiLCJhcmMiXSwiJFBMQUNFIjoxLCJib3VuZF9rZXkiOiIweDI5M2ExMDFjNjVhMzY3MjYzMTQxZTBmMzU0ZjFjNmZjZDE5MGNlZjMifQ=="
        );
        string memory bound = places.tokenURI(1);
        bytes32 digest = places.contentHash(1);
        vm.recordLogs();
        vm.prank(TREASURY);
        places.transferFrom(TREASURY, BUYER, 1);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 1 && logs[0].topics[0] == keccak256("Transfer(address,address,uint256)"), "changed");
        _equal(places.tokenURI(1), bound);
        require(places.contentHash(1) == digest && places.contentHash(2) == secondHash, "mutated");
    }

    function test_tileFamilyTransitionAndBase64Padding() public view {
        _check(
            5,
            '{"name":"Place 5","tile":"aperiodic-05","words":["arc","arc","edge"],"$PLACE":1,"bound_key":null}',
            "eyJuYW1lIjoiUGxhY2UgNSIsInRpbGUiOiJhcGVyaW9kaWMtMDUiLCJ3b3JkcyI6WyJhcmMiLCJhcmMiLCJlZGdlIl0sIiRQTEFDRSI6MSwiYm91bmRfa2V5IjpudWxsfQ=="
        );
        _check(
            6,
            '{"name":"Place 6","tile":"eintile-02","words":["arc","arc","fold"],"$PLACE":1,"bound_key":null}',
            "eyJuYW1lIjoiUGxhY2UgNiIsInRpbGUiOiJlaW50aWxlLTAyIiwid29yZHMiOlsiYXJjIiwiYXJjIiwiZm9sZCJdLCIkUExBQ0UiOjEsImJvdW5kX2tleSI6bnVsbH0="
        );
    }

    function test_digitOrderAndTileWrap() public view {
        require(
            places.contentHash(14)
                == keccak256(
                    '{"name":"Place 14","tile":"eintile-10","words":["arc","arc","node"],"$PLACE":1,"bound_key":null}'
                ),
            "two-digit tile"
        );
        require(
            places.contentHash(28)
                == keccak256(
                    '{"name":"Place 28","tile":"eintile-24","words":["arc","beam","loop"],"$PLACE":1,"bound_key":null}'
                ),
            "last tile"
        );
        require(
            places.contentHash(29)
                == keccak256(
                    '{"name":"Place 29","tile":"aperiodic-01","words":["arc","beam","mesh"],"$PLACE":1,"bound_key":null}'
                ),
            "tile cycle"
        );
        require(
            places.contentHash(257)
                == keccak256(
                    '{"name":"Place 257","tile":"aperiodic-05","words":["beam","arc","arc"],"$PLACE":1,"bound_key":null}'
                ),
            "most significant digit"
        );
        _check(
            3000,
            '{"name":"Place 3000","tile":"aperiodic-04","words":["loop","loop","hat"],"$PLACE":1,"bound_key":null}',
            "eyJuYW1lIjoiUGxhY2UgMzAwMCIsInRpbGUiOiJhcGVyaW9kaWMtMDQiLCJ3b3JkcyI6WyJsb29wIiwibG9vcCIsImhhdCJdLCIkUExBQ0UiOjEsImJvdW5kX2tleSI6bnVsbH0="
        );
    }
}
