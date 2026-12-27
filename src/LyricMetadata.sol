// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {PlaneLyricCellNFT as Lyric} from "./PlaneLyricCellNFT.sol";
import {TextBuffer} from "./TextBuffer.sol";

/// @dev Pure rendering from one bounded storage snapshot. All library calls are inlined.
library LyricMetadata {
    using Strings for uint256;
    using TextBuffer for TextBuffer.Buffer;

    function render(uint256 tokenId, uint256 soundTokenId, bytes32 hash, Lyric.LyricCellInput memory s)
        internal
        pure
        returns (string memory)
    {
        TextBuffer.Buffer memory b = TextBuffer.create(32_768);
        b.append('data:application/json;utf8,{"name":"');
        b.jsonText(s.title);
        b.append('","description":"An immutable 4x4 Lyric-Cell graph. No media stored on-chain.",');
        b.append('"image":"data:image/svg+xml;base64,');
        b.append(Base64.encode(bytes(_card(tokenId, s))));
        b.append('","attributes":[{"trait_type":"Slices","value":');
        b.append(s.slices.length.toString());
        b.append('},{"trait_type":"Total beats","value":');
        b.append(uint256(s.totalBeats).toString());
        b.append('},{"trait_type":"Sound token","value":');
        b.append(soundTokenId.toString());
        b.append('}],"properties":{"soundTokenId":');
        b.append(soundTokenId.toString());
        b.append(',"scaffoldHash":"');
        b.append(Strings.toHexString(uint256(hash), 32));
        b.append('","scaffold":{"schema":"ein-output-scaffold/1","title":"');
        b.jsonText(s.title);
        b.append('","artist":{"name":"');
        b.jsonText(s.artist);
        b.append('"},"source":{"kind":"');
        string[4] memory kinds = ["original-synthesis", "local-file", "public-stream", "dht-magnet"];
        b.append(kinds[s.sourceKind]);
        b.append('"},"sourceKind":');
        b.append(uint256(s.sourceKind).toString());
        b.append(',"scaffoldCid":"');
        b.append(s.scaffoldCid);
        b.append('","frameRate":27,"sampleRate":54000,"totalBeats":');
        b.append(uint256(s.totalBeats).toString());
        b.append(',"slices":[');
        for (uint256 i; i < s.slices.length; ++i) {
            if (i != 0) b.append(",");
            _slice(b, s.slices[i], i);
        }
        b.append("]}}}");
        return b.finish();
    }

    function _slice(TextBuffer.Buffer memory b, Lyric.LyricSlice memory s, uint256 index) private pure {
        b.append('{"index":');
        b.append(index.toString());
        b.append(',"ein":{"beatStart":');
        b.append(uint256(s.beatStart).toString());
        b.append(',"beatEnd":');
        b.append(uint256(s.beatEnd).toString());
        b.append(',"frameStart":');
        b.append(uint256(s.frameStart).toString());
        b.append(',"frameEnd":');
        b.append(uint256(s.frameEnd).toString());
        b.append(',"sampleStart":');
        b.append(uint256(s.sampleStart).toString());
        b.append(',"sampleEnd":');
        b.append(uint256(s.sampleEnd).toString());
        b.append('},"cellCount":');
        b.append(uint256(s.cellCount).toString());
        b.append(',"eventCount":');
        b.append(uint256(s.eventCount).toString());
        b.append(',"voice":');
        b.append(uint256(s.voice).toString());
        b.append(',"lyricLine":"');
        b.jsonText(s.lyricLine);
        b.append('"}');
    }

    /// @dev Row-major cells. Each slice activates its first cellCount cells; events sum per active cell.
    /// The last activating slice supplies a cell's voice colour. Orthogonal edges form a fixed grid.
    function _card(uint256 tokenId, Lyric.LyricCellInput memory s) private pure returns (string memory) {
        TextBuffer.Buffer memory b = TextBuffer.create(16_384);
        b.append('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 720" width="640" height="720">');
        b.append('<rect width="640" height="720" fill="#0c1220"/><g font-family="monospace" fill="#edf5ff">');
        b.append('<text x="24" y="36" font-size="18">PLANE SOUND / LYRIC CELLS #');
        b.append(tokenId.toString());
        b.append('</text><text x="24" y="68" font-size="13" xml:space="preserve">');
        b.xmlText(s.title);
        b.append('</text><text x="24" y="92" font-size="13" xml:space="preserve">');
        b.xmlText(s.artist);
        b.append('</text><g stroke="#34465e" stroke-width="2">');
        // Twenty-four undirected edges, written exactly once.
        for (uint256 i; i < 16; ++i) {
            uint256 x = 104 + (i % 4) * 144;
            uint256 y = 172 + (i / 4) * 144;
            if (i % 4 < 3) _edge(b, x, y, x + 144, y);
            if (i < 12) _edge(b, x, y, x, y + 144);
        }
        b.append("</g>");
        string[7] memory palette = ["75f4d3", "ffd47d", "fda284", "ff80b7", "c4abff", "88b6ff", "caed80"];
        for (uint256 i; i < 16; ++i) {
            uint256 events;
            uint8 voice;
            for (uint256 j; j < s.slices.length; ++j) {
                if (i < s.slices[j].cellCount) {
                    events += s.slices[j].eventCount;
                    voice = s.slices[j].voice;
                }
            }
            b.append('<g data-cell="');
            b.append(i.toString());
            b.append('" transform="translate(');
            b.append((104 + (i % 4) * 144).toString());
            b.append(" ");
            b.append((172 + (i / 4) * 144).toString());
            b.append(')"><polygon points="0,-36 31,-18 31,18 0,36 -31,18 -31,-18" fill="#');
            b.append(events == 0 ? "263246" : palette[voice]);
            b.append('"/><text text-anchor="middle" y="5" fill="#0c1220" font-size="16">');
            b.append((i + 1).toString());
            b.append('</text><text text-anchor="middle" y="57" font-size="12">');
            b.append(events.toString());
            b.append(" events</text></g>");
        }
        b.append('<text x="24" y="692" font-size="14">');
        b.append(uint256(s.totalBeats).toString());
        b.append(" beats / ");
        b.append(s.slices.length.toString());
        b.append(" slices / 27 fps / 54000 Hz</text></g></svg>");
        return b.finish();
    }

    function _edge(TextBuffer.Buffer memory b, uint256 x1, uint256 y1, uint256 x2, uint256 y2) private pure {
        b.append('<line x1="');
        b.append(x1.toString());
        b.append('" y1="');
        b.append(y1.toString());
        b.append('" x2="');
        b.append(x2.toString());
        b.append('" y2="');
        b.append(y2.toString());
        b.append('"/>');
    }
}
