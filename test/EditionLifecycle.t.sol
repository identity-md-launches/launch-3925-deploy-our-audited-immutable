// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {StandaloneFixture, Lyric, IERC721Receiver, IERC721Errors} from "./LyricFixture.sol";
import {WalletGas} from "./properties/WalletGas.sol";

contract EditionLifecycleTest is StandaloneFixture, WalletGas, IERC721Receiver {
    bool private rejectAfterForward;
    event Delivered(uint256 indexed id, bytes payload);
    error DeliveryRejected(bytes payload);

    function testWalletGasMaximumStandaloneAndAccumulatedWithdrawal() public {
        uint256 before = treasury.balance;
        mint(alice, 0, input());
        Lyric.LyricCellInput memory p = maximum();
        assertSameAtWalletGas(bob, address(nft), FEE, abi.encodeCall(nft.mintLyricCell, (0, p)));
        assertEq(mint(bob, 0, p), 2);
        assertSameAtWalletGas(treasury, address(nft), abi.encodeCall(nft.withdraw, ()));
        assertEq(treasury.balance, before);
        assertEq(nft.pendingWithdrawals(treasury), 2 * FEE);
        vm.prank(treasury);
        nft.withdraw();
        assertEq(treasury.balance, before + 2 * FEE);
        assertEq(nft.totalPendingWithdrawals(), 0);
        assertEq(address(nft).balance, 0);
    }

    function onERC721Received(address operator, address from, uint256 id, bytes calldata data)
        external
        returns (bytes4)
    {
        assertEq(msg.sender, address(nft));
        assertEq(operator, bob);
        assertEq(from, alice);
        assertEq(nft.ownerOf(id), address(this));
        assertEq(nft.getApproved(id), address(0));
        nft.transferFrom(address(this), composer, id);
        if (rejectAfterForward) revert DeliveryRejected(data);
        emit Delivered(id, data);
        return IERC721Receiver.onERC721Received.selector;
    }

    function testWalletGasBothSafeTransferOverloadsDeliverAndForward() public {
        mint(alice, 0, input());
        vm.prank(alice);
        nft.approve(bob, 1);
        bytes memory payload = abi.encode(nft.scaffoldHashOf(1), hex"00ff");
        assertSameAtWalletGas(
            bob,
            address(nft),
            abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", alice, address(this), 1)
        );
        assertSameAtWalletGas(
            bob,
            address(nft),
            abi.encodeWithSignature("safeTransferFrom(address,address,uint256,bytes)", alice, address(this), 1, payload)
        );

        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.getApproved(1), bob);
        vm.expectEmit(true, false, false, true, address(this));
        emit Delivered(1, payload);
        vm.prank(bob);
        nft.safeTransferFrom(alice, address(this), 1, payload);
        assertEq(nft.ownerOf(1), composer);
        assertEq(nft.creatorOf(1), alice);
        assertEq(nft.getApproved(1), address(0));
        assertEq(nft.pendingWithdrawals(treasury), FEE);
        assertEq(address(nft).balance, FEE);
    }

    function testFuzzLateRejectionRestoresApprovalAndAllowsRetry(bytes calldata payload) public {
        mint(alice, 0, input());
        vm.prank(alice);
        nft.approve(bob, 1);
        rejectAfterForward = true;
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(DeliveryRejected.selector, payload));
        nft.safeTransferFrom(alice, address(this), 1, payload);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.balanceOf(composer), 0);
        assertEq(nft.balanceOf(address(this)), 0);
        assertEq(nft.getApproved(1), bob);

        rejectAfterForward = false;
        vm.prank(bob);
        nft.safeTransferFrom(alice, address(this), 1, payload);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, bob, 1));
        nft.transferFrom(composer, bob, 1);
        assertEq(nft.ownerOf(1), composer);
        assertEq(nft.totalPendingWithdrawals(), FEE);
    }

    function testOperatorRevocationAndSelfTransferClearIndependentPermissions() public {
        mint(alice, 0, input());
        vm.prank(alice);
        nft.setApprovalForAll(bob, true);
        vm.prank(bob);
        nft.approve(composer, 1);
        vm.prank(alice);
        nft.setApprovalForAll(bob, false);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, bob, 1));
        nft.transferFrom(alice, bob, 1);
        assertEq(nft.getApproved(1), composer);
        vm.prank(composer);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidApprover.selector, composer));
        nft.approve(bob, 1);
        vm.prank(composer);
        nft.transferFrom(alice, alice, 1);
        assertEq(nft.getApproved(1), address(0));
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.totalSupply(), 1);
        assertEq(nft.pendingWithdrawals(treasury), FEE);
    }

    function testOneWeiFeeErrorsDoNotReserveAnEditionOrChangeExistingDebt() public {
        mint(alice, 0, input());
        Lyric.LyricCellInput memory p = unique(2);
        bytes32 hash = keccak256(abi.encode(p));
        uint256 before = bob.balance;
        uint256[4] memory fees = [uint256(0), 1, FEE - 1, FEE + 1];
        vm.expectCall(SOUND, bytes(""), 0);
        for (uint256 i; i < fees.length; ++i) {
            vm.prank(bob);
            vm.expectRevert(Lyric.IncorrectFee.selector);
            nft.mintLyricCell{value: fees[i]}(0, p);
            assertEq(bob.balance, before);
            assertEq(address(nft).balance, FEE);
            assertEq(nft.pendingWithdrawals(treasury), FEE);
            assertEq(nft.totalSupply(), 1);
            assertFalse(nft.scaffoldClaimed(hash));
        }
        assertEq(mint(bob, 0, p), 2);
        assertEq(nft.scaffoldHashOf(2), hash);
        assertEq(nft.totalPendingWithdrawals(), 2 * FEE);
    }

    function testFuzzUnsafeLyricByteReportsSliceAndAllowsCorrection(uint8 slice, uint8 position, uint8 invalid) public {
        Lyric.LyricCellInput memory p = maximum();
        uint256 index = slice % 8;
        uint256 at = bound(position, 0, 95);
        bytes memory forbidden = hex"001f22273c3e5c7f80ff";
        bytes memory line = bytes(p.slices[index].lyricLine);
        line[at] = forbidden[invalid % forbidden.length];
        bytes memory reason = abi.encodeWithSelector(Lyric.InvalidSlice.selector, index);
        vm.expectRevert(reason);
        nft.scaffoldHash(p);
        vm.expectRevert(reason);
        mint(alice, 0, p);
        assertEmpty();
        line[at] = "%";
        assertEq(mint(bob, 0, p), 1);
        assertEq(nft.scaffoldHashOf(1), keccak256(abi.encode(maximum())));
    }

    function testRoyaltyStepsNeverCollectTransferTax() public {
        mint(alice, 0, input());
        uint256[7] memory prices = [uint256(0), 1, 49, 50, 51, 10_000, type(uint256).max];
        uint256 before = treasury.balance;
        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);
        for (uint256 i; i < prices.length; ++i) {
            _checkRoyalty(1, prices[i]);
        }
        assertEq(treasury.balance, before);
        assertEq(nft.pendingWithdrawals(treasury), FEE);
        assertEq(nft.totalPendingWithdrawals(), FEE);
        assertEq(address(nft).balance, FEE);
    }

    function testFuzzRoyaltyMatchesFullPrecisionBasisPoints(uint256 id, uint256 price) public view {
        _checkRoyalty(id, price);
    }

    function _checkRoyalty(uint256 id, uint256 price) private view {
        (address receiver, uint256 amount) = nft.royaltyInfo(id, price);
        assertEq(receiver, 0x293a101C65A367263141E0F354f1c6fCD190CEf3);
        assertEq(amount, Math.mulDiv(price, 200, 10_000));
    }
}
