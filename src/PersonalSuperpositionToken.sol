// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaceMetadata} from "./PlaceMetadata.sol";

interface IERC721Receiver {
    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata data)
        external
        returns (bytes4);
}

/// @notice An immutable ERC-721 collection. Claims release existing inventory in ID order.
contract PersonalSuperpositionToken is PlaceMetadata {
    string public constant name = "Personal Superposition Token";
    string public constant symbol = "PLACE";
    uint256 public constant totalSupply = 3_000;

    // Exactly 200 bps. Reducing the fraction first avoids overflow even at the largest sale price.
    uint256 private constant TITHE_DIVISOR = 10_000 / 200;

    address public immutable treasury;
    bytes32 public immutable merkleRoot;
    uint256 public claimedCount;

    /// @notice The place first claimed by the account, or zero. Transfers never change this.
    mapping(address account => uint256 tokenId) public claimedTokenId;
    /// @notice The original claimant, or zero before claim.
    mapping(uint256 tokenId => address claimant) public boundKey;

    mapping(address owner => uint256) private _balances;
    mapping(uint256 tokenId => address) private _owners;
    mapping(uint256 tokenId => address) private _approvals;
    mapping(address owner => mapping(address operator => bool)) public isApprovedForAll;
    bool private _transferring;

    event ConsecutiveTransfer(
        uint256 indexed fromTokenId, uint256 toTokenId, address indexed fromAddress, address indexed toAddress
    );
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);
    event Claimed(address indexed claimant, uint256 indexed tokenId);
    event MetadataUpdate(uint256 tokenId);
    event BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId);

    error InvalidAddress();
    error InvalidRoot();
    error InvalidTokenId();
    error InvalidProof();
    error AlreadyClaimed();
    error SoldOut();
    error UnclaimedPlace();
    error IncorrectOwner();
    error Unauthorized();
    error UnsafeRecipient();
    error PaymentFailed(address payee);
    error ReentrantTransfer();

    /// @dev Neither the ETH payees nor the receiver may start a second transfer mid-settlement.
    modifier nonReentrantTransfer() {
        if (_transferring) revert ReentrantTransfer();
        _transferring = true;
        _;
        _transferring = false;
    }

    constructor(address treasury_, bytes32 merkleRoot_) {
        if (treasury_ == address(0) || treasury_ == address(this)) revert InvalidAddress();
        if (merkleRoot_ == bytes32(0)) revert InvalidRoot();
        treasury = treasury_;
        merkleRoot = merkleRoot_;
        _balances[address(this)] = totalSupply;
        emit ConsecutiveTransfer(1, totalSupply, address(0), address(this));
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 // ERC-165
            || interfaceId == 0x80ac58cd // ERC-721
            || interfaceId == 0x5b5e139f // ERC-721 metadata
            || interfaceId == 0x2a55205a // ERC-2981
            || interfaceId == 0x49064906; // ERC-4906
    }

    function balanceOf(address owner) external view returns (uint256) {
        if (owner == address(0)) revert InvalidAddress();
        return _balances[owner];
    }

    function ownerOf(uint256 tokenId) public view returns (address) {
        _checkId(tokenId);
        // All valid IDs were issued at deployment. Only claimed IDs have individual entries.
        address holder = _owners[tokenId];
        return holder == address(0) ? address(this) : holder;
    }

    function hasClaimed(address account) public view returns (bool) {
        return claimedTokenId[account] != 0;
    }

    /// @notice Prove membership as the caller. Siblings are ordered from leaf to root.
    function claim(bytes32[] calldata proof) external returns (uint256 tokenId) {
        if (hasClaimed(msg.sender)) revert AlreadyClaimed();
        if (claimedCount == totalSupply) revert SoldOut();
        bytes32 node = keccak256(abi.encodePacked(msg.sender));
        for (uint256 i; i < proof.length; ++i) {
            bytes32 sibling = proof[i];
            node = node < sibling ? keccak256(abi.encode(node, sibling)) : keccak256(abi.encode(sibling, node));
        }
        if (node != merkleRoot) revert InvalidProof();

        tokenId = ++claimedCount;
        claimedTokenId[msg.sender] = tokenId;
        boundKey[tokenId] = msg.sender;
        _move(address(this), msg.sender, tokenId);
        emit Claimed(msg.sender, tokenId);
        emit MetadataUpdate(tokenId);
    }

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        _checkId(tokenId);
        return string.concat("data:application/json;base64,", _base64(_json(tokenId, boundKey[tokenId])));
    }

    function contentHash(uint256 tokenId) external view returns (bytes32) {
        _checkId(tokenId);
        return keccak256(_json(tokenId, boundKey[tokenId]));
    }

    /// @notice All places share one rate. A quote does not itself collect ETH.
    function royaltyInfo(uint256, uint256 salePrice) external view returns (address receiver, uint256 royaltyAmount) {
        return (treasury, salePrice / TITHE_DIVISOR);
    }

    function getApproved(uint256 tokenId) external view returns (address) {
        _checkId(tokenId);
        return _approvals[tokenId];
    }

    function approve(address approved, uint256 tokenId) external {
        address holder = _claimedOwner(tokenId);
        if (msg.sender != holder && !isApprovedForAll[holder][msg.sender]) revert Unauthorized();
        _approvals[tokenId] = approved;
        emit Approval(holder, approved, tokenId);
    }

    function setApprovalForAll(address operator, bool approved) external {
        if (operator == address(0) || operator == msg.sender) revert InvalidAddress();
        isApprovedForAll[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function transferFrom(address from, address to, uint256 tokenId) external payable {
        _transferFrom(from, to, tokenId, false, "");
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external payable {
        _transferFrom(from, to, tokenId, true, "");
    }

    function safeTransferFrom(address from, address to, uint256 tokenId, bytes calldata data) external payable {
        _transferFrom(from, to, tokenId, true, data);
    }

    function _transferFrom(address from, address to, uint256 tokenId, bool safe, bytes memory data)
        private
        nonReentrantTransfer
    {
        address holder = _claimedOwner(tokenId);
        if (holder != from) revert IncorrectOwner();
        if (msg.sender != holder && msg.sender != _approvals[tokenId] && !isApprovedForAll[holder][msg.sender]) {
            revert Unauthorized();
        }

        _move(holder, to, tokenId);
        if (msg.value != 0) {
            uint256 tithe = msg.value / TITHE_DIVISOR;
            if (tithe != 0) _pay(treasury, tithe);
            _pay(holder, msg.value - tithe);
        }
        if (safe && to.code.length != 0) {
            bytes4 result = IERC721Receiver(to).onERC721Received(msg.sender, holder, tokenId, data);
            if (result != IERC721Receiver.onERC721Received.selector) revert UnsafeRecipient();
        }
    }

    function _move(address from, address to, uint256 tokenId) private {
        if (to == address(0) || to == address(this)) revert InvalidAddress();
        delete _approvals[tokenId];
        _owners[tokenId] = to;
        --_balances[from];
        ++_balances[to];
        emit Transfer(from, to, tokenId);
    }

    function _pay(address payee, uint256 amount) private {
        (bool success,) = payable(payee).call{value: amount}("");
        if (!success) revert PaymentFailed(payee);
    }

    function _claimedOwner(uint256 tokenId) private view returns (address holder) {
        _checkId(tokenId);
        holder = _owners[tokenId];
        if (holder == address(0)) revert UnclaimedPlace();
    }

    function _checkId(uint256 tokenId) private pure {
        if (tokenId == 0 || tokenId > totalSupply) revert InvalidTokenId();
    }
}
