// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @dev Bounded append-only memory buffer: one allocation, no copying the accumulated prefix.
library TextBuffer {
    struct Buffer {
        bytes data;
        uint256 length;
    }

    error BufferOverflow();

    function create(uint256 capacity) internal pure returns (Buffer memory b) {
        b.data = new bytes(capacity);
    }

    function append(Buffer memory b, string memory text) internal pure {
        bytes memory raw = bytes(text);
        uint256 end = b.length + raw.length;
        if (end > b.data.length) revert BufferOverflow();
        uint256 offset = b.length;
        bytes memory target = b.data;
        assembly ("memory-safe") {
            mcopy(add(add(target, 32), offset), add(raw, 32), mload(raw))
        }
        b.length = end;
    }

    function character(Buffer memory b, bytes1 c) internal pure {
        if (b.length == b.data.length) revert BufferOverflow();
        b.data[b.length++] = c;
    }

    /// @dev Inputs already passed safe-ASCII validation. Escape URI delimiters losslessly in JSON.
    function jsonText(Buffer memory b, string memory text) internal pure {
        bytes memory raw = bytes(text);
        for (uint256 i; i < raw.length; ++i) {
            bytes1 c = raw[i];
            if (c == "#") append(b, "\\u0023");
            else if (c == "%") append(b, "\\u0025");
            else if (c == "?") append(b, "\\u003f");
            else character(b, c);
        }
    }

    /// @dev Quotes and angle brackets are excluded by validation; ampersands need XML escaping.
    function xmlText(Buffer memory b, string memory text) internal pure {
        bytes memory raw = bytes(text);
        for (uint256 i; i < raw.length; ++i) {
            if (raw[i] == "&") append(b, "&amp;");
            else character(b, raw[i]);
        }
    }

    /// @dev Finalize once; the backing allocation must never be appended to after this call.
    function finish(Buffer memory b) internal pure returns (string memory) {
        bytes memory data = b.data;
        uint256 length = b.length;
        assembly ("memory-safe") {
            mstore(data, length)
        }
        return string(data);
    }
}
