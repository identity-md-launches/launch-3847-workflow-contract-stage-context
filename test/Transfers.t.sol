// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places, IERC721Receiver} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest, Vm} from "./Support.sol";

contract RecordingReceiver is IERC721Receiver {
    address public operator;
    address public previous;
    uint256 public id;
    bytes public payload;

    function onERC721Received(address sender, address from, uint256 tokenId, bytes calldata data)
        external
        returns (bytes4)
    {
        Places places = Places(msg.sender);
        require(places.ownerOf(tokenId) == address(this) && places.balanceOf(address(this)) == 1, "late update");
        require(places.getApproved(tokenId) == address(0), "stale approval");
        operator = sender;
        previous = from;
        id = tokenId;
        payload = data;
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract WrongReceiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return bytes4(0);
    }
}

contract TransfersTest is PlaceTest {
    Places private places;

    function setUp() public {
        places = new Places(TREASURY, ROOT);
        _claim(places, TREASURY);
        vm.prank(TREASURY);
        places.transferFrom(TREASURY, SELLER, 1);
    }

    function test_unauthorizedTransferApprovalAndIncorrectFromRevert() public {
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(TREASURY);
        places.transferFrom(SELLER, TREASURY, 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(OPERATOR);
        places.approve(OPERATOR, 1);
        vm.expectRevert(Places.IncorrectOwner.selector);
        vm.prank(SELLER);
        places.safeTransferFrom(BUYER, OPERATOR, 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(BUYER);
        places.safeTransferFrom(SELLER, BUYER, 1, "data");
        require(places.ownerOf(1) == SELLER && places.getApproved(1) == address(0), "changed");
    }

    function test_noBurnOrReturnToUnclaimableCustody() public {
        vm.expectRevert(Places.InvalidAddress.selector);
        vm.prank(SELLER);
        places.transferFrom(SELLER, address(0), 1);
        vm.expectRevert(Places.InvalidAddress.selector);
        vm.prank(SELLER);
        places.transferFrom(SELLER, address(places), 1);
        require(places.ownerOf(1) == SELLER && places.totalSupply() == 3000, "custody");
    }

    function test_tokenApprovalRevokeAndClearOnSelfTransfer() public {
        vm.recordLogs();
        vm.prank(SELLER);
        places.approve(OPERATOR, 1);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 1 && logs[0].topics[0] == keccak256("Approval(address,address,uint256)"), "approval");
        require(logs[0].topics[1] == _topic(SELLER) && logs[0].topics[2] == _topic(OPERATOR), "approval parties");
        require(logs[0].topics[3] == bytes32(uint256(1)) && places.getApproved(1) == OPERATOR, "approved token");
        vm.prank(SELLER);
        places.approve(address(0), 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(OPERATOR);
        places.transferFrom(SELLER, BUYER, 1);
        vm.prank(SELLER);
        places.approve(OPERATOR, 1);
        vm.prank(OPERATOR);
        places.transferFrom(SELLER, SELLER, 1);
        require(places.balanceOf(SELLER) == 1 && places.getApproved(1) == address(0), "self transfer");
    }

    function test_operatorApprovalAndRevocation() public {
        vm.expectRevert(Places.InvalidAddress.selector);
        vm.prank(SELLER);
        places.setApprovalForAll(SELLER, true);
        vm.expectRevert(Places.InvalidAddress.selector);
        vm.prank(SELLER);
        places.setApprovalForAll(address(0), true);
        vm.recordLogs();
        vm.prank(SELLER);
        places.setApprovalForAll(OPERATOR, true);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 1 && logs[0].topics[0] == keccak256("ApprovalForAll(address,address,bool)"), "event");
        require(logs[0].topics[1] == _topic(SELLER) && logs[0].topics[2] == _topic(OPERATOR), "operator");
        require(abi.decode(logs[0].data, (bool)) && places.isApprovedForAll(SELLER, OPERATOR), "flag");
        vm.prank(OPERATOR);
        places.approve(BUYER, 1);
        vm.prank(SELLER);
        places.setApprovalForAll(OPERATOR, false);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(OPERATOR);
        places.transferFrom(SELLER, BUYER, 1);
        vm.prank(BUYER);
        places.transferFrom(SELLER, BUYER, 1);
        require(!places.isApprovedForAll(SELLER, OPERATOR) && places.getApproved(1) == address(0), "revocation");
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(SELLER);
        places.transferFrom(BUYER, SELLER, 1);
    }

    function test_safeTransferForwardsDataAndOperatorAfterUpdatingState() public {
        RecordingReceiver receiver = new RecordingReceiver();
        vm.prank(SELLER);
        places.setApprovalForAll(OPERATOR, true);
        vm.prank(SELLER);
        places.approve(BUYER, 1);
        vm.prank(OPERATOR);
        places.safeTransferFrom(SELLER, address(receiver), 1, hex"010203ff");
        require(receiver.id() == 1 && receiver.previous() == SELLER && receiver.operator() == OPERATOR, "arguments");
        require(keccak256(receiver.payload()) == keccak256(hex"010203ff"), "payload");
        require(places.balanceOf(SELLER) == 0 && places.ownerOf(1) == address(receiver), "custody");
    }

    function test_shortSafeTransferForwardsEmptyBytes() public {
        RecordingReceiver receiver = new RecordingReceiver();
        vm.prank(SELLER);
        places.safeTransferFrom(SELLER, address(receiver), 1);
        require(receiver.id() == 1 && receiver.operator() == SELLER && receiver.payload().length == 0, "callback");
    }

    function test_unsafeRecipientRevertsOwnershipApprovalAndPayments() public {
        WrongReceiver bad = new WrongReceiver();
        vm.prank(SELLER);
        places.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 1 ether);
        vm.expectRevert(Places.UnsafeRecipient.selector);
        vm.prank(OPERATOR);
        places.safeTransferFrom{value: 1 ether}(SELLER, address(bad), 1, "test");
        vm.expectRevert();
        vm.prank(OPERATOR);
        places.safeTransferFrom(SELLER, address(this), 1);
        require(places.ownerOf(1) == SELLER && places.getApproved(1) == OPERATOR, "rollback");
        require(SELLER.balance == 0 && TREASURY.balance == 0 && address(places).balance == 0, "payment rollback");
        require(OPERATOR.balance == 1 ether, "payer rollback");
    }
}
