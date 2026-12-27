// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";

contract PaymentsTest is LyricFixture {
    function testEachPayeeWithdrawsOnlyOwnBalance() public {
        mint(alice, 1, input());
        vm.prank(alice);
        vm.expectRevert(Lyric.NoPayments.selector);
        nft.withdraw();
        address[3] memory payees = [bob, composer, treasury];
        for (uint256 i; i < payees.length; ++i) {
            address payee = payees[i];
            uint256 beforeBalance = payee.balance;
            uint256 credit = nft.pendingWithdrawals(payee);
            vm.prank(payee);
            nft.withdraw();
            assertEq(payee.balance, beforeBalance + credit);
            assertEq(nft.pendingWithdrawals(payee), 0);
            assertEq(nft.totalPendingWithdrawals(), address(nft).balance);
            vm.prank(payee);
            vm.expectRevert(Lyric.NoPayments.selector);
            nft.withdraw();
        }
        assertEq(address(nft).balance, 0);
    }

    function testFuzzAllRoleAliasing(uint8 holderIndex, uint8 composerIndex, bool minterIsTreasury) public {
        address[3] memory actors = [alice, bob, treasury];
        address holder = actors[holderIndex % 3];
        address writer = actors[composerIndex % 3];
        address minter = minterIsTreasury ? treasury : alice;
        vm.deal(minter, 1 ether);
        sound.set(1, holder, writer);
        mint(minter, 1, input());
        uint256 sum;
        for (uint256 i; i < 3; ++i) {
            uint256 expected;
            if (actors[i] == holder) expected += FEE * 7000 / 10_000;
            if (actors[i] == writer) expected += FEE * 1500 / 10_000;
            if (actors[i] == treasury) expected += FEE - FEE * 7000 / 10_000 - FEE * 1500 / 10_000;
            assertEq(nft.pendingWithdrawals(actors[i]), expected);
            sum += expected;
            if (expected != 0) {
                vm.prank(actors[i]);
                nft.withdraw();
            }
        }
        assertEq(sum, FEE);
        assertEq(nft.totalPendingWithdrawals(), 0);
        assertEq(address(nft).balance, 0);
    }

    function testFullSupplyIncludingLastAndFirstRejectedMint() public {
        // Exercise the real mint path for all 10,000 distinct editions, not a storage overwrite.
        vm.deal(alice, 51 ether);
        // This is a sequence of real mints, not a feasible single on-chain transaction.
        // Suspend aggregate test-transaction metering; per-mint gas is covered separately.
        vm.pauseGasMetering();
        for (uint256 i; i < nft.MAX_SUPPLY(); ++i) {
            mint(alice, 0, unique(i));
        }
        vm.resumeGasMetering();
        assertEq(nft.totalSupply(), 10_000);
        assertEq(nft.ownerOf(10_000), alice);
        vm.expectRevert(Lyric.SoldOut.selector);
        mint(alice, 0, unique(10_000));
        assertEq(nft.pendingWithdrawals(treasury), 50 ether);
        assertEq(address(nft).balance, 50 ether);
        assertEq(nft.totalPendingWithdrawals(), 50 ether);
    }

    function testForcedExcessEtherDoesNotCreateClaimableCredits() public {
        mint(alice, 0, input());
        // Models unavoidable force-sent ETH without adding a forbidden SELFDESTRUCT opcode.
        vm.deal(address(nft), FEE + 9);
        vm.prank(treasury);
        nft.withdraw();
        assertEq(address(nft).balance, 9);
        assertEq(nft.totalPendingWithdrawals(), 0);
        vm.prank(treasury);
        vm.expectRevert(Lyric.NoPayments.selector);
        nft.withdraw();
    }
}
