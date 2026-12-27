// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";

contract ValidationTest is LyricFixture {
    function rejected(Lyric.LyricCellInput memory p, bytes memory error) internal {
        vm.expectRevert(error);
        nft.scaffoldHash(p);
        vm.expectRevert(error);
        mint(alice, 1, p);
        assertEmpty();
    }

    function testFuzzIncorrectFee(uint96 amount) public {
        vm.assume(amount != FEE);
        vm.deal(alice, amount);
        vm.prank(alice);
        vm.expectRevert(Lyric.IncorrectFee.selector);
        nft.mintLyricCell{value: amount}(0, input());
        assertEmpty();
    }

    function testTitleAndArtistLengths() public {
        Lyric.LyricCellInput memory p = input();
        p.title = "";
        rejected(p, abi.encodeWithSelector(Lyric.InvalidTitle.selector));
        p.title = repeat("a", 65);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidTitle.selector));
        p.title = repeat("a", 64);
        p.artist = "";
        rejected(p, abi.encodeWithSelector(Lyric.InvalidArtist.selector));
        p.artist = repeat("a", 49);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidArtist.selector));
        p.artist = repeat("a", 48);
        mint(alice, 0, p);
    }

    function testFuzzUnsafeAsciiRejectedEveryTextField(uint8 value, uint8 position) public {
        bool invalid =
            value < 32 || value > 126 || value == 34 || value == 39 || value == 60 || value == 62 || value == 92;
        vm.assume(invalid);
        bytes memory raw = bytes(repeat("x", 48));
        raw[position % 48] = bytes1(value);
        Lyric.LyricCellInput memory p = input();
        p.title = string(raw);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidTitle.selector));
        p = input();
        p.artist = string(raw);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidArtist.selector));
        p = input();
        p.slices[0].lyricLine = string(raw);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidSlice.selector, 0));
    }

    function testFuzzPrintableSafeAsciiAccepted(uint8 value) public {
        value = uint8(bound(value, 32, 126));
        vm.assume(value != 34 && value != 39 && value != 60 && value != 62 && value != 92);
        Lyric.LyricCellInput memory p = input();
        p.title = string(abi.encodePacked(bytes1(value)));
        p.artist = p.title;
        p.slices[0].lyricLine = p.title;
        mint(alice, 0, p);
        assertEq(nft.scaffold(1).title, p.title);
    }

    function testCidLengthsAndAlphabets() public {
        Lyric.LyricCellInput memory p = input();
        string[5] memory valid = ["", "bafyabc234567", "BAFYABC234567", "QmXyZ12389ABcdef", repeat("a", 96)];
        for (uint256 i; i < valid.length; ++i) {
            p.scaffoldCid = valid[i];
            nft.scaffoldHash(p);
        }
        string[9] memory invalid =
            ["../abc", "ipfs://abc", "hello world", "bad?cid", "lO", "0", "abc8l", "abc%23", repeat("a", 97)];
        for (uint256 i; i < invalid.length; ++i) {
            p.scaffoldCid = invalid[i];
            rejected(p, abi.encodeWithSelector(Lyric.InvalidCid.selector));
        }
    }

    function testFuzzBadSourceKind(uint8 kind) public {
        vm.assume(kind > 3);
        Lyric.LyricCellInput memory p = input();
        p.sourceKind = kind;
        rejected(p, abi.encodeWithSelector(Lyric.InvalidSourceKind.selector));
    }

    function testFuzzAllSourceKinds(uint8 kind) public {
        Lyric.LyricCellInput memory p = input();
        p.sourceKind = kind % 4;
        mint(alice, 0, p);
        assertEq(nft.scaffold(1).sourceKind, kind % 4);
    }

    function testTotalBeatsAndSliceCounts() public {
        Lyric.LyricCellInput memory p = input();
        p.totalBeats = 0;
        rejected(p, abi.encodeWithSelector(Lyric.InvalidTotalBeats.selector));
        p.totalBeats = 1025;
        rejected(p, abi.encodeWithSelector(Lyric.InvalidTotalBeats.selector));
        p.totalBeats = 64;
        p.slices = new Lyric.LyricSlice[](0);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidSliceCount.selector));
        p.slices = new Lyric.LyricSlice[](9);
        rejected(p, abi.encodeWithSelector(Lyric.InvalidSliceCount.selector));
    }

    function testEverySliceBoundary() public {
        for (uint256 which; which < 16; ++which) {
            Lyric.LyricCellInput memory p = input();
            Lyric.LyricSlice memory s = p.slices[0];
            if (which == 0) s.beatStart = s.beatEnd;
            if (which == 1) s.beatStart = s.beatEnd + 1;
            if (which == 2) s.beatEnd = 65;
            if (which == 3) s.frameStart = s.frameEnd;
            if (which == 4) s.frameStart = s.frameEnd + 1;
            if (which == 5) s.sampleStart = s.sampleEnd;
            if (which == 6) s.sampleStart = s.sampleEnd + 1;
            if (which == 7) s.cellCount = 0;
            if (which == 8) s.cellCount = 17;
            if (which == 9) s.eventCount = 0;
            if (which == 10) s.eventCount = 257;
            if (which == 11) s.voice = 7;
            if (which == 12) s.lyricLine = "";
            if (which == 13) s.lyricLine = repeat("a", 97);
            if (which == 14) s.beatEnd = 0;
            if (which == 15) s.frameEnd = 0;
            p.slices[0] = s;
            rejected(p, abi.encodeWithSelector(Lyric.InvalidSlice.selector, 0));
        }
    }

    function testLaterInvalidSliceReportsIndex() public {
        Lyric.LyricCellInput memory p = maximum();
        p.slices[7].eventCount = 0;
        rejected(p, abi.encodeWithSelector(Lyric.InvalidSlice.selector, 7));
    }

    function testMinimumAndMaximumBoundsAndOverlappingSlices() public {
        Lyric.LyricCellInput memory p = input();
        p.title = "a";
        p.artist = "b";
        p.totalBeats = 1;
        p.slices[0] = Lyric.LyricSlice(0, 1, 0, 1, 0, 1, 1, 1, 0, "c");
        mint(alice, 0, p);
        // Independent source clocks, overlap and repeated slices are explicitly permitted.
        mint(alice, 0, maximum());
        assertEq(nft.totalSupply(), 2);
    }

    function testMissingOrRevertingDependencyCannotClaimScaffold() public {
        sound.fail(true, false);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, 1));
        mint(alice, 1, input());
        sound.fail(false, true);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundCreator.selector, 1));
        mint(alice, 1, input());
        sound.fail(false, false);
        sound.set(1, address(0), composer);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, 1));
        mint(alice, 1, input());
        sound.set(1, bob, address(0));
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundCreator.selector, 1));
        mint(alice, 1, input());
        vm.etch(SOUND, hex"");
        vm.expectRevert();
        mint(alice, 1, input());
        assertFalse(nft.scaffoldClaimed(nft.scaffoldHash(input())));
        assertEmpty();
    }
}
