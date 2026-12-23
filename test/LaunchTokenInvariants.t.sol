// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LaunchToken} from "../src/LaunchToken.sol";
import {Test} from "./properties/Test.sol";

/// @dev Random ERC-20 calls by five accounts, compared with an independent model of the ledger.
contract LaunchTokenHandler is Test {
    uint256 public constant ACTORS = 5;
    LaunchToken public immutable token;
    address[] public actors;
    string public violation;
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    uint256 public moved;
    uint256 public refused;

    constructor() {
        token = new LaunchToken();
        actors.push(address(this));
        actors.push(actor("holder 1"));
        actors.push(actor("holder 2"));
        actors.push(actor("holder 3"));
        actors.push(actor("holder 4"));
        balances[address(this)] = 1e27;
    }

    /// @dev Mostly within `limit`, with the two values around it and the largest one pinned.
    function _amount(uint256 seed, uint256 limit) private pure returns (uint256) {
        if (seed % 8 == 0) return limit;
        if (seed % 8 == 1) return limit == type(uint256).max ? limit : limit + 1;
        if (seed % 8 == 2) return type(uint256).max;
        return bound(seed / 8, 0, limit);
    }

    function _settle(bool ok, bool expected, address from, address to, uint256 value) private {
        if (ok != expected) violation = expected ? "valid transfer refused" : "invalid transfer allowed";
        if (!ok) {
            ++refused;
            return;
        }
        ++moved;
        balances[from] -= value;
        balances[to] += value;
    }

    function transfer(uint256 who, uint256 to, uint256 value) external {
        address from = actors[who % ACTORS];
        address to_ = to % 16 == 0 ? address(0) : actors[to / 16 % ACTORS];
        value = _amount(value, balances[from]);
        vm.prank(from);
        (bool ok,) = address(token).call(abi.encodeCall(LaunchToken.transfer, (to_, value)));
        _settle(ok, to_ != address(0) && value <= balances[from], from, to_, value);
    }

    function approve(uint256 who, uint256 spender, uint256 value) external {
        address from = actors[who % ACTORS];
        address spender_ = actors[spender % ACTORS];
        value = _amount(value, balances[from]);
        vm.prank(from);
        token.approve(spender_, value);
        allowances[from][spender_] = value;
    }

    function transferFrom(uint256 who, uint256 owner, uint256 to, uint256 value) external {
        address spender = actors[who % ACTORS];
        address from = actors[owner % ACTORS];
        address to_ = to % 16 == 0 ? address(0) : actors[to / 16 % ACTORS];
        uint256 allowed = allowances[from][spender];
        value = _amount(value, allowed < balances[from] ? allowed : balances[from]);
        bool expected = to_ != address(0) && value <= balances[from] && value <= allowed;
        vm.prank(spender);
        (bool ok,) = address(token).call(abi.encodeCall(LaunchToken.transferFrom, (from, to_, value)));
        _settle(ok, expected, from, to_, value);
        if (ok && allowed != type(uint256).max) allowances[from][spender] = allowed - value;
    }
}

contract LaunchTokenInvariantsTest is Test {
    struct FuzzSelector {
        address addr;
        bytes4[] selectors;
    }

    LaunchTokenHandler private handler;
    LaunchToken private token;

    function setUp() public {
        handler = new LaunchTokenHandler();
        token = handler.token();
    }

    function targetContracts() public view returns (address[] memory list) {
        list = new address[](1);
        list[0] = address(handler);
    }

    function targetSelectors() public view returns (FuzzSelector[] memory list) {
        list = new FuzzSelector[](1);
        list[0].addr = address(handler);
        list[0].selectors = new bytes4[](3);
        list[0].selectors[0] = LaunchTokenHandler.transfer.selector;
        list[0].selectors[1] = LaunchTokenHandler.approve.selector;
        list[0].selectors[2] = LaunchTokenHandler.transferFrom.selector;
    }

    /// @notice The fixed supply is always the sum of the balances, and every balance and allowance is
    ///         what the accepted calls made it.
    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 100
    function invariant_ledgerMatchesFixedSupply() public view {
        assertEq(handler.violation(), "", "authorisation");
        assertEq(token.totalSupply(), 1e27, "supply changed");
        uint256 sum;
        for (uint256 i; i < handler.ACTORS(); ++i) {
            address account = handler.actors(i);
            assertEq(token.balanceOf(account), handler.balances(account), "balance");
            sum += token.balanceOf(account);
            for (uint256 j; j < handler.ACTORS(); ++j) {
                address spender = handler.actors(j);
                assertEq(token.allowance(account, spender), handler.allowances(account, spender), "allowance");
            }
        }
        assertEq(sum, 1e27, "balances do not add up to the supply");
    }

    function test_handlerMovesAndRefuses() public {
        for (uint256 i; i < 300; ++i) {
            uint256 r = uint256(keccak256(abi.encode("ledger", i)));
            if (i % 3 == 0) handler.transfer(r, r >> 8, r >> 16);
            if (i % 3 == 1) handler.approve(r, r >> 8, r >> 16);
            if (i % 3 == 2) handler.transferFrom(r, r >> 8, r >> 16, r >> 24);
        }
        assertTrue(handler.moved() > 30, "too few transfers");
        assertTrue(handler.refused() > 30, "too few refusals");
        invariant_ledgerMatchesFixedSupply();
    }
}
