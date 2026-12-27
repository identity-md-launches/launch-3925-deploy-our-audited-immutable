// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Base64Decode} from "./Base64Decode.sol";

contract MetadataTest is LyricFixture {
    using Strings for uint256;

    function json(uint256 id) internal view returns (string memory) {
        bytes memory uri = bytes(nft.tokenURI(id));
        bytes memory prefix = bytes("data:application/json;utf8,");
        for (uint256 i; i < prefix.length; ++i) {
            assertEq(uri[i], prefix[i]);
        }
        bytes memory data = new bytes(uri.length - prefix.length);
        for (uint256 i; i < data.length; ++i) {
            data[i] = uri[i + prefix.length];
        }
        return string(data);
    }

    function svg(string memory j) internal pure returns (string memory) {
        bytes memory uri = bytes(vm.parseJsonString(j, ".image"));
        bytes memory prefix = bytes("data:image/svg+xml;base64,");
        for (uint256 i; i < prefix.length; ++i) {
            assertEq(uri[i], prefix[i]);
        }
        bytes memory data = new bytes(uri.length - prefix.length);
        for (uint256 i; i < data.length; ++i) {
            data[i] = uri[i + prefix.length];
        }
        return string(Base64Decode.decode(string(data)));
    }

    function contains(string memory haystack, string memory needle) internal pure returns (bool) {
        return count(haystack, needle) != 0;
    }

    function count(string memory haystack, string memory needle) internal pure returns (uint256 hits) {
        bytes memory h = bytes(haystack);
        bytes memory n = bytes(needle);
        if (n.length > h.length) return 0;
        for (uint256 i; i <= h.length - n.length; ++i) {
            bool match_ = true;
            for (uint256 j; j < n.length; ++j) {
                if (h[i + j] != n[j]) {
                    match_ = false;
                    break;
                }
            }
            if (match_) ++hits;
        }
    }

    function testAllMetadataFieldsRoundTripAndGraphStructure() public {
        Lyric.LyricCellInput memory p = input();
        p.title = "Light & shade #1? 100%";
        p.artist = "A & B #?%";
        p.scaffoldCid = "bafyabc234567";
        p.sourceKind = 2;
        p.slices[0].lyricLine = "One & two #?%";
        mint(alice, 1, p);
        string memory j = json(1);
        assertEq(vm.parseJsonString(j, ".name"), p.title);
        string memory root = ".properties.scaffold";
        assertEq(vm.parseJsonString(j, string.concat(root, ".schema")), "ein-output-scaffold/1");
        assertEq(vm.parseJsonString(j, string.concat(root, ".title")), p.title);
        assertEq(vm.parseJsonString(j, string.concat(root, ".artist.name")), p.artist);
        assertEq(vm.parseJsonString(j, string.concat(root, ".source.kind")), "public-stream");
        assertEq(vm.parseJsonUint(j, string.concat(root, ".sourceKind")), 2);
        assertEq(vm.parseJsonString(j, string.concat(root, ".scaffoldCid")), p.scaffoldCid);
        assertEq(vm.parseJsonUint(j, string.concat(root, ".totalBeats")), p.totalBeats);
        assertEq(vm.parseJsonUint(j, string.concat(root, ".frameRate")), 27);
        assertEq(vm.parseJsonUint(j, string.concat(root, ".sampleRate")), 54000);
        assertEq(vm.parseJsonUint(j, ".properties.soundTokenId"), 1);
        assertEq(vm.parseJsonBytes32(j, ".properties.scaffoldHash"), nft.scaffoldHash(p));
        checkSlice(j, p.slices[0], 0);
        assertEq(count(nft.tokenURI(1), "#"), 0);
        assertEq(count(nft.tokenURI(1), "?"), 0);
        assertEq(count(nft.tokenURI(1), "%"), 0);
        string memory card = svg(j);
        assertEq(count(card, '<g data-cell="'), 16);
        assertEq(count(card, '<polygon points="0,-36 31,-18 31,18 0,36 -31,18 -31,-18"'), 16);
        assertEq(count(card, "<circle"), 0);
        assertEq(count(card, '<line x1="'), 24);
        assertEq(count(card, "8 events"), 4);
        assertEq(count(card, "0 events"), 12);
        assertTrue(contains(card, "Light &amp; shade #1? 100%"));
        assertTrue(contains(card, "A &amp; B #?%"));
        assertFalse(contains(card, "<script"));
        assertFalse(contains(card, "href="));
        assertEq(nft.tokenURI(1), nft.tokenURI(1));
    }

    function checkSlice(string memory j, Lyric.LyricSlice memory s, uint256 index) internal pure {
        string memory path = string.concat(".properties.scaffold.slices[", index.toString(), "]");
        assertEq(vm.parseJsonUint(j, string.concat(path, ".index")), index);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.beatStart")), s.beatStart);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.beatEnd")), s.beatEnd);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.frameStart")), s.frameStart);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.frameEnd")), s.frameEnd);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.sampleStart")), s.sampleStart);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".ein.sampleEnd")), s.sampleEnd);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".cellCount")), s.cellCount);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".eventCount")), s.eventCount);
        assertEq(vm.parseJsonUint(j, string.concat(path, ".voice")), s.voice);
        assertEq(vm.parseJsonString(j, string.concat(path, ".lyricLine")), s.lyricLine);
    }

    function testMaximumScaffoldFitsViewGasAndBuffer() public {
        Lyric.LyricCellInput memory p = maximum();
        mint(alice, 0, p);
        uint256 beforeGas = gasleft();
        string memory uri = nft.tokenURI(1);
        uint256 used = beforeGas - gasleft();
        emit log_named_uint("maximum tokenURI view gas", used);
        emit log_named_uint("maximum tokenURI length", bytes(uri).length);
        assertLt(used, 16_770_000);
        (bool success, bytes memory response) =
            address(nft).staticcall{gas: 16_769_999}(abi.encodeCall(nft.tokenURI, (1)));
        assertTrue(success);
        assertEq(abi.decode(response, (string)), uri);
        string memory j = json(1);
        assertEq(vm.parseJsonString(j, ".name"), p.title);
        assertEq(vm.parseJsonString(j, ".properties.scaffold.artist.name"), p.artist);
        for (uint256 i; i < 8; ++i) {
            checkSlice(j, p.slices[i], i);
        }
        assertEq(count(svg(j), "2048 events"), 16);
        assertLt(bytes(uri).length, 32_768);
    }

    function testMaximumScaffoldColdViewFitsGasCeiling() public {
        mint(alice, 0, maximum());
        vm.record();
        string memory expected = nft.tokenURI(1);
        (bytes32[] memory slots,) = vm.accesses(address(nft));
        for (uint256 i; i < slots.length; ++i) {
            vm.coolSlot(address(nft), slots[i]);
        }
        vm.cool(address(nft));
        uint256 beforeGas = gasleft();
        (bool success, bytes memory response) =
            address(nft).staticcall{gas: 16_769_999}(abi.encodeCall(nft.tokenURI, (1)));
        uint256 used = beforeGas - gasleft();
        emit log_named_uint("maximum cold tokenURI gas including call and response", used);
        assertTrue(success, "cold maximum URI exceeds the gas cap");
        assertEq(abi.decode(response, (string)), expected);
        assertLt(used, 16_770_000);
    }

    function testFuzzScaffoldRoundTrip(uint256 seed, uint8 countSeed, uint8 voice, uint8 cellCount, uint16 eventCount)
        public
    {
        Lyric.LyricCellInput memory p = unique(seed);
        uint256 n = bound(countSeed, 1, 8);
        p.slices = new Lyric.LyricSlice[](n);
        for (uint256 i; i < n; ++i) {
            p.slices[i] = Lyric.LyricSlice({
                beatStart: uint16(i),
                beatEnd: uint16(i + 16),
                frameStart: uint32(i),
                frameEnd: uint32(i + 160),
                sampleStart: uint64(i),
                sampleEnd: uint64(i + 320000),
                voice: uint8((uint256(voice) + i) % 7),
                cellCount: uint8(bound(cellCount, 1, 16)),
                eventCount: uint16(bound(eventCount, 1, 256)),
                lyricLine: string.concat("Original cell ", i.toString(), " #?%&")
            });
        }
        mint(alice, 0, p);
        string memory j = json(1);
        assertEq(vm.parseJsonString(j, ".name"), p.title);
        for (uint256 i; i < n; ++i) {
            checkSlice(j, p.slices[i], i);
        }
        assertEq(abi.encode(nft.scaffold(1)), abi.encode(p));
    }

    function testAmpersandMaximumSvgAndEveryVoiceAndSource() public {
        string[4] memory sources = ["original-synthesis", "local-file", "public-stream", "dht-magnet"];
        for (uint256 i; i < 7; ++i) {
            Lyric.LyricCellInput memory p = unique(i);
            p.title = repeat("&", 64);
            p.artist = repeat("&", 48);
            p.slices[0].voice = uint8(i);
            p.sourceKind = uint8(i % 4);
            mint(alice, 0, p);
            string memory j = json(i + 1);
            assertEq(vm.parseJsonString(j, ".properties.scaffold.source.kind"), sources[i % 4]);
            assertEq(count(svg(j), "&amp;"), 112);
        }
    }
}
