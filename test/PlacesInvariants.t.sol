// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PersonalSuperpositionToken as Places} from "../src/PersonalSuperpositionToken.sol";
import {Tree, Vault, Refuser, Mute, Thief} from "./properties/Actors.sol";
import {Test} from "./properties/Test.sol";

/// @dev Drives the collection with valid and invalid calls and keeps an independent model of who owns
///      what, who may move it and how much ETH each account should have. A call whose success differs
///      from the written rules is recorded in `violation`, because a revert here would be discarded.
contract PlacesHandler is Test {
    uint256 public constant MEMBERS = 9;
    uint256 public constant ACTORS = 12;
    uint256 private constant THIEF = 4;

    Places public immutable places;
    address[] public actors; // The first MEMBERS are in the tree. Entry 0 is the treasury.
    string public violation;

    uint256 public claims;
    mapping(address => uint256) public claimOf;
    mapping(uint256 => address) public ownerOf;
    mapping(uint256 => address) public claimantOf;
    mapping(uint256 => address) public approvedOf;
    mapping(uint256 => bytes32) public contentOf;
    mapping(address => mapping(address => bool)) public operatorOf;
    mapping(address => uint256) public etherOf;
    uint256 public forced;

    // What the sequence reached, so the suite can show it is not vacuous.
    uint256 public refusedClaims;
    uint256 public transfers;
    uint256 public paidTransfers;
    uint256 public refusedTransfers;
    uint256 public delegatedTransfers;
    uint256 public rejectedPayments;
    uint256 public rejectedReceipts;

    constructor() {
        actors.push(actor("treasury actor"));
        actors.push(actor("member 1"));
        actors.push(address(new Vault()));
        actors.push(address(new Refuser()));
        actors.push(address(new Thief(actor("accomplice"))));
        actors.push(address(new Mute()));
        actors.push(actor("member 6"));
        actors.push(actor("member 7"));
        actors.push(actor("member 8"));
        actors.push(actor("outsider 1"));
        actors.push(actor("outsider 2"));
        actors.push(address(new Vault()));
        (bytes32 root,) = Tree.build(_members(), 0);
        places = new Places(actors[0], root);
    }

    function _members() private view returns (address[] memory list) {
        list = new address[](MEMBERS);
        for (uint256 i; i < MEMBERS; ++i) {
            list[i] = actors[i];
        }
    }

    function _expect(bool actual, bool expected, string memory what) private {
        if (actual != expected) violation = string.concat(what, expected ? ": refused" : ": allowed");
    }

    function claim(uint256 who, uint256 whose, uint256 tamper) external {
        who = bound(who, 0, ACTORS - 1);
        // Half of the calls carry the caller's own proof, the rest that of any member.
        whose = whose % 2 == 0 && who < MEMBERS ? who : bound(whose / 2, 0, MEMBERS - 1);
        (, bytes32[] memory proof) = Tree.build(_members(), whose);
        bool tampered = tamper % 8 == 0;
        if (tampered) proof[tamper / 8 % proof.length] ^= bytes32(uint256(1) << (tamper % 256));
        address caller = actors[who];
        bool expected = who == whose && !tampered && claimOf[caller] == 0;
        vm.prank(caller);
        (bool ok, bytes memory result) = address(places).call(abi.encodeCall(Places.claim, (proof)));
        _expect(ok, expected, "claim");
        if (!ok) {
            ++refusedClaims;
            return;
        }
        ++claims;
        if (abi.decode(result, (uint256)) != claims) violation = "claim: not the lowest unclaimed place";
        claimOf[caller] = claims;
        ownerOf[claims] = caller;
        claimantOf[claims] = caller;
        contentOf[claims] = places.contentHash(claims);
    }

    function approve(uint256 idSeed, uint256 who, uint256 to) external {
        uint256 id = bound(idSeed, 0, claims + 1);
        address caller = who % 3 != 0 && ownerOf[id] != address(0) ? ownerOf[id] : actors[who / 3 % ACTORS];
        address to_ = to % 8 == 0 ? address(0) : actors[to / 8 % ACTORS];
        bool expected = ownerOf[id] != address(0) && (caller == ownerOf[id] || operatorOf[ownerOf[id]][caller]);
        vm.prank(caller);
        (bool ok,) = address(places).call(abi.encodeCall(Places.approve, (to_, id)));
        _expect(ok, expected, "approve");
        if (ok) approvedOf[id] = to_;
    }

    function setOperator(uint256 who, uint256 operator, bool on) external {
        address caller = actors[who % ACTORS];
        address operator_ = actors[operator % ACTORS];
        if (caller == operator_) return;
        vm.prank(caller);
        (bool ok,) = address(places).call(abi.encodeCall(Places.setApprovalForAll, (operator_, on)));
        _expect(ok, true, "setApprovalForAll");
        if (ok) operatorOf[caller][operator_] = on;
    }

    /// @dev One sale or gift. `who` prefers the owner or the approved account, `to` a plausible buyer.
    function transfer(uint256 idSeed, uint256 who, uint256 to, uint256 price, uint256 variant, uint256 wrongFrom)
        public
    {
        uint256 id = idSeed % 16 == 0 ? bound(idSeed / 16, claims + 1, 3001) : bound(idSeed, 0, claims);
        address owner = ownerOf[id];
        address caller = actors[who / 4 % ACTORS];
        if (who % 4 == 0 && owner != address(0)) caller = owner;
        if (who % 4 == 1 && approvedOf[id] != address(0)) caller = approvedOf[id];
        address to_ = actors[to / 16 % ACTORS];
        if (to % 16 == 0) to_ = address(0);
        if (to % 16 == 1) to_ = address(places);
        // Dust around the 50 wei step, ordinary prices, and gifts.
        price = price % 3 == 0 ? 0 : price % 3 == 1 ? price / 3 % 152 : price / 3 % 1_000 ether;
        _transfer(id, owner, caller, to_, price, variant % 3, wrongFrom % 16 == 0);
    }

    function _transfer(uint256 id, address owner, address caller, address to, uint256 price, uint256 kind, bool wrong)
        private
    {
        bool allowed = owner != address(0) && !wrong
            && (caller == owner || approvedOf[id] == caller || operatorOf[owner][caller]) && to != address(0)
            && to != address(places);
        bool paid = price == 0 || owner != actors[3]; // The refuser takes no ETH.
        bool received = kind == 0 || to != actors[5]; // The mute contract takes no safe transfer.
        address from = wrong ? actor("nobody") : owner == address(0) ? address(places) : owner;

        etherOf[caller] += price;
        vm.deal(caller, etherOf[caller]);
        bytes memory data = kind == 0
            ? abi.encodeCall(Places.transferFrom, (from, to, id))
            : kind == 1
                ? abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", from, to, id)
                : abi.encodeWithSignature("safeTransferFrom(address,address,uint256,bytes)", from, to, id, hex"c0de");
        vm.prank(caller);
        (bool ok,) = address(places).call{value: price}(data);
        _expect(ok, allowed && paid && received, "transfer");
        if (!ok) {
            ++refusedTransfers;
            if (allowed && !paid) ++rejectedPayments;
            if (allowed && paid) ++rejectedReceipts;
            return;
        }
        ++transfers;
        if (price != 0) ++paidTransfers;
        if (caller != owner) ++delegatedTransfers;
        etherOf[caller] -= price;
        etherOf[actors[0]] += price * 200 / 10_000;
        etherOf[owner] += price - price * 200 / 10_000;
        ownerOf[id] = to;
        approvedOf[id] = address(0);
    }

    function sendEther(uint256 who, uint256 value) external {
        value = bound(value, 0, 1 ether);
        address caller = actors[who % ACTORS];
        etherOf[caller] += value;
        vm.deal(caller, etherOf[caller]);
        vm.prank(caller);
        (bool ok,) = address(places).call{value: value}("");
        _expect(ok, false, "plain ETH");
    }

    /// @dev ETH no contract can refuse, such as a block reward. It must never be paid out as a sale.
    function forceEther(uint256 value) external {
        value = bound(value, 1, 1 ether);
        forced += value;
        vm.deal(address(places), address(places).balance + value);
    }

    function thief() external view returns (Thief) {
        return Thief(payable(actors[THIEF]));
    }
}

/// @notice The collection holds places and passes ETH through, so both must balance after any sequence.
contract PlacesInvariantsTest is Test {
    struct FuzzSelector {
        address addr;
        bytes4[] selectors;
    }

    PlacesHandler private handler;
    Places private places;

    function setUp() public {
        handler = new PlacesHandler();
        places = handler.places();
    }

    function targetContracts() public view returns (address[] memory list) {
        list = new address[](1);
        list[0] = address(handler);
    }

    /// @dev Only the entry points that act. The getters of the model are not calls worth spending depth on.
    function targetSelectors() public view returns (FuzzSelector[] memory list) {
        list = new FuzzSelector[](1);
        list[0].addr = address(handler);
        list[0].selectors = new bytes4[](6);
        list[0].selectors[0] = PlacesHandler.claim.selector;
        list[0].selectors[1] = PlacesHandler.approve.selector;
        list[0].selectors[2] = PlacesHandler.setOperator.selector;
        list[0].selectors[3] = PlacesHandler.transfer.selector;
        list[0].selectors[4] = PlacesHandler.sendEther.selector;
        list[0].selectors[5] = PlacesHandler.forceEther.selector;
    }

    /// @notice Every call succeeded or failed as the rules say, whoever sent it.
    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 100
    function invariant_onlyAuthorisedCallsSucceed() public view {
        assertEq(handler.violation(), "", "authorisation");
        assertEq(handler.thief().successes(), 0, "a transfer started inside another");
    }

    /// @notice Each wei sent went to the treasury or the previous owner; the collection kept nothing.
    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 100
    function invariant_etherIsConserved() public view {
        assertEq(address(places).balance, handler.forced(), "the collection kept or spent ETH");
        for (uint256 i; i < handler.ACTORS(); ++i) {
            address account = handler.actors(i);
            assertEq(account.balance, handler.etherOf(account), "wrong proceeds");
        }
    }

    /// @notice 3000 places exist, each has one owner, and balances count exactly the places owned.
    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 100
    function invariant_ownershipMatchesBalances() public view {
        uint256 claims = handler.claims();
        assertEq(places.totalSupply(), 3000, "supply");
        assertEq(places.claimedCount(), claims, "claims");
        assertEq(places.balanceOf(address(places)), 3000 - claims, "inventory");
        uint256 held;
        for (uint256 i; i < handler.ACTORS(); ++i) {
            address account = handler.actors(i);
            uint256 owned;
            for (uint256 id = 1; id <= claims; ++id) {
                if (places.ownerOf(id) == account) ++owned;
            }
            assertEq(places.balanceOf(account), owned, "balance differs from places owned");
            held += owned;
        }
        assertEq(held, claims, "a claimed place left the known accounts");
        for (uint256 id = 1; id <= claims; ++id) {
            assertEq(places.ownerOf(id), handler.ownerOf(id), "owner");
            assertEq(places.getApproved(id), handler.approvedOf(id), "approval");
        }
        assertEq(places.ownerOf(claims + 1), address(places), "next place released early");
        assertEq(places.ownerOf(3000), address(places), "last place released early");
    }

    /// @notice One claim per account for ever, bound to its claimant for ever, with fixed content.
    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 100
    function invariant_claimsArePermanent() public view {
        uint256 claims = handler.claims();
        assertTrue(claims <= handler.MEMBERS(), "more claims than members");
        for (uint256 i; i < handler.ACTORS(); ++i) {
            address account = handler.actors(i);
            assertEq(places.claimedTokenId(account), handler.claimOf(account), "claim record");
            assertTrue(places.hasClaimed(account) == (handler.claimOf(account) != 0), "claim flag");
        }
        for (uint256 id = 1; id <= claims; ++id) {
            assertEq(places.boundKey(id), handler.claimantOf(id), "binding");
            assertEq(places.contentHash(id), handler.contentOf(id), "content changed after claim");
        }
        assertEq(places.boundKey(claims + 1), address(0), "bound before claim");
    }

    /// @notice Shows the handler reaches every outcome the invariants are about.
    function test_handlerReachesEveryOutcome() public {
        for (uint256 i; i < 1_500; ++i) {
            uint256 r = uint256(keccak256(abi.encode("walk", i)));
            uint256 a = uint256(keccak256(abi.encode(r, 1)));
            uint256 b = uint256(keccak256(abi.encode(r, 2)));
            uint256 c = uint256(keccak256(abi.encode(r, 3)));
            uint256 pick = r % 8;
            if (pick == 0) handler.claim(a, b, c);
            else if (pick == 1) handler.approve(a, b, c);
            else if (pick == 2) handler.setOperator(a, b, c % 2 == 0);
            else if (pick == 3) handler.sendEther(a, b);
            else if (pick == 4) handler.forceEther(a);
            else handler.transfer(a, b, c, r >> 8, r >> 16, r >> 24);
        }
        assertEq(handler.claims(), handler.MEMBERS(), "some members never claimed");
        assertTrue(handler.refusedClaims() > 0, "no refused claim");
        assertTrue(handler.paidTransfers() > 50, "few paid transfers");
        assertTrue(handler.transfers() > handler.paidTransfers(), "no free transfer");
        assertTrue(handler.delegatedTransfers() > 0, "no delegated transfer");
        assertTrue(handler.refusedTransfers() > 0, "no refused transfer");
        assertTrue(handler.rejectedPayments() > 0, "no refused payment");
        assertTrue(handler.rejectedReceipts() > 0, "no refused receipt");
        assertTrue(handler.thief().attempts() > 0, "no reentry attempt");
        invariant_onlyAuthorisedCallsSucceed();
        invariant_etherIsConserved();
        invariant_ownershipMatchesBalances();
        invariant_claimsArePermanent();
    }
}
