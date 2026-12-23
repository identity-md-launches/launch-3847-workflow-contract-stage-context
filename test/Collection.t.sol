// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest, Vm} from "./Support.sol";

contract CollectionTest is PlaceTest {
    event log_named_uint(string key, uint256 value);

    Places private places;

    function setUp() public {
        places = new Places(TREASURY, ROOT);
    }

    function test_deploysUnderGasCapWithOneConsecutiveTransfer() public {
        vm.recordLogs();
        uint256 beforeGas = gasleft();
        Places fresh = new Places(TREASURY, ROOT);
        uint256 createGas = beforeGas - gasleft();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        emit log_named_uint("Collection CREATE gas", createGas);
        uint256 intrinsic = 21_000 + 16 * (type(Places).creationCode.length + 64);
        require(createGas + intrinsic < 16_777_216, "deployment gas");
        require(address(fresh).code.length <= 24_576, "runtime size");
        require(logs.length == 1 && logs[0].emitter == address(fresh), "expected single event");
        bytes32[] memory topics = logs[0].topics;
        require(topics.length == 4, "indexed fields");
        require(topics[0] == keccak256("ConsecutiveTransfer(uint256,uint256,address,address)"), "ERC-2309");
        require(topics[1] == bytes32(uint256(1)) && abi.decode(logs[0].data, (uint256)) == 3000, "ID range");
        require(topics[2] == bytes32(0) && topics[3] == _topic(address(fresh)), "issuance recipient");
    }

    function test_inventoryAndLaunchInputs() public view {
        _equal(places.name(), "Personal Superposition Token");
        _equal(places.symbol(), "PLACE");
        require(places.treasury() == TREASURY && places.merkleRoot() == ROOT && ROOT == _leaf(TREASURY), "inputs");
        require(places.totalSupply() == 3000 && places.balanceOf(address(places)) == 3000, "supply");
        require(places.claimedCount() == 0 && places.balanceOf(TREASURY) == 0, "allocation");
        for (uint256 id = 1; id <= 3000; ++id) {
            require(places.ownerOf(id) == address(places), "unissued place");
        }
    }

    function test_rejectsEmptyDeploymentParameters() public {
        vm.expectRevert(Places.InvalidAddress.selector);
        new Places(address(0), ROOT);
        vm.expectRevert(Places.InvalidRoot.selector);
        new Places(TREASURY, bytes32(0));
    }

    function test_interfaces() public view {
        require(places.supportsInterface(0x01ffc9a7), "ERC-165");
        require(places.supportsInterface(0x80ac58cd), "ERC-721");
        require(places.supportsInterface(0x5b5e139f), "metadata");
        require(places.supportsInterface(0x2a55205a), "royalty");
        require(places.supportsInterface(0x49064906), "metadata update");
        require(!places.supportsInterface(0xffffffff) && !places.supportsInterface(0x780e9d63), "unsupported");
    }

    function test_invalidIdsAndZeroBalanceQueryRevert() public {
        vm.expectRevert(Places.InvalidAddress.selector);
        places.balanceOf(address(0));
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.ownerOf(0);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.getApproved(3001);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.tokenURI(0);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.contentHash(3001);
        vm.expectRevert(Places.InvalidTokenId.selector);
        places.transferFrom(TREASURY, BUYER, type(uint256).max);
    }

    function test_noAdminMintBurnOrUpgradeEntryPoints() public {
        bytes[] memory calls = new bytes[](10);
        calls[0] = abi.encodeWithSignature("owner()");
        calls[1] = abi.encodeWithSignature("transferOwnership(address)", BUYER);
        calls[2] = abi.encodeWithSignature("grantRole(bytes32,address)", ROOT, BUYER);
        calls[3] = abi.encodeWithSignature("setTreasury(address)", BUYER);
        calls[4] = abi.encodeWithSignature("setMerkleRoot(bytes32)", _leaf(BUYER));
        calls[5] = abi.encodeWithSignature("pause()");
        calls[6] = abi.encodeWithSignature("mint(address,uint256)", BUYER, 3001);
        calls[7] = abi.encodeWithSignature("burn(uint256)", 1);
        calls[8] = abi.encodeWithSignature("upgradeTo(address)", BUYER);
        calls[9] = abi.encodeWithSignature("initialize(address)", BUYER);
        _claim(places, TREASURY);
        for (uint256 i; i < calls.length; ++i) {
            vm.prank(TREASURY);
            (bool ok,) = address(places).call(calls[i]);
            require(!ok, "unexpected privileged selector");
        }
        require(places.ownerOf(1) == TREASURY && places.totalSupply() == 3000, "authorization changed");
    }

    function test_onlyClaimCanReleaseInventory() public {
        vm.expectRevert(Places.UnclaimedPlace.selector);
        vm.prank(TREASURY);
        places.approve(BUYER, 1);
        vm.expectRevert(Places.UnclaimedPlace.selector);
        vm.prank(TREASURY);
        places.transferFrom(address(places), TREASURY, 1);
        require(places.balanceOf(address(places)) == 3000, "lost inventory");
    }

    function test_sepoliaClaimEmitsTransferClaimedAndMetadataUpdateWithoutTithe() public {
        uint256 start = TREASURY.balance;
        vm.recordLogs();
        require(_claim(places, TREASURY) == 1, "claim ID");
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 3, "claim events");
        for (uint256 i; i < logs.length; ++i) {
            require(logs[i].emitter == address(places), "wrong emitter");
        }
        bytes32[] memory transfer = logs[0].topics;
        require(transfer.length == 4 && transfer[0] == keccak256("Transfer(address,address,uint256)"), "Transfer");
        require(transfer[1] == _topic(address(places)) && transfer[2] == _topic(TREASURY), "from/to");
        require(transfer[3] == bytes32(uint256(1)), "transferred ID");
        bytes32[] memory claimed = logs[1].topics;
        require(claimed.length == 3 && claimed[0] == keccak256("Claimed(address,uint256)"), "Claimed");
        require(claimed[1] == _topic(TREASURY) && claimed[2] == bytes32(uint256(1)), "claim topics");
        require(logs[2].topics.length == 1 && logs[2].topics[0] == keccak256("MetadataUpdate(uint256)"), "ERC-4906");
        require(abi.decode(logs[2].data, (uint256)) == 1, "metadata ID");
        require(TREASURY.balance == start && address(places).balance == 0, "claim payment");
        require(places.ownerOf(1) == TREASURY && places.balanceOf(TREASURY) == 1, "claim ownership");
        require(places.ownerOf(2) == address(places) && places.balanceOf(address(places)) == 2999, "inventory");
        require(places.totalSupply() == 3000 && places.claimedCount() == 1, "counters");
    }

    function test_rejectsEthOnClaimAndDirectDeposit() public {
        vm.deal(TREASURY, 1 ether);
        vm.prank(TREASURY);
        (bool paid,) = address(places).call{value: 1}(abi.encodeCall(Places.claim, (new bytes32[](0))));
        vm.prank(TREASURY);
        (bool sent,) = address(places).call{value: 1}("");
        require(!paid && !sent && address(places).balance == 0, "accepted ETH");
        require(places.claimedCount() == 0 && !places.hasClaimed(TREASURY), "claim consumed");
    }

    function test_invalidAndForeignProofsDoNotConsumeClaim() public {
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = ROOT;
        vm.expectRevert(Places.InvalidProof.selector);
        vm.prank(TREASURY);
        places.claim(proof);
        vm.expectRevert(Places.InvalidProof.selector);
        _claim(places, BUYER);
        require(places.claimedCount() == 0 && !places.hasClaimed(TREASURY), "consumed");
        require(_claim(places, TREASURY) == 1, "skipped ID");
    }

    function test_replayRejectedBeforeAndAfterSale() public {
        _claim(places, TREASURY);
        vm.expectRevert(Places.AlreadyClaimed.selector);
        _claim(places, TREASURY);
        vm.prank(TREASURY);
        places.transferFrom(TREASURY, BUYER, 1);
        vm.expectRevert(Places.AlreadyClaimed.selector);
        _claim(places, TREASURY);
        require(places.hasClaimed(TREASURY) && places.claimedTokenId(TREASURY) == 1, "lost claim");
        require(places.boundKey(1) == TREASURY && places.ownerOf(1) == BUYER, "binding");
        require(!places.hasClaimed(BUYER) && places.claimedTokenId(BUYER) == 0, "buyer consumed");
    }
}
