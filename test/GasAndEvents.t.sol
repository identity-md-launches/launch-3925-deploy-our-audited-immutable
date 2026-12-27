// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";

contract GasAndEventsTest is LyricFixture {
    event PaymentCredited(address indexed payee, uint256 amount);
    event LyricCellMinted(
        uint256 indexed tokenId, address indexed creator, bytes32 indexed scaffoldHash, uint256 soundTokenId
    );
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Withdrawn(address indexed payee, uint256 amount);

    function testMintAndWithdrawalEvents() public {
        Lyric.LyricCellInput memory p = input();
        bytes32 hash = nft.scaffoldHash(p);
        vm.expectEmit(true, false, false, true, address(nft));
        emit PaymentCredited(bob, 0.0035 ether);
        vm.expectEmit(true, false, false, true, address(nft));
        emit PaymentCredited(composer, 0.00075 ether);
        vm.expectEmit(true, false, false, true, address(nft));
        emit PaymentCredited(treasury, 0.00075 ether);
        vm.expectEmit(true, true, true, true, address(nft));
        emit LyricCellMinted(1, alice, hash, 1);
        vm.expectEmit(true, true, true, true, address(nft));
        emit Transfer(address(0), alice, 1);
        mint(alice, 1, p);
        vm.expectEmit(true, false, false, true, address(nft));
        emit Withdrawn(bob, 0.0035 ether);
        vm.prank(bob);
        nft.withdraw();
    }

    function testInsufficientGasMintAlwaysRevertsAtomically() public {
        Lyric.LyricCellInput memory p = maximum();
        bytes memory data = abi.encodeCall(nft.mintLyricCell, (1, p));
        for (uint256 limit = 50_000; limit <= 300_000; limit += 50_000) {
            vm.prank(alice);
            (bool success,) = address(nft).call{gas: limit, value: FEE}(data);
            assertFalse(success);
            assertEmpty();
            assertFalse(nft.scaffoldClaimed(nft.scaffoldHash(p)));
            assertEq(nft.pendingWithdrawals(bob), 0);
        }
        assertEq(mint(alice, 1, p), 1);
        assertEq(nft.totalPendingWithdrawals(), FEE);
    }

    function testInsufficientGasWithdrawalRetainsCreditThenSucceeds() public {
        mint(alice, 1, input());
        vm.prank(bob);
        (bool success,) = address(nft).call{gas: 1000}(abi.encodeCall(nft.withdraw, ()));
        assertFalse(success);
        assertEq(nft.pendingWithdrawals(bob), 0.0035 ether);
        assertEq(nft.totalPendingWithdrawals(), FEE);
        vm.prank(bob);
        nft.withdraw();
        assertEq(nft.pendingWithdrawals(bob), 0);
    }
}
