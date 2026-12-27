// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";

/// @dev A dependency whose answers are malformed: empty return data, a dirty address word, or a
///      lookup that returns more than 32 bytes. Same first storage slots as SoundMock.
contract MalformedSound {
    mapping(uint256 => address) public owners;
    mapping(uint256 => address) public creators;
    uint256 public mode;

    function setMode(uint256 m) external {
        mode = m;
    }

    fallback() external {
        uint256 m = mode;
        assembly {
            if eq(m, 0) { return(0, 0) }
            if eq(m, 1) {
                mstore(0, not(0))
                return(0, 32)
            }
            mstore(0, 0x1234)
            return(0, 31)
        }
    }
}

contract AdversarialEdgesTest is LyricFixture {
    function _expectNothingChanged(Lyric.LyricCellInput memory p) private view {
        assertEmpty();
        assertFalse(nft.scaffoldClaimed(nft.scaffoldHash(p)));
        assertEq(nft.pendingWithdrawals(treasury), 0);
        assertEq(nft.balanceOf(alice), 0);
    }

    function testMalformedDependencyAnswersRevertAtomically() public {
        vm.etch(SOUND, address(new MalformedSound()).code);
        Lyric.LyricCellInput memory p = input();
        for (uint256 m; m < 3; ++m) {
            MalformedSound(SOUND).setMode(m);
            vm.prank(alice);
            (bool ok,) = address(nft).call{value: FEE}(abi.encodeCall(nft.mintLyricCell, (1, p)));
            assertFalse(ok, "malformed parent answer accepted");
            _expectNothingChanged(p);
        }
        // Standalone never consults the dependency, malformed or not.
        assertEq(mint(alice, 0, p), 1);
    }

    function testOwnerOfZeroAndCreatorOfZeroAreRejectedSeparately() public {
        Lyric.LyricCellInput memory p = input();
        sound.set(7, address(0), composer);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, 7));
        nft.mintLyricCell{value: FEE}(7, p);
        sound.set(7, bob, address(0));
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundCreator.selector, 7));
        nft.mintLyricCell{value: FEE}(7, p);
        _expectNothingChanged(p);
    }

    function testCreatorLookupRevertIsReportedAsCreatorError() public {
        Lyric.LyricCellInput memory p = input();
        sound.fail(false, true);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundCreator.selector, 1));
        nft.mintLyricCell{value: FEE}(1, p);
        _expectNothingChanged(p);
    }

    function testLargestParentIdIsLinkedAndRendered() public {
        uint256 parent = type(uint256).max;
        sound.set(parent, bob, composer);
        uint256 id = mint(alice, parent, input());
        assertEq(nft.soundTokenIdOf(id), parent);
        assertEq(nft.pendingWithdrawals(bob), 0.0035 ether);
        assertEq(nft.pendingWithdrawals(composer), 0.00075 ether);
        assertEq(nft.pendingWithdrawals(treasury), 0.00075 ether);
        string memory uri = nft.tokenURI(id);
        assertTrue(_contains(bytes(uri), bytes(vm.toString(parent))));
    }

    function testWithdrawTwiceAndAfterDrainFails() public {
        mint(alice, 1, input());
        vm.prank(bob);
        nft.withdraw();
        vm.prank(bob);
        vm.expectRevert(Lyric.NoPayments.selector);
        nft.withdraw();
        // The minter itself earned nothing from its own linked mint.
        vm.prank(alice);
        vm.expectRevert(Lyric.NoPayments.selector);
        nft.withdraw();
        assertEq(address(nft).balance, 0.0015 ether);
        assertEq(nft.totalPendingWithdrawals(), 0.0015 ether);
    }

    function testSecondMintAccumulatesUnwithdrawnCredit() public {
        mint(alice, 1, unique(1));
        mint(alice, 1, unique(2));
        mint(bob, 0, unique(3));
        assertEq(nft.pendingWithdrawals(bob), 0.007 ether);
        assertEq(nft.pendingWithdrawals(composer), 0.0015 ether);
        assertEq(nft.pendingWithdrawals(treasury), 0.0015 ether + FEE);
        uint256 before = treasury.balance;
        vm.prank(treasury);
        nft.withdraw();
        assertEq(treasury.balance, before + 0.0065 ether);
        assertEq(address(nft).balance, nft.totalPendingWithdrawals());
    }

    /// @dev A CID is valid only when every character fits one alphabet: all-lower base32, all-upper
    ///      base32, or base58btc. Characters each alphabet allows are mixed here so only the union fails.
    function testCidMustFitASingleAlphabet() public {
        string[6] memory good = ["a1", "aB", "8a", "bafy2", "QmXyz9", "ABC234"];
        string[7] memory bad = ["aI", "lB", "a8l", "0", "Ab=", "ab/c", "a+b"];
        for (uint256 i; i < good.length; ++i) {
            Lyric.LyricCellInput memory p = unique(i);
            p.scaffoldCid = good[i];
            nft.scaffoldHash(p);
        }
        for (uint256 i; i < bad.length; ++i) {
            Lyric.LyricCellInput memory p = unique(i);
            p.scaffoldCid = bad[i];
            vm.expectRevert(Lyric.InvalidCid.selector);
            nft.scaffoldHash(p);
        }
    }

    /// @dev Any byte outside [0-9A-Za-z] anywhere in a CID rejects it (no CID alphabet has it).
    function testFuzzNonAlphanumericCidByteRejected(uint8 raw, uint8 position, uint8 length) public {
        bytes1 c = bytes1(raw);
        bool alnum = (c >= "0" && c <= "9") || (c >= "A" && c <= "Z") || (c >= "a" && c <= "z");
        if (alnum) c = bytes1(uint8(0x2f)); // "/"
        uint256 len = bound(length, 1, 96);
        bytes memory cid = bytes(repeat("b", len));
        cid[bound(position, 0, len - 1)] = c;
        Lyric.LyricCellInput memory p = input();
        p.scaffoldCid = string(cid);
        vm.prank(alice);
        vm.expectRevert(Lyric.InvalidCid.selector);
        nft.mintLyricCell{value: FEE}(0, p);
    }

    /// @dev Identity ignores the parent link and the minter: the same scaffold from anyone, linked or
    ///      not, is one edition.
    function testFuzzScaffoldHashIgnoresParentAndCaller(uint256 parent, uint8 who) public {
        parent = bound(parent, 0, 3);
        sound.set(2, alice, composer);
        sound.set(3, composer, bob);
        address[3] memory callers = [alice, bob, composer];
        Lyric.LyricCellInput memory p = input();
        mint(callers[who % 3], parent, p);
        vm.prank(callers[(uint256(who) + 1) % 3]);
        vm.expectRevert(Lyric.DuplicateScaffold.selector);
        nft.mintLyricCell{value: FEE}((parent + 1) % 4, p);
        assertEq(nft.totalSupply(), 1);
    }

    function testFuzzSliceOrderIsPartOfIdentity(uint8 a, uint8 b) public {
        Lyric.LyricCellInput memory p = input();
        p.slices = new Lyric.LyricSlice[](2);
        p.slices[0] = Lyric.LyricSlice(0, 4, 0, 27, 0, 54000, uint8(1 + a % 16), 1, 0, "first");
        p.slices[1] = Lyric.LyricSlice(4, 8, 27, 54, 54000, 108000, uint8(1 + b % 16), 2, 1, "second");
        Lyric.LyricCellInput memory q = input();
        q.slices = new Lyric.LyricSlice[](2);
        q.slices[0] = p.slices[1];
        q.slices[1] = p.slices[0];
        mint(alice, 0, p);
        // Reordered slices are a different scaffold, so a different edition.
        assertEq(mint(alice, 0, q), 2);
        assertTrue(nft.scaffoldHashOf(1) != nft.scaffoldHashOf(2));
    }

    function testRoyaltyForUnmintedIdsGoesToTreasury() public view {
        (address r0, uint256 a0) = nft.royaltyInfo(0, 1 ether);
        (address r1, uint256 a1) = nft.royaltyInfo(type(uint256).max, 10_000);
        assertEq(r0, treasury);
        assertEq(r1, treasury);
        assertEq(a0, 0.02 ether);
        assertEq(a1, 200);
    }

    function testTokenZeroAndBeyondSupplyAreMissing() public {
        mint(alice, 0, input());
        vm.expectRevert();
        nft.tokenURI(0);
        vm.expectRevert();
        nft.tokenURI(2);
        vm.expectRevert();
        nft.scaffold(2);
        vm.expectRevert();
        nft.ownerOf(0);
    }

    function _contains(bytes memory hay, bytes memory needle) private pure returns (bool) {
        if (needle.length > hay.length) return false;
        for (uint256 i; i + needle.length <= hay.length; ++i) {
            bool m = true;
            for (uint256 j; j < needle.length; ++j) {
                if (hay[i + j] != needle[j]) {
                    m = false;
                    break;
                }
            }
            if (m) return true;
        }
        return false;
    }
}
