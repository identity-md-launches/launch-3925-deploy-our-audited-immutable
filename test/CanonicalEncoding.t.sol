// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric} from "./LyricFixture.sol";

contract CanonicalEncodingTest is LyricFixture {
    function word(bytes memory data, uint256 at) internal pure returns (uint256 v) {
        assembly ("memory-safe") { v := mload(add(add(data, 32), at)) }
    }

    function put(bytes memory data, uint256 at, uint256 v) internal pure {
        assembly ("memory-safe") { mstore(add(add(data, 32), at), v) }
    }

    function callHash(bytes memory data) internal returns (bytes32) {
        (bool success, bytes memory result) = address(nft).call(data);
        assertTrue(success, "valid alternative ABI rejected");
        return abi.decode(result, (bytes32));
    }

    function testAliasedStringsHaveSameHashAndCannotDoubleMint() public {
        Lyric.LyricCellInput memory p = input();
        p.artist = p.title;
        bytes32 hash = nft.scaffoldHash(p);
        bytes memory encoded = abi.encodeCall(nft.scaffoldHash, (p));
        uint256 tuple = 4 + word(encoded, 4);
        put(encoded, tuple + 32, word(encoded, tuple)); // artist aliases title
        assertEq(callHash(encoded), hash);
        bytes memory mintData = abi.encodeCall(nft.mintLyricCell, (0, p));
        tuple = 4 + word(mintData, 36);
        put(mintData, tuple + 32, word(mintData, tuple));
        vm.prank(alice);
        (bool success,) = address(nft).call{value: FEE}(mintData);
        assertTrue(success);
        vm.expectRevert(Lyric.DuplicateScaffold.selector);
        mint(bob, 1, p);
        assertEq(nft.scaffoldHashOf(1), hash);
        assertEq(abi.encode(nft.scaffold(1)), abi.encode(p));
        assertEq(nft.totalSupply(), 1);
    }

    function testTrailingBytesAndStringPaddingAreNotIdentity() public {
        Lyric.LyricCellInput memory p = input();
        bytes32 hash = nft.scaffoldHash(p);
        bytes memory data = abi.encodeCall(nft.scaffoldHash, (p));
        uint256 tuple = 4 + word(data, 4);
        uint256 titleAt = tuple + word(data, tuple);
        uint256 len = word(data, titleAt);
        data[titleAt + 32 + len] = 0x7f; // non-zero string padding
        data = bytes.concat(data, hex"ffffaabb1234");
        assertEq(callHash(data), hash);
    }

    function testAliasedDynamicSlicesHaveSameHashAndCannotDoubleMint() public {
        Lyric.LyricCellInput memory p = input();
        Lyric.LyricSlice memory first = p.slices[0];
        p.slices = new Lyric.LyricSlice[](2);
        p.slices[0] = first;
        p.slices[1] = first;
        bytes32 hash = nft.scaffoldHash(p);
        bytes memory data = abi.encodeCall(nft.scaffoldHash, (p));
        uint256 tuple = 4 + word(data, 4);
        uint256 array = tuple + word(data, tuple + 160);
        put(data, array + 64, word(data, array + 32));
        assertEq(callHash(data), hash);

        data = abi.encodeCall(nft.mintLyricCell, (0, p));
        tuple = 4 + word(data, 36);
        array = tuple + word(data, tuple + 160);
        put(data, array + 64, word(data, array + 32));
        vm.prank(alice);
        (bool success,) = address(nft).call{value: FEE}(data);
        assertTrue(success);
        assertEq(abi.encode(nft.scaffold(1)), abi.encode(p));
        assertEq(nft.scaffoldHashOf(1), hash);
        vm.expectRevert(Lyric.DuplicateScaffold.selector);
        mint(bob, 1, p);
    }

    function testRelocatedStringIsNotIdentity() public {
        Lyric.LyricCellInput memory p = input();
        bytes memory data = abi.encodeCall(nft.scaffoldHash, (p));
        uint256 tuple = 4 + word(data, 4);
        uint256 originalLength = data.length;
        bytes memory tail = abi.encode(p.title);
        // abi.encode(string) starts with its own offset; include only length and padded contents.
        bytes memory payload = new bytes(tail.length - 32);
        for (uint256 i; i < payload.length; ++i) {
            payload[i] = tail[i + 32];
        }
        data = bytes.concat(data, payload);
        put(data, tuple, originalLength - tuple);
        assertEq(callHash(data), nft.scaffoldHash(p));
    }

    function testFuzzDynamicValueBoundariesCannotCollide(uint8 cut) public view {
        cut = uint8(bound(cut, 1, 46));
        Lyric.LyricCellInput memory a = input();
        Lyric.LyricCellInput memory b = input();
        a.title = repeat("a", cut);
        a.artist = repeat("a", 48 - cut);
        b.title = repeat("a", cut + 1);
        b.artist = repeat("a", 47 - cut);
        assertNotEq(nft.scaffoldHash(a), nft.scaffoldHash(b));
    }
}
