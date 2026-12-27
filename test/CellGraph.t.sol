// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {StandaloneFixture, Lyric} from "./LyricFixture.sol";
import {Base64Decode} from "./Base64Decode.sol";

contract CellGraphTest is StandaloneFixture {
    function _body(string memory uri, string memory prefix) private pure returns (string memory) {
        string[] memory parts = vm.split(uri, prefix);
        assertEq(parts.length, 2);
        assertEq(parts[0], "");
        return parts[1];
    }

    function _image(string memory json) private pure returns (string memory) {
        string memory image = vm.parseJsonString(json, ".image");
        return string(Base64Decode.decode(_body(image, "data:image/svg+xml;base64,")));
    }

    function _events(string memory cell) private pure returns (uint256) {
        string[] memory values = vm.split(cell, " events</text>");
        assertEq(values.length, 2);
        string[] memory tags = vm.split(values[0], ">");
        return vm.parseUint(tags[tags.length - 1]);
    }

    function testKnownScaffoldCommitsAndRendersOverlappingCellGroups() public {
        Lyric.LyricSlice[] memory slices = new Lyric.LyricSlice[](4);
        slices[0] = Lyric.LyricSlice(0, 1, 0, 27, 0, 54000, 10, 256, 1, "First");
        slices[1] = Lyric.LyricSlice(1, 2, 27, 54, 54000, 108000, 2, 7, 5, "Second");
        slices[2] = Lyric.LyricSlice(2, 3, 54, 81, 108000, 162000, 6, 9, 3, "Third");
        slices[3] = Lyric.LyricSlice(3, 4, 81, 108, 162000, 216000, 1, 2, 6, "Last");
        Lyric.LyricCellInput memory p = Lyric.LyricCellInput("Cells", "A+B", 2, "bafyabc234", 64, slices);
        // Independent cast abi-encode + cast keccak vector for the declared nested tuple.
        bytes32 commitment = 0x0b7fed5510c931d40aaeca46d0408e0dcba2e6656f7b65bbe7882ecfcc46c646;
        assertEq(nft.scaffoldHash(p), commitment);
        uint256 id = mint(alice, 0, p);
        assertEq(nft.scaffoldHashOf(id), commitment);
        assertEq(keccak256(abi.encode(nft.scaffold(id))), commitment);
        string memory uri = nft.tokenURI(id);
        string memory json = _body(uri, "data:application/json;utf8,");
        assertEq(vm.parseJsonBytes32(json, ".properties.scaffoldHash"), commitment);
        assertEq(vm.parseJsonString(json, ".attributes[0].trait_type"), "Slices");
        assertEq(vm.parseJsonUint(json, ".attributes[0].value"), 4);
        assertEq(vm.parseJsonString(json, ".attributes[1].trait_type"), "Total beats");
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 64);
        assertEq(vm.parseJsonString(json, ".attributes[2].trait_type"), "Sound token");
        assertEq(vm.parseJsonUint(json, ".attributes[2].value"), 0);

        string memory svg = _image(json);
        string[] memory cells = vm.split(svg, '<g data-cell="');
        _checkGrid(cells);
        uint16[16] memory counts = [uint16(274), 272, 265, 265, 265, 265, 256, 256, 256, 256, 0, 0, 0, 0, 0, 0];
        for (uint256 i; i < 16; ++i) {
            string memory cell = cells[i + 1];
            assertEq(_events(cell), counts[i]);
            // The third slice overrides the second on cell 1, but leaves cells 6-9 alone.
            string memory color = i == 0 ? "caed80" : i < 6 ? "ff80b7" : i < 10 ? "ffd47d" : "263246";
            assertNotEq(vm.indexOf(cell, string.concat('" fill="#', color, '"/>')), type(uint256).max);
        }

        vm.prank(alice);
        nft.transferFrom(alice, bob, id);
        vm.prank(treasury);
        nft.withdraw();
        mint(bob, 0, maximum());
        assertEq(nft.tokenURI(id), uri);
    }

    function _checkGrid(string[] memory cells) private pure {
        assertEq(cells.length, 17);
        // All 24 unique neighbour pairs must be present in the group before the first polygon.
        string memory edges = cells[0];
        assertEq(vm.split(edges, "<line ").length, 25);
        string[4] memory x = ["104", "248", "392", "536"];
        string[4] memory y = ["172", "316", "460", "604"];
        for (uint256 row; row < 4; ++row) {
            for (uint256 col; col < 4; ++col) {
                uint256 i = row * 4 + col;
                string memory start =
                    string.concat(vm.toString(i), '" transform="translate(', x[col], " ", y[row], ')"><polygon ');
                assertEq(vm.indexOf(cells[i + 1], start), 0);
                if (col < 3) _checkEdge(edges, x[col], y[row], x[col + 1], y[row]);
                if (row < 3) _checkEdge(edges, x[col], y[row], x[col], y[row + 1]);
            }
        }
    }

    function _checkEdge(string memory edges, string memory x1, string memory y1, string memory x2, string memory y2)
        private
        pure
    {
        string memory line = string.concat('<line x1="', x1, '" y1="', y1, '" x2="', x2, '" y2="', y2, '"/>');
        assertNotEq(vm.indexOf(edges, line), type(uint256).max);
    }

    /// @dev A slice contributes exactly cellCount * eventCount to the rendered card.
    /// With prefix activation, event counts cannot increase in row-major order.
    function testFuzzRenderedTotalsMatchWeightedSliceCounts(uint32[8] calldata weights, uint8 lengthSeed) public {
        Lyric.LyricCellInput memory p = input();
        p.slices = new Lyric.LyricSlice[](bound(lengthSeed, 1, 8));
        uint256 expectedTotal;
        uint256 active;
        for (uint256 i; i < p.slices.length; ++i) {
            uint8 width = uint8(1 + weights[i] % 16);
            uint16 events = uint16(1 + (weights[i] >> 4) % 256);
            uint8 voice = uint8((weights[i] >> 12) % 7);
            p.slices[i] = Lyric.LyricSlice(0, 1, 0, 27, 0, 54000, width, events, voice, "Cell");
            expectedTotal += uint256(width) * events;
            if (width > active) active = width;
        }

        uint256 id = mint(alice, 0, p);
        string memory uri = nft.tokenURI{gas: 16_769_999}(id);
        string memory svg = _image(_body(uri, "data:application/json;utf8,"));
        string[] memory cells = vm.split(svg, '<g data-cell="');
        assertEq(cells.length, 17);
        uint256 previous = 8 * 256;
        uint256 actualTotal;
        for (uint256 i = 1; i <= 16; ++i) {
            uint256 events = _events(cells[i]);
            assertEq(events != 0, i <= active);
            assertLe(events, previous);
            actualTotal += events;
            previous = events;
        }
        assertEq(actualTotal, expectedTotal);
    }
}
