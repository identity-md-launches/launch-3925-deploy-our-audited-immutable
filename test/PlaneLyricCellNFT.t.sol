// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric, IERC721Errors} from "./LyricFixture.sol";

contract PlaneLyricCellNFTTest is LyricFixture {
    function testConfigurationAndEmptyChainConstructor() public view {
        assertEq(nft.name(), "Plane Sound Lyric Cells");
        assertEq(nft.symbol(), "PLNLYR");
        assertEq(address(nft.soundNFT()), SOUND);
        assertEq(treasury, 0x293a101C65A367263141E0F354f1c6fCD190CEf3);
        assertEq(nft.MAX_SUPPLY(), 10_000);
        assertEq(nft.MINT_FEE(), FEE);
        assertEq(nft.ROYALTY_BPS(), 200);
        assertEq(nft.FRAME_RATE(), 27);
        assertEq(nft.SAMPLE_RATE(), 54_000);
        assertLt(address(nft).code.length, 24_576);
    }

    function testStandaloneMintAndRoundTrip() public {
        Lyric.LyricCellInput memory p = input();
        bytes32 hash = nft.scaffoldHash(p);
        assertEq(hash, keccak256(abi.encode(p)));
        assertEq(mint(alice, 0, p), 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.totalSupply(), 1);
        assertEq(nft.creatorOf(1), alice);
        assertEq(nft.soundTokenIdOf(1), 0);
        assertTrue(nft.scaffoldClaimed(hash));
        assertEq(nft.scaffoldHashOf(1), hash);
        assertEq(abi.encode(nft.scaffold(1)), abi.encode(p));
        assertEq(nft.pendingWithdrawals(treasury), FEE);
        assertEq(nft.totalPendingWithdrawals(), FEE);
        assertEq(address(nft).balance, FEE);
    }

    function testStandaloneWorksWithoutDependencyCode() public {
        vm.etch(SOUND, hex"");
        mint(alice, 0, input());
        assertEq(nft.totalSupply(), 1);
    }

    function testLinkedMintAndSnapshotAfterParentTransfer() public {
        mint(alice, 1, input());
        assertEq(nft.soundTokenIdOf(1), 1);
        assertEq(nft.pendingWithdrawals(bob), FEE * 7000 / 10_000);
        assertEq(nft.pendingWithdrawals(composer), FEE * 1500 / 10_000);
        assertEq(nft.pendingWithdrawals(treasury), FEE * 1500 / 10_000);
        sound.set(1, alice, composer);
        mint(alice, 1, unique(2));
        assertEq(nft.pendingWithdrawals(bob), FEE * 7000 / 10_000);
        assertEq(nft.pendingWithdrawals(alice), FEE * 7000 / 10_000);
        assertEq(nft.pendingWithdrawals(composer), FEE * 3000 / 10_000);
        assertEq(nft.totalPendingWithdrawals(), 2 * FEE);
    }

    function testDuplicateCannotChangeMinterOrParent() public {
        Lyric.LyricCellInput memory p = input();
        mint(alice, 0, p);
        vm.expectRevert(Lyric.DuplicateScaffold.selector);
        mint(bob, 1, p);
        assertEq(nft.totalSupply(), 1);
        assertEq(nft.pendingWithdrawals(bob), 0);
        assertEq(address(nft).balance, FEE);
    }

    function testChangedScaffoldIsANewEdition() public {
        Lyric.LyricCellInput memory p = input();
        bytes32 initial = nft.scaffoldHash(p);
        mint(alice, 0, p);
        p.slices[0].voice = 1;
        assertNotEq(initial, nft.scaffoldHash(p));
        assertEq(mint(bob, 1, p), 2);
    }

    function testTransfersApprovalsAndMetadataStayFixed() public {
        mint(alice, 1, input());
        string memory uri = nft.tokenURI(1);
        vm.prank(composer);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, composer, 1));
        nft.transferFrom(alice, composer, 1);
        vm.prank(alice);
        nft.approve(bob, 1);
        assertEq(nft.getApproved(1), bob);
        vm.prank(bob);
        nft.transferFrom(alice, composer, 1);
        assertEq(nft.ownerOf(1), composer);
        assertEq(nft.balanceOf(alice), 0);
        assertEq(nft.balanceOf(composer), 1);
        assertEq(nft.getApproved(1), address(0));
        assertEq(nft.creatorOf(1), alice);
        assertEq(nft.tokenURI(1), uri);
        vm.prank(composer);
        nft.setApprovalForAll(bob, true);
        vm.prank(bob);
        nft.safeTransferFrom(composer, alice, 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.pendingWithdrawals(bob), FEE * 7000 / 10_000);
    }

    function testInterfaces() public view {
        assertTrue(nft.supportsInterface(0x01ffc9a7));
        assertTrue(nft.supportsInterface(0x80ac58cd));
        assertTrue(nft.supportsInterface(0x5b5e139f));
        assertTrue(nft.supportsInterface(0x2a55205a));
        assertTrue(nft.supportsInterface(0x49064906));
        assertFalse(nft.supportsInterface(0xffffffff));
        assertFalse(nft.supportsInterface(0x780e9d63));
    }

    function testFuzzRoyalty(uint256 salePrice) public {
        mint(alice, 0, input());
        (address receiver, uint256 amount) = nft.royaltyInfo(1, salePrice);
        assertEq(receiver, treasury);
        assertEq(amount, salePrice / 50);
        (receiver, amount) = nft.royaltyInfo(9000, salePrice);
        assertEq(receiver, treasury);
        assertEq(amount, salePrice / 50);
    }

    function testTreasuryRoyaltySurvivesBothNftTransfersAndDoesNotCreditMintLedger() public {
        mint(alice, 1, input());
        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);
        sound.set(1, alice, composer);
        (address receiver, uint256 amount) = nft.royaltyInfo(1, type(uint256).max);
        assertEq(receiver, treasury);
        assertEq(amount, type(uint256).max / 50);
        assertEq(nft.creatorOf(1), alice);
        assertEq(nft.pendingWithdrawals(treasury), 0.00075 ether);
        assertEq(nft.totalPendingWithdrawals(), FEE);
        assertEq(address(nft).balance, FEE);
    }

    function testMissingTokens() public {
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 1));
        nft.tokenURI(1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 0));
        nft.scaffold(0);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 1));
        nft.ownerOf(1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidOwner.selector, address(0)));
        nft.balanceOf(address(0));
    }

    function testDirectEtherAndAdminCallsFail() public {
        vm.deal(address(this), 1 ether);
        (bool sent,) = address(nft).call{value: 1 wei}("");
        assertFalse(sent);
        bytes4[7] memory selectors = [
            bytes4(keccak256("owner()")),
            bytes4(keccak256("pause()")),
            bytes4(keccak256("initialize()")),
            bytes4(keccak256("upgradeTo(address)")),
            bytes4(keccak256("setTreasury(address)")),
            bytes4(keccak256("burn(uint256)")),
            bytes4(keccak256("sweep()"))
        ];
        for (uint256 i; i < selectors.length; ++i) {
            (bool success,) = address(nft).call(abi.encodeWithSelector(selectors[i], alice));
            assertFalse(success);
        }
        assertEmpty();
    }
}
