// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places, IERC721Receiver} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest} from "./Support.sol";

contract RejectEther {
    receive() external payable {
        revert("no ETH");
    }
}

contract ReentryProbe is IERC721Receiver {
    uint256 public attempts;

    receive() external payable {
        _tryTransfer();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        _tryTransfer();
        return IERC721Receiver.onERC721Received.selector;
    }

    function _tryTransfer() private {
        Places places = Places(msg.sender);
        require(places.ownerOf(1) == address(this), "effects pending");
        ++attempts;
        try places.transferFrom(address(this), places.boundKey(1), 1) {
            revert("nested transfer succeeded");
        } catch (bytes memory reason) {
            require(keccak256(reason) == keccak256(abi.encodeWithSelector(Places.ReentrantTransfer.selector)), "guard");
        }
    }
}

contract PaymentsTest is PlaceTest {
    Places private places;

    function setUp() public {
        places = new Places(TREASURY, ROOT);
        _claim(places, TREASURY);
        vm.prank(TREASURY);
        places.transferFrom(TREASURY, SELLER, 1);
        vm.prank(SELLER);
        places.setApprovalForAll(OPERATOR, true);
    }

    function _settle(uint256 price, uint256 tithe, uint256 variant) private {
        uint256 beforeTreasury = TREASURY.balance;
        uint256 beforeSeller = SELLER.balance;
        vm.deal(OPERATOR, price);
        vm.prank(OPERATOR);
        if (variant == 0) {
            places.transferFrom{value: price}(SELLER, BUYER, 1);
        } else if (variant == 1) {
            places.safeTransferFrom{value: price}(SELLER, BUYER, 1);
        } else {
            places.safeTransferFrom{value: price}(SELLER, BUYER, 1, "payment");
        }
        require(places.ownerOf(1) == BUYER, "transfer");
        require(TREASURY.balance - beforeTreasury == tithe, "tithe");
        require(SELLER.balance - beforeSeller == price - tithe, "previous owner");
        require(address(places).balance == 0 && OPERATOR.balance == 0 && BUYER.balance == 0, "leak");
        (address receiver, uint256 quote) = places.royaltyInfo(1, price);
        require(receiver == TREASURY && quote == tithe, "royalty mismatch");
    }

    function test_titheAndRoyaltyAcrossAllThreeTransfersAtRequiredBoundaries() public {
        uint256[7] memory prices = [uint256(0), 1, 49, 50, 99, 10_001, 1 ether];
        uint256[7] memory tithes = [uint256(0), 0, 0, 1, 1, 200, 0.02 ether];
        for (uint256 i; i < prices.length; ++i) {
            for (uint256 variant; variant < 3; ++variant) {
                _settle(prices[i], tithes[i], variant);
                vm.prank(BUYER);
                places.transferFrom(BUYER, SELLER, 1);
            }
        }
    }

    function testFuzz_paidTransfersConserveAllWei(uint128 price, uint8 variant) public {
        _settle(price, uint256(price) * 200 / 10_000, variant % 3);
    }

    function testFuzz_royaltyRoundsDownAcrossUint256(uint256 price) public view {
        (address receiver, uint256 quote) = places.royaltyInfo(3000, price);
        require(receiver == TREASURY, "payee");
        require(quote * 50 <= price && price - quote * 50 < 50, "rounding");
    }

    function test_maxPriceRoyalty() public view {
        (address receiver, uint256 quote) = places.royaltyInfo(1, type(uint256).max);
        require(receiver == TREASURY && quote == type(uint256).max / 50, "overflow");
    }

    function test_treasuryIsAlsoSellerOnInitialSale() public {
        Places fresh = new Places(TREASURY, ROOT);
        _claim(fresh, TREASURY);
        vm.prank(TREASURY);
        fresh.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 10_001);
        vm.prank(OPERATOR);
        fresh.transferFrom{value: 10_001}(TREASURY, BUYER, 1);
        require(TREASURY.balance == 10_001 && address(fresh).balance == 0, "combined proceeds");
    }

    function test_rejectingTreasuryOnlyBlocksNonzeroTithes() public {
        address reject = address(new RejectEther());
        Places fresh = new Places(reject, _leaf(SELLER));
        _claim(fresh, SELLER);
        vm.prank(SELLER);
        fresh.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 50);
        vm.expectRevert(abi.encodeWithSelector(Places.PaymentFailed.selector, reject));
        vm.prank(OPERATOR);
        fresh.transferFrom{value: 50}(SELLER, BUYER, 1);
        require(fresh.ownerOf(1) == SELLER && fresh.getApproved(1) == OPERATOR, "rollback");
        require(SELLER.balance == 0 && address(fresh).balance == 0 && OPERATOR.balance == 50, "funds");
        vm.prank(OPERATOR);
        fresh.safeTransferFrom{value: 49}(SELLER, BUYER, 1);
        require(SELLER.balance == 49 && reject.balance == 0, "rounded zero");
    }

    function test_rejectingSellerRollsBackTitheAndApprovalButCanTransferForFree() public {
        address reject = address(new RejectEther());
        vm.prank(SELLER);
        places.transferFrom(SELLER, reject, 1);
        vm.prank(reject);
        places.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 1 ether);
        vm.expectRevert(abi.encodeWithSelector(Places.PaymentFailed.selector, reject));
        vm.prank(OPERATOR);
        places.safeTransferFrom{value: 1 ether}(reject, BUYER, 1, "");
        require(places.ownerOf(1) == reject && places.getApproved(1) == OPERATOR, "rollback");
        require(TREASURY.balance == 0 && address(places).balance == 0 && OPERATOR.balance == 1 ether, "funds");
        vm.prank(OPERATOR);
        places.transferFrom(reject, BUYER, 1);
        require(places.ownerOf(1) == BUYER, "free transfer");
    }

    function test_treasuryAndReceiverCannotReenterAsNewOwner() public {
        ReentryProbe probe = new ReentryProbe();
        Places fresh = new Places(address(probe), _leaf(SELLER));
        _claim(fresh, SELLER);
        vm.prank(SELLER);
        fresh.approve(OPERATOR, 1);
        vm.deal(OPERATOR, 100);
        vm.prank(OPERATOR);
        fresh.safeTransferFrom{value: 100}(SELLER, address(probe), 1);
        require(probe.attempts() == 2 && fresh.ownerOf(1) == address(probe), "reentry");
        require(address(probe).balance == 2 && SELLER.balance == 98 && address(fresh).balance == 0, "proceeds");
        vm.prank(address(probe));
        fresh.transferFrom(address(probe), BUYER, 1);
        require(fresh.ownerOf(1) == BUYER, "guard stuck");
    }
}
