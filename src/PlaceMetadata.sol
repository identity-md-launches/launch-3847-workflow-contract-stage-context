// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @dev Pure rendering code compiled into the PLACE collection.
abstract contract PlaceMetadata {
    bytes16 private constant HEX = "0123456789abcdef";
    bytes private constant BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    bytes1 private constant PADDING = "=";

    /// @dev The caller validates tokenId. Both public metadata views use these exact bytes.
    function _json(uint256 tokenId, address claimant) internal pure returns (bytes memory) {
        uint256 index = tokenId - 1;
        return bytes(
            string.concat(
                '{"name":"Place ',
                _decimal(tokenId),
                '","tile":"',
                _tile(index % 28),
                '","words":',
                _words(index),
                ',"$PLACE":1,"bound_key":',
                claimant == address(0) ? "null" : _quotedAddress(claimant),
                "}"
            )
        );
    }

    function _tile(uint256 piece) private pure returns (string memory) {
        if (piece < 5) return string.concat("aperiodic-0", _decimal(piece + 1));
        uint256 number = piece - 3;
        return string.concat(number < 10 ? "eintile-0" : "eintile-", _decimal(number));
    }

    function _words(uint256 index) private pure returns (string memory) {
        string[16] memory words = [
            "arc",
            "beam",
            "coil",
            "dart",
            "edge",
            "fold",
            "grid",
            "hat",
            "iris",
            "join",
            "kite",
            "loop",
            "mesh",
            "node",
            "orbit",
            "path"
        ];
        return string.concat('["', words[index >> 8], '","', words[(index >> 4) & 15], '","', words[index & 15], '"]');
    }

    function _decimal(uint256 value) private pure returns (string memory) {
        uint256 digits = 1;
        for (uint256 n = value; n >= 10; n /= 10) {
            ++digits;
        }
        bytes memory result = new bytes(digits);
        while (digits > 0) {
            result[--digits] = HEX[value % 10];
            value /= 10;
        }
        return string(result);
    }

    function _quotedAddress(address claimant) private pure returns (string memory) {
        bytes memory result = new bytes(40);
        uint160 value = uint160(claimant);
        for (uint256 i = result.length; i > 0; --i) {
            result[i - 1] = HEX[value & 15];
            value >>= 4;
        }
        return string.concat('"0x', string(result), '"');
    }

    /// @dev Encode one 24-bit block at a time, padding a partial final block with '='.
    function _base64(bytes memory input) internal pure returns (string memory) {
        bytes memory table = BASE64;
        uint256 groups = (input.length + 2) / 3;
        bytes memory output = new bytes(groups * 4);
        uint256 j = 0;
        for (uint256 i = 0; i < input.length; i += 3) {
            uint256 block24 = uint256(uint8(input[i])) << 16;
            if (i + 1 < input.length) block24 |= uint256(uint8(input[i + 1])) << 8;
            if (i + 2 < input.length) block24 |= uint8(input[i + 2]);

            output[j++] = table[block24 >> 18];
            output[j++] = table[(block24 >> 12) & 63];
            output[j++] = i + 1 < input.length ? table[(block24 >> 6) & 63] : PADDING;
            output[j++] = i + 2 < input.length ? table[block24 & 63] : PADDING;
        }
        return string(output);
    }
}
