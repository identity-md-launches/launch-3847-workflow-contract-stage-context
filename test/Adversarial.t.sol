// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree, Vault, Mute} from "./properties/Actors.sol";
import {Test, VmProps} from "./properties/Test.sol";

/// @dev Runs one prepared call when it is paid or handed a place, and keeps what came back.
contract Reactor {
    Places public places;
    bytes public onPay;
    bytes public onPlace;
    bool public ran;
    bool public ok;
    bytes public result;

    function arm(Places places_, bytes calldata pay, bytes calldata place) external {
        (places, onPay, onPlace) = (places_, pay, place);
    }

    function _run(bytes memory data) private {
        if (data.length == 0) return;
        ran = true;
        (ok, result) = address(places).call(data);
    }

    receive() external payable {
        _run(onPay);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        _run(onPlace);
        return 0x150b7a02;
    }
}

/// @dev Refuses a place with a reason of its own.
contract Picky {
    error NotToday(uint256 id);

    function onERC721Received(address, address, uint256 id, bytes calldata) external pure returns (bytes4) {
        revert NotToday(id);
    }
}

/// @notice Orders of calls and counterparties the implementation has to survive.
contract AdversarialTest is Test {
    address private immutable TREASURY = actor("treasury actor");
    address private immutable ALICE = actor("alice");
    address private immutable BOB = actor("bob");
    address private immutable CAROL = actor("carol");

    function _collection(address treasury, address a, address b)
        private
        returns (Places places, bytes32[] memory proofA, bytes32[] memory proofB)
    {
        address[] memory members = new address[](2);
        (members[0], members[1]) = (a, b);
        bytes32 root;
        (root, proofA) = Tree.build(members, 0);
        (, proofB) = Tree.build(members, 1);
        places = new Places(treasury, root);
    }

    function _claim(Places places, address who, bytes32[] memory proof) private {
        vm.prank(who);
        places.claim(proof);
    }

    /// @dev A seller may claim its own place while it is being paid: both operations must settle.
    function test_claimDuringSettlementKeepsBothOperationsWhole() public {
        Reactor reactor = new Reactor();
        (Places places, bytes32[] memory proofA, bytes32[] memory proofR) =
            _collection(TREASURY, ALICE, address(reactor));
        _claim(places, ALICE, proofA);
        vm.prank(ALICE);
        places.transferFrom(ALICE, address(reactor), 1);
        reactor.arm(places, abi.encodeCall(Places.claim, (proofR)), "");
        vm.prank(address(reactor));
        places.approve(BOB, 1);
        vm.deal(BOB, 100);
        vm.prank(BOB);
        places.transferFrom{value: 100}(address(reactor), BOB, 1);
        assertTrue(reactor.ran() && reactor.ok(), "claim refused while selling");
        assertEq(places.ownerOf(1), BOB, "sold place");
        assertEq(places.ownerOf(2), address(reactor), "claimed place");
        assertEq(places.balanceOf(BOB) + places.balanceOf(address(reactor)), 2, "balances");
        assertEq(places.balanceOf(address(places)), 2998, "inventory");
        assertEq(address(reactor).balance, 98, "proceeds");
        assertEq(TREASURY.balance, 2, "tithe");
    }

    /// @dev Paid sellers cannot take the place back, through an approval either.
    function test_sellerCannotReapproveOrReclaimWhileBeingPaid() public {
        bytes[2] memory attacks =
            [abi.encodeCall(Places.approve, (address(0xBAD), 1)), abi.encodeCall(Places.claim, (new bytes32[](0)))];
        bytes4[2] memory reasons = [Places.Unauthorized.selector, Places.AlreadyClaimed.selector];
        for (uint256 i; i < attacks.length; ++i) {
            Reactor reactor = new Reactor();
            Places places = new Places(TREASURY, Tree.leaf(address(reactor)));
            _claim(places, address(reactor), new bytes32[](0));
            reactor.arm(places, attacks[i], "");
            vm.prank(address(reactor));
            places.approve(BOB, 1);
            vm.deal(BOB, 100);
            vm.prank(BOB);
            places.transferFrom{value: 100}(address(reactor), BOB, 1);
            assertTrue(reactor.ran(), "attack did not run");
            assertFalse(reactor.ok(), "attack succeeded");
            assertEq(reactor.result(), abi.encodeWithSelector(reasons[i]), "reason");
            assertEq(places.ownerOf(1), BOB, "owner");
            assertEq(places.getApproved(1), address(0), "approval");
        }
    }

    /// @dev The lock covers the collection, not one place: another place cannot move mid-sale either.
    function test_sellerCannotMoveAnotherPlaceWhileBeingPaid() public {
        Reactor reactor = new Reactor();
        (Places places, bytes32[] memory proofA, bytes32[] memory proofR) =
            _collection(TREASURY, ALICE, address(reactor));
        _claim(places, ALICE, proofA);
        _claim(places, address(reactor), proofR);
        vm.prank(ALICE);
        places.transferFrom(ALICE, address(reactor), 1);
        reactor.arm(places, abi.encodeCall(Places.transferFrom, (address(reactor), CAROL, 2)), "");
        vm.prank(address(reactor));
        places.approve(BOB, 1);
        vm.deal(BOB, 100);
        vm.prank(BOB);
        places.transferFrom{value: 100}(address(reactor), BOB, 1);
        assertTrue(reactor.ran() && !reactor.ok(), "nested transfer");
        assertEq(places.ownerOf(2), address(reactor), "second place moved");
        // And the lock is released afterwards.
        vm.prank(address(reactor));
        places.transferFrom(address(reactor), CAROL, 2);
        assertEq(places.ownerOf(2), CAROL, "lock stuck");
    }

    /// @dev A failed transfer must not leave the lock set.
    function test_lockIsReleasedAfterAFailedTransfer() public {
        Places places = new Places(TREASURY, Tree.leaf(ALICE));
        _claim(places, ALICE, new bytes32[](0));
        address picky = address(new Picky());
        vm.deal(ALICE, 1 ether);
        vm.expectRevert(abi.encodeWithSelector(Picky.NotToday.selector, 1)); // The receiver's own reason.
        vm.prank(ALICE);
        places.safeTransferFrom{value: 1 ether}(ALICE, picky, 1);
        assertEq(TREASURY.balance, 0, "tithe of a failed sale");
        vm.prank(ALICE);
        places.safeTransferFrom(ALICE, BOB, 1);
        assertEq(places.ownerOf(1), BOB, "owner");
    }

    /// @dev A contract without a receiver function can claim, and only a safe transfer refuses it.
    function test_contractWithoutReceiverCanClaimAndTakePlainTransfersOnly() public {
        address mute = address(new Mute());
        (Places places, bytes32[] memory proofM, bytes32[] memory proofA) = _collection(TREASURY, mute, ALICE);
        _claim(places, mute, proofM);
        _claim(places, ALICE, proofA);
        vm.prank(ALICE);
        (bool ok,) =
            address(places).call(abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", ALICE, mute, 2));
        assertFalse(ok, "safe transfer to a contract that cannot answer");
        vm.prank(ALICE);
        places.transferFrom(ALICE, mute, 2);
        assertEq(places.balanceOf(mute), 2, "plain transfer");
    }

    /// @dev Single approval lets an account move the place, not hand the right on.
    function test_approvedAccountCannotApproveAnotherNorMoveASecondPlace() public {
        (Places places, bytes32[] memory proofA, bytes32[] memory proofB) = _collection(TREASURY, ALICE, BOB);
        _claim(places, ALICE, proofA);
        _claim(places, BOB, proofB);
        vm.prank(BOB);
        places.transferFrom(BOB, ALICE, 2);
        vm.prank(ALICE);
        places.approve(CAROL, 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(CAROL);
        places.approve(BOB, 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(CAROL);
        places.transferFrom(ALICE, CAROL, 2);
        vm.prank(CAROL);
        places.transferFrom(ALICE, CAROL, 1);
        assertEq(places.ownerOf(1), CAROL, "approved place");
    }

    /// @dev An operator follows the account, not the place: it loses a sold place and gains later ones.
    function test_operatorRightsFollowTheHolder() public {
        (Places places, bytes32[] memory proofA, bytes32[] memory proofB) = _collection(TREASURY, ALICE, BOB);
        vm.prank(ALICE);
        places.setApprovalForAll(CAROL, true);
        _claim(places, ALICE, proofA);
        _claim(places, BOB, proofB);
        vm.prank(ALICE);
        places.transferFrom(ALICE, BOB, 1);
        vm.expectRevert(Places.Unauthorized.selector);
        vm.prank(CAROL);
        places.transferFrom(BOB, CAROL, 1);
        vm.prank(BOB);
        places.transferFrom(BOB, ALICE, 2);
        vm.prank(CAROL);
        places.transferFrom(ALICE, CAROL, 2);
        assertEq(places.ownerOf(2), CAROL, "operator over a later place");
    }

    /// @dev Neither the treasury nor the collection's own address has any right over inventory or places.
    function test_treasuryAndCollectionHaveNoTransferRights() public {
        Places places = new Places(TREASURY, Tree.leaf(ALICE));
        address[2] memory callers = [TREASURY, address(places)];
        _claim(places, ALICE, new bytes32[](0));
        for (uint256 i; i < callers.length; ++i) {
            vm.expectRevert(Places.Unauthorized.selector);
            vm.prank(callers[i]);
            places.transferFrom(ALICE, BOB, 1);
            vm.expectRevert(Places.UnclaimedPlace.selector);
            vm.prank(callers[i]);
            places.transferFrom(address(places), BOB, 2);
            vm.expectRevert(Places.UnclaimedPlace.selector);
            vm.prank(callers[i]);
            places.approve(BOB, 3000);
        }
    }

    function test_paidSelfTransferPaysTheTitheAndReturnsTheRest() public {
        Places places = new Places(TREASURY, Tree.leaf(ALICE));
        _claim(places, ALICE, new bytes32[](0));
        vm.deal(ALICE, 10_001);
        vm.prank(ALICE);
        places.transferFrom{value: 10_001}(ALICE, ALICE, 1);
        assertEq(ALICE.balance, 9_801, "remainder");
        assertEq(TREASURY.balance, 200, "tithe");
        assertEq(places.balanceOf(ALICE), 1, "balance");
    }

    /// @dev Only the wei sent with the transfer is divided; ETH forced in earlier is not swept out.
    function test_forcedEtherIsNotPartOfASale() public {
        Places places = new Places(TREASURY, Tree.leaf(ALICE));
        _claim(places, ALICE, new bytes32[](0));
        vm.deal(address(places), 5 ether);
        vm.deal(ALICE, 1 ether);
        vm.prank(ALICE);
        places.transferFrom{value: 1 ether}(ALICE, BOB, 1);
        assertEq(address(places).balance, 5 ether, "forced ETH");
        assertEq(TREASURY.balance, 0.02 ether, "tithe");
        assertEq(ALICE.balance, 0.98 ether, "proceeds");
    }

    /// @dev The treasury is paid before the seller, and the receiver is asked last.
    function test_paidSafeTransferOrderOfEvents() public {
        address treasury = address(new Vault());
        address seller = address(new Vault());
        address buyer = address(new Vault());
        Places places = new Places(treasury, Tree.leaf(seller));
        _claim(places, seller, new bytes32[](0));
        vm.deal(seller, 101);
        vm.recordLogs();
        vm.prank(seller);
        places.safeTransferFrom{value: 101}(seller, buyer, 1, hex"beef");
        VmProps.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 4, "events");
        assertEq(logs[0].emitter, address(places), "transfer");
        assertEq(logs[1].emitter, treasury, "treasury");
        assertEq(logs[1].data, abi.encode(address(places), uint256(2)), "tithe");
        assertEq(logs[2].emitter, seller, "seller");
        assertEq(logs[2].data, abi.encode(address(places), uint256(99)), "proceeds");
        assertEq(logs[3].emitter, buyer, "buyer");
        assertEq(logs[3].data, abi.encode(seller, seller, uint256(1), bytes(hex"beef")), "receipt");
    }

    /// @dev Random siblings, a member's proof and the root itself prove nothing for an unlisted caller.
    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_unlistedCallerNeverClaims(uint160 caller, bytes32[] memory proof, uint256 mix) public {
        (Places places, bytes32[] memory proofA,) = _collection(TREASURY, ALICE, BOB);
        address who = address(uint160(bound(caller, 0x10000, type(uint160).max)));
        if (who == ALICE || who == BOB) return;
        if (mix % 3 == 0) proof = proofA;
        if (mix % 3 == 1 && proof.length != 0) proof[proof.length - 1] = places.merkleRoot();
        vm.expectRevert(Places.InvalidProof.selector);
        vm.prank(who);
        places.claim(proof);
        assertEq(places.claimedCount(), 0, "claimed");
    }

    /// @dev A listed caller cannot stretch, shorten or reorder its proof.
    function test_listedCallerNeedsItsExactProof() public {
        address[] memory members = new address[](4);
        (members[0], members[1], members[2], members[3]) = (ALICE, BOB, CAROL, TREASURY);
        (bytes32 root, bytes32[] memory proof) = Tree.build(members, 0);
        Places places = new Places(TREASURY, root);
        bytes32[] memory short = new bytes32[](1);
        short[0] = proof[0];
        bytes32[] memory long = new bytes32[](3);
        (long[0], long[1]) = (proof[0], proof[1]);
        bytes32[] memory swapped = new bytes32[](2);
        (swapped[0], swapped[1]) = (proof[1], proof[0]);
        bytes32[][4] memory bad = [short, long, swapped, new bytes32[](0)];
        for (uint256 i; i < bad.length; ++i) {
            vm.expectRevert(Places.InvalidProof.selector);
            _claim(places, ALICE, bad[i]);
        }
        _claim(places, ALICE, proof);
        assertEq(places.ownerOf(1), ALICE, "exact proof");
    }
}
