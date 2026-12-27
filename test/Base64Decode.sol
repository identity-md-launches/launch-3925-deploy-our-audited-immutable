// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @dev Test-only decoder, independent of the production OpenZeppelin encoder.
library Base64Decode {
    function decode(string memory encoded) internal pure returns (bytes memory out) {
        bytes memory raw = bytes(encoded);
        require(raw.length % 4 == 0, "bad base64 length");
        uint256 padding;
        if (raw.length != 0 && raw[raw.length - 1] == "=") ++padding;
        if (raw.length > 1 && raw[raw.length - 2] == "=") ++padding;
        out = new bytes(raw.length / 4 * 3 - padding);
        uint256 at;
        for (uint256 i; i < raw.length; i += 4) {
            uint256 n = (value(raw[i]) << 18) | (value(raw[i + 1]) << 12) | (value(raw[i + 2]) << 6) | value(raw[i + 3]);
            if (at < out.length) out[at++] = bytes1(uint8(n >> 16));
            if (at < out.length) out[at++] = bytes1(uint8(n >> 8));
            if (at < out.length) out[at++] = bytes1(uint8(n));
        }
    }

    function value(bytes1 c) private pure returns (uint256) {
        if (c >= "A" && c <= "Z") return uint8(c) - 65;
        if (c >= "a" && c <= "z") return uint8(c) - 71;
        if (c >= "0" && c <= "9") return uint8(c) + 4;
        if (c == "+") return 62;
        if (c == "/") return 63;
        require(c == "=", "bad base64 character");
        return 0;
    }
}
