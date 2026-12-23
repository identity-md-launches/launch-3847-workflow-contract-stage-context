// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LaunchToken} from "../src/LaunchToken.sol";
import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree, Vault, Refuser} from "./properties/Actors.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @notice The paid transfers look at the result of a low-level call. At the least gas that does not
///         revert they must still move the place, pay both parties and run the receiver callback. The
///         contract payees and receiver emit an event, so a payment skipped for want of gas would show.
contract PlacesWalletGasTest is WalletGas {
    address private seller;
    address private treasury;
    address private receiver;
    address private constant OPERATOR = address(0xB0B);
    Places private places;
    bytes32[] private proof;

    function setUp() public {
        seller = address(new Vault());
        treasury = address(new Vault());
        receiver = address(new Vault());
        address[] memory members = new address[](3);
        members[0] = seller;
        members[1] = actor("wallet 1");
        members[2] = actor("wallet 2");
        bytes32 root;
        (root, proof) = Tree.build(members, 0);
        places = new Places(treasury, root);
    }

    function _forSale() private {
        vm.prank(seller);
        places.claim(proof);
        vm.prank(seller);
        places.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 10 ether);
    }

    function test_claim() public {
        assertSameAtWalletGas(seller, address(places), abi.encodeCall(Places.claim, (proof)));
    }

    function test_paidTransferFrom() public {
        _forSale();
        bytes memory data = abi.encodeCall(Places.transferFrom, (seller, receiver, 1));
        assertSameAtWalletGas(OPERATOR, address(places), 1 ether, data);
        assertSameAtWalletGas(OPERATOR, address(places), 49, data); // The seller's payment only.
        assertSameAtWalletGas(OPERATOR, address(places), data);
    }

    function test_paidSafeTransferFrom() public {
        _forSale();
        bytes memory data = abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", seller, receiver, 1);
        assertSameAtWalletGas(OPERATOR, address(places), 1 ether, data);
        assertSameAtWalletGas(OPERATOR, address(places), data);
    }

    function test_paidSafeTransferFromWithData() public {
        _forSale();
        bytes memory data = abi.encodeWithSignature(
            "safeTransferFrom(address,address,uint256,bytes)", seller, receiver, 1, new bytes(1_000)
        );
        assertSameAtWalletGas(OPERATOR, address(places), 1 ether, data);
        assertSameAtWalletGas(OPERATOR, address(places), data);
    }

    /// @dev Whatever gas is sent, a paid transfer happens in full or not at all.
    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_paidTransferIsAllOrNothingAtAnyGas(uint256 gasLimit) public {
        _forSale();
        gasLimit = bound(gasLimit, 1, 200_000);
        bytes memory data = abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", seller, receiver, 1);
        vm.prank(OPERATOR);
        (bool ok,) = address(places).call{value: 1 ether, gas: gasLimit}(data);
        assertEq(places.ownerOf(1), ok ? receiver : seller, "owner");
        assertEq(treasury.balance, ok ? 0.02 ether : 0, "tithe");
        assertEq(seller.balance, ok ? 0.98 ether : 0, "proceeds");
        assertEq(OPERATOR.balance, ok ? 9 ether : 10 ether, "payer");
        assertEq(places.getApproved(1), ok ? address(0) : OPERATOR, "approval");
    }

    function test_refusedPaymentFailsHoweverMuchGasIsSent() public {
        address refuser = address(new Refuser());
        Places fresh = new Places(refuser, Tree.leaf(seller));
        vm.prank(seller);
        fresh.claim(new bytes32[](0));
        bytes memory data = abi.encodeCall(Places.transferFrom, (seller, receiver, 1));
        vm.deal(seller, 1 ether);
        vm.prank(seller);
        (bool ok, bytes memory reason) = address(fresh).call{value: 1 ether, gas: GAS_TO_SPARE}(data);
        assertFalse(ok, "sold without the tithe");
        assertEq(reason, abi.encodeWithSelector(Places.PaymentFailed.selector, refuser), "reason");
    }

    function test_launchTokenTransfer() public {
        LaunchToken token = new LaunchToken();
        assertSameAtWalletGas(address(this), address(token), abi.encodeCall(LaunchToken.transfer, (seller, 1 ether)));
    }
}
