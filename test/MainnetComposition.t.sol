// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {PlaneLyricCellNFT as Lyric} from "../src/PlaneLyricCellNFT.sol";
import {MainnetFixture} from "./MainnetIntegration.t.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @dev This test contract buys the first lyric as the current holder of the real sound NFT.
contract MainnetCompositionTest is MainnetFixture, WalletGas, IERC721Receiver {
    uint256 private constant HOLDER_FEE = 0.0035 ether;
    uint256 private constant CREATOR_FEE = 0.00075 ether;
    uint256 private parent;
    bool private rejectDelivery;
    bool private rejectPayment;

    error RejectedAfterHandoff();
    event PaymentReceived(uint256 amount, uint256 remainingLiability);

    function onERC721Received(address operator, address from, uint256 id, bytes calldata) external returns (bytes4) {
        assertEq(msg.sender, address(nft));
        assertEq(operator, address(this));
        assertEq(from, address(0));
        assertEq(nft.ownerOf(id), address(this));
        assertEq(nft.soundTokenIdOf(id), parent);
        assertEq(nft.pendingWithdrawals(address(this)), HOLDER_FEE);
        assertEq(nft.pendingWithdrawals(writer), CREATOR_FEE);
        assertEq(nft.pendingWithdrawals(TREASURY), CREATOR_FEE);
        assertEq(nft.totalPendingWithdrawals(), FEE);

        live.transferFrom(address(this), holder, parent);
        if (rejectDelivery) revert RejectedAfterHandoff();
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {
        require(msg.sender == address(nft) && !rejectPayment, "payment refused");
        assertEq(nft.pendingWithdrawals(address(this)), 0);
        assertEq(nft.totalPendingWithdrawals() + initialNftBalance, address(nft).balance);
        emit PaymentReceived(msg.value, nft.totalPendingWithdrawals());
    }

    function _takeParent() private {
        parent = _mintSound();
        vm.prank(writer);
        live.transferFrom(writer, address(this), parent);
    }

    function testForkRejectedHandoffRevertsBothNFTsAndRetrySnapshotsOriginalHolder() public {
        _takeParent();
        Lyric.LyricCellInput memory p = _scaffold("Handoff");
        bytes32 hash = keccak256(abi.encode(p));
        uint256 before = address(this).balance;
        rejectDelivery = true;
        vm.expectRevert(RejectedAfterHandoff.selector);
        nft.mintLyricCell{value: FEE}(parent, p);
        assertEq(live.ownerOf(parent), address(this));
        assertEq(address(this).balance, before);
        assertEq(address(nft).balance, initialNftBalance);
        assertEq(nft.totalSupply(), 0);
        assertFalse(nft.scaffoldClaimed(hash));
        assertEq(nft.soundTokenIdOf(1), 0);
        assertEq(nft.totalPendingWithdrawals(), 0);
        assertEq(nft.pendingWithdrawals(address(this)), 0);
        assertEq(nft.pendingWithdrawals(writer), 0);
        assertEq(nft.pendingWithdrawals(TREASURY), 0);

        rejectDelivery = false;
        assertEq(nft.mintLyricCell{value: FEE}(parent, p), 1);
        assertEq(nft.scaffoldHashOf(1), hash);
        assertEq(live.ownerOf(parent), holder);
        assertEq(live.creatorOf(parent), writer);
        assertEq(nft.pendingWithdrawals(holder), 0);
        assertEq(address(this).balance, before - FEE);
        string memory uri = nft.tokenURI(1);

        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(parent, _scaffold("After handoff"));
        assertEq(nft.pendingWithdrawals(address(this)), HOLDER_FEE);
        assertEq(nft.pendingWithdrawals(holder), HOLDER_FEE);
        assertEq(nft.pendingWithdrawals(writer), 2 * CREATOR_FEE);
        assertEq(nft.pendingWithdrawals(TREASURY), 2 * CREATOR_FEE);
        assertEq(nft.totalPendingWithdrawals(), 2 * FEE);
        assertEq(nft.tokenURI(1), uri);

        rejectPayment = true;
        vm.expectRevert(Lyric.WithdrawalFailed.selector);
        nft.withdraw();
        assertEq(nft.pendingWithdrawals(address(this)), HOLDER_FEE);
        assertEq(nft.totalPendingWithdrawals(), 2 * FEE);
        vm.prank(holder);
        nft.withdraw();
        rejectPayment = false;
        nft.withdraw();
        assertEq(address(this).balance, before - FEE + HOLDER_FEE);
        assertEq(nft.totalPendingWithdrawals(), 4 * CREATOR_FEE);
        assertEq(address(nft).balance, initialNftBalance + 4 * CREATOR_FEE);
    }

    function testForkWalletGasIncludesParentLookupsHandoffAndWithdrawalCallback() public {
        _takeParent();
        Lyric.LyricCellInput memory p = _scaffold("One transaction");
        assertSameAtWalletGas(address(this), address(nft), FEE, abi.encodeCall(nft.mintLyricCell, (parent, p)));
        assertEq(live.ownerOf(parent), address(this));
        assertEq(nft.totalSupply(), 0);

        vm.expectCall(SOUND, abi.encodeCall(live.ownerOf, (parent)), 1);
        vm.expectCall(SOUND, abi.encodeCall(live.creatorOf, (parent)), 1);
        nft.mintLyricCell{value: FEE}(parent, p);
        assertSameAtWalletGas(address(this), address(nft), abi.encodeCall(nft.withdraw, ()));
        uint256 before = address(this).balance;
        nft.withdraw();
        assertEq(address(this).balance, before + HOLDER_FEE);
        assertEq(nft.totalPendingWithdrawals(), FEE - HOLDER_FEE);
    }

    function testForkMissingParentCanBeRetriedOnceItExistsButNotReissuedStandalone() public {
        Lyric.LyricCellInput memory p = _scaffold("Future parent");
        uint256 next = live.totalSupply() + 1;
        bytes32 hash = keccak256(abi.encode(p));
        uint256 before = minter.balance;
        vm.prank(minter);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, next));
        nft.mintLyricCell{value: FEE}(next, p);
        assertFalse(nft.scaffoldClaimed(hash));
        assertEq(minter.balance, before);

        assertEq(_mintSound(), next);
        vm.prank(minter);
        assertEq(nft.mintLyricCell{value: FEE}(next, p), 1);
        vm.prank(writer);
        vm.expectRevert(Lyric.DuplicateScaffold.selector);
        nft.mintLyricCell{value: FEE}(0, p);
        assertTrue(nft.scaffoldClaimed(hash));
        assertEq(nft.creatorOf(1), minter);
        assertEq(nft.soundTokenIdOf(1), next);
        assertEq(nft.pendingWithdrawals(writer), HOLDER_FEE + CREATOR_FEE);
        assertEq(nft.pendingWithdrawals(TREASURY), CREATOR_FEE);
        assertEq(address(nft).balance, initialNftBalance + FEE);
    }
}
