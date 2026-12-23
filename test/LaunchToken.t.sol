// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LaunchToken} from "../src/LaunchToken.sol";
import {PersonalSuperpositionToken} from "../src/PersonalSuperpositionToken.sol";
import {PlaceTest, Vm} from "./Support.sol";

contract LaunchTokenTest is PlaceTest {
    uint256 private constant SUPPLY = 1e27;
    LaunchToken private token;

    function setUp() public {
        token = new LaunchToken();
    }

    function test_factoryHoldsEntireSupplyAcrossProjectDeployment() public {
        vm.recordLogs();
        LaunchToken fresh = new LaunchToken();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 1 && logs[0].emitter == address(fresh), "expected single issuance");
        require(logs[0].topics[0] == keccak256("Transfer(address,address,uint256)"), "mint event");
        require(logs[0].topics[1] == bytes32(0) && logs[0].topics[2] == _topic(address(this)), "recipient");
        require(abi.decode(logs[0].data, (uint256)) == SUPPLY, "issued amount");
        PersonalSuperpositionToken places = new PersonalSuperpositionToken(TREASURY, ROOT);
        require(fresh.totalSupply() == SUPPLY && fresh.decimals() == 18, "policy");
        require(fresh.balanceOf(address(this)) == SUPPLY && fresh.balanceOf(address(places)) == 0, "allocation");
        _equal(fresh.name(), "Personal Superposition Token");
        _equal(fresh.symbol(), "P$T");
    }

    function test_transferZeroSelfAndFullSupply() public {
        require(token.transfer(BUYER, 0), "zero");
        require(token.transfer(address(this), SUPPLY), "self");
        require(token.transfer(BUYER, SUPPLY), "transfer");
        require(token.balanceOf(address(this)) == 0 && token.balanceOf(BUYER) == SUPPLY, "fee or loss");
        require(token.totalSupply() == SUPPLY, "supply changed");
        vm.expectRevert(LaunchToken.InsufficientBalance.selector);
        token.transfer(BUYER, 1);
    }

    function test_zeroDestinationAndZeroSpenderRevert() public {
        vm.expectRevert(LaunchToken.InvalidAddress.selector);
        token.transfer(address(0), 1);
        vm.expectRevert(LaunchToken.InvalidAddress.selector);
        token.approve(address(0), 1);
        require(token.balanceOf(address(this)) == SUPPLY, "lost balance");
    }

    function test_allowanceSpendingRevocationAndRollback() public {
        require(token.approve(OPERATOR, 40), "approval");
        vm.prank(OPERATOR);
        require(token.transferFrom(address(this), BUYER, 25), "delegated transfer");
        require(token.allowance(address(this), OPERATOR) == 15, "remaining allowance");
        vm.expectRevert(LaunchToken.InsufficientAllowance.selector);
        vm.prank(OPERATOR);
        token.transferFrom(address(this), BUYER, 16);
        vm.expectRevert(LaunchToken.InvalidAddress.selector);
        vm.prank(OPERATOR);
        token.transferFrom(address(this), address(0), 1);
        require(token.allowance(address(this), OPERATOR) == 15, "failed spend changed allowance");
        require(token.approve(OPERATOR, 0), "revoke");
        vm.expectRevert(LaunchToken.InsufficientAllowance.selector);
        vm.prank(OPERATOR);
        token.transferFrom(address(this), BUYER, 1);
        require(token.balanceOf(BUYER) == 25 && token.balanceOf(address(this)) == SUPPLY - 25, "balances");
    }

    function testFuzz_transfersConserveSupply(uint256 value) public {
        value %= SUPPLY + 1;
        require(token.approve(OPERATOR, type(uint256).max), "approve");
        vm.prank(OPERATOR);
        require(token.transferFrom(address(this), SELLER, value), "transferFrom");
        require(token.allowance(address(this), OPERATOR) == type(uint256).max, "unlimited allowance");
        require(token.balanceOf(SELLER) == value && token.balanceOf(address(this)) == SUPPLY - value, "balance");
        require(token.totalSupply() == SUPPLY, "supply");
    }

    function test_deployerCannotMintOrAdminister() public {
        (bool minted,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", BUYER, 1));
        (bool paused,) = address(token).call(abi.encodeWithSignature("pause()"));
        (bool owned,) = address(token).staticcall(abi.encodeWithSignature("owner()"));
        require(!minted && !paused && !owned && token.totalSupply() == SUPPLY, "unexpected authority");
    }
}
