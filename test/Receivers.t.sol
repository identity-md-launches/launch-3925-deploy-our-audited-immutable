// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric, IERC721Receiver, IERC721Errors} from "./LyricFixture.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract CallbackWallet is IERC721Receiver {
    Lyric public immutable nft;
    bool public rejectEther;
    uint8 public rejectNft;
    bytes public callbackData;
    uint256 public callbackValue;
    bool public attempted;
    bool public reentered;
    bytes public result;
    bool public completeStateObserved;
    address public forwardTo;

    constructor(Lyric target) {
        nft = target;
    }

    function configure(bool etherRejected, uint8 nftRejected, bytes memory data, uint256 value, address forward)
        external
    {
        rejectEther = etherRejected;
        rejectNft = nftRejected;
        callbackData = data;
        callbackValue = value;
        forwardTo = forward;
    }

    function buy(uint256 parent, Lyric.LyricCellInput calldata p) external payable returns (uint256) {
        return nft.mintLyricCell{value: msg.value}(parent, p);
    }

    function claim() external {
        nft.withdraw();
    }

    function _attempt() private {
        if (callbackData.length != 0) {
            attempted = true;
            (reentered, result) = address(nft).call{value: callbackValue}(callbackData);
        }
    }

    function onERC721Received(address, address, uint256 id, bytes calldata) external returns (bytes4) {
        require(msg.sender == address(nft), "unexpected NFT");
        if (rejectNft == 1) revert("NFT refused");
        if (rejectNft == 2) return bytes4(0);
        completeStateObserved = nft.ownerOf(id) == address(this) && nft.creatorOf(id) == address(this)
            && nft.scaffoldClaimed(nft.scaffoldHashOf(id)) && nft.totalSupply() == id
            && nft.totalPendingWithdrawals() == address(nft).balance && bytes(nft.tokenURI(id)).length > 0;
        _attempt();
        if (forwardTo != address(0)) nft.transferFrom(address(this), forwardTo, id);
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {
        require(!rejectEther, "ETH refused");
        require(nft.pendingWithdrawals(address(this)) == 0, "stale credit");
        _attempt();
    }
}

contract NonReceiver {}

contract ReceiversTest is LyricFixture {
    CallbackWallet internal wallet;

    function setUp() public override {
        super.setUp();
        wallet = new CallbackWallet(nft);
        vm.deal(address(this), 1 ether);
        vm.deal(address(wallet), 1 ether);
    }

    function testRevertReceiverRollsBackIdentitySupplyAndCredits() public {
        Lyric.LyricCellInput memory p = input();
        wallet.configure(false, 1, "", 0, address(0));
        vm.expectRevert(bytes("NFT refused"));
        wallet.buy{value: FEE}(1, p);
        assertEmpty();
        assertEq(nft.pendingWithdrawals(bob), 0);
        assertEq(nft.pendingWithdrawals(composer), 0);
        assertFalse(nft.scaffoldClaimed(nft.scaffoldHash(p)));
        assertEq(nft.creatorOf(1), address(0));
        assertEq(nft.scaffoldHashOf(1), bytes32(0));
        wallet.configure(false, 0, "", 0, address(0));
        assertEq(wallet.buy{value: FEE}(1, p), 1);
        assertTrue(wallet.completeStateObserved());
    }

    function testWrongSelectorAndMissingReceiverRevert() public {
        wallet.configure(false, 2, "", 0, address(0));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(wallet)));
        wallet.buy{value: FEE}(0, input());
        NonReceiver other = new NonReceiver();
        vm.deal(address(other), FEE);
        vm.prank(address(other));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(other)));
        nft.mintLyricCell{value: FEE}(0, input());
        assertEmpty();
    }

    function testNftHookCannotReenterMintOrWithdraw() public {
        wallet.configure(false, 0, abi.encodeCall(nft.mintLyricCell, (0, unique(2))), FEE, address(0));
        wallet.buy{value: FEE}(0, input());
        assertTrue(wallet.attempted());
        assertFalse(wallet.reentered());
        assertEq(wallet.result(), abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector));
        assertTrue(wallet.completeStateObserved());
        assertEq(nft.totalSupply(), 1);
        sound.set(1, address(wallet), composer);
        wallet.configure(false, 0, abi.encodeCall(nft.withdraw, ()), 0, address(0));
        wallet.buy{value: FEE}(1, unique(3));
        assertFalse(wallet.reentered());
        assertEq(nft.pendingWithdrawals(address(wallet)), FEE * 7000 / 10_000);
    }

    function testEthHookCannotReenterWithdrawOrMint() public {
        sound.set(1, address(wallet), composer);
        mint(alice, 1, input());
        wallet.configure(false, 0, abi.encodeCall(nft.withdraw, ()), 0, address(0));
        uint256 beforeBalance = address(wallet).balance;
        wallet.claim();
        assertTrue(wallet.attempted());
        assertFalse(wallet.reentered());
        assertEq(address(wallet).balance, beforeBalance + FEE * 7000 / 10_000);
        assertEq(nft.pendingWithdrawals(address(wallet)), 0);
        mint(alice, 1, unique(2));
        wallet.configure(false, 0, abi.encodeCall(nft.mintLyricCell, (0, unique(3))), FEE, address(0));
        wallet.claim();
        assertFalse(wallet.reentered());
        assertEq(nft.totalSupply(), 2);
    }

    function testRevertingPayeeOnlyBlocksItsOwnWithdrawal() public {
        sound.set(1, address(wallet), composer);
        mint(alice, 1, input());
        wallet.configure(true, 0, "", 0, address(0));
        vm.expectRevert(Lyric.WithdrawalFailed.selector);
        wallet.claim();
        assertEq(nft.pendingWithdrawals(address(wallet)), FEE * 7000 / 10_000);
        assertEq(nft.totalPendingWithdrawals(), FEE);
        vm.prank(composer);
        nft.withdraw();
        vm.prank(treasury);
        nft.withdraw();
        assertEq(address(nft).balance, FEE * 7000 / 10_000);
        wallet.configure(false, 0, "", 0, address(0));
        wallet.claim();
        assertEq(address(nft).balance, 0);
    }

    function testReceiverCanTransferAfterCompleteMintState() public {
        wallet.configure(false, 0, "", 0, bob);
        wallet.buy{value: FEE}(1, input());
        assertTrue(wallet.completeStateObserved());
        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.creatorOf(1), address(wallet));
        (address receiver,) = nft.royaltyInfo(1, 100);
        assertEq(receiver, treasury);
    }

    function testSafeTransferRejectionPreservesOwnerApprovalAndMetadata() public {
        mint(alice, 0, input());
        wallet.configure(false, 1, "", 0, address(0));
        vm.prank(alice);
        nft.approve(bob, 1);
        string memory uri = nft.tokenURI(1);
        vm.prank(bob);
        vm.expectRevert(bytes("NFT refused"));
        nft.safeTransferFrom(alice, address(wallet), 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.getApproved(1), bob);
        assertEq(nft.tokenURI(1), uri);
    }
}
