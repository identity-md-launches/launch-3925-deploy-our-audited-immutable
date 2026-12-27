// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "@openzeppelin/contracts/interfaces/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {LyricMetadata} from "./LyricMetadata.sol";

interface IPlaneSoundNFT {
    function ownerOf(uint256 tokenId) external view returns (address);
    function creatorOf(uint256 tokenId) external view returns (address);
}

/// @notice Immutable, one-per-scaffold Lyric-Cell editions. IDs start at one.
/// @dev No owner, configuration, mint privilege, burn, pause or upgrade entry point.
contract PlaneLyricCellNFT is ERC721, IERC2981, IERC4906, ReentrancyGuard {
    uint256 public constant MAX_SUPPLY = 10_000;
    uint256 public constant MINT_FEE = 0.005 ether;
    uint256 public constant HOLDER_BPS = 7_000;
    uint256 public constant COMPOSER_BPS = 1_500;
    uint256 public constant ROYALTY_BPS = 200;
    uint256 public constant FRAME_RATE = 27;
    uint256 public constant SAMPLE_RATE = 54_000;

    IPlaneSoundNFT public immutable soundNFT;
    address public immutable treasury;

    /// @dev Declaration order is part of the canonical ABI scaffold commitment.
    struct LyricSlice {
        uint16 beatStart;
        uint16 beatEnd;
        uint32 frameStart;
        uint32 frameEnd;
        uint64 sampleStart;
        uint64 sampleEnd;
        uint8 cellCount;
        uint16 eventCount;
        uint8 voice;
        string lyricLine;
    }

    struct LyricCellInput {
        string title;
        string artist;
        uint8 sourceKind;
        string scaffoldCid;
        uint16 totalBeats;
        LyricSlice[] slices;
    }

    uint256 public totalSupply;
    uint256 public totalPendingWithdrawals;
    mapping(bytes32 scaffoldHash => bool) public scaffoldClaimed;
    mapping(uint256 tokenId => bytes32) public scaffoldHashOf;
    mapping(uint256 tokenId => uint256) public soundTokenIdOf;
    mapping(uint256 tokenId => address) public creatorOf;
    mapping(address payee => uint256) public pendingWithdrawals;
    mapping(uint256 tokenId => LyricCellInput) private _scaffolds;

    error IncorrectFee();
    error SoldOut();
    error DuplicateScaffold();
    error InvalidTitle();
    error InvalidArtist();
    error InvalidSourceKind();
    error InvalidCid();
    error InvalidTotalBeats();
    error InvalidSliceCount();
    error InvalidSlice(uint256 index);
    error InvalidSoundToken(uint256 soundTokenId);
    error InvalidSoundCreator(uint256 soundTokenId);
    error NoPayments();
    error WithdrawalFailed();

    event LyricCellMinted(
        uint256 indexed tokenId, address indexed creator, bytes32 indexed scaffoldHash, uint256 soundTokenId
    );
    event PaymentCredited(address indexed payee, uint256 amount);
    event Withdrawn(address indexed payee, uint256 amount);

    constructor() ERC721("Plane Sound Lyric Cells", "PLNLYR") {
        soundNFT = IPlaneSoundNFT(0x7e84608894f8e5138611166845c68C63F5d9B6f5);
        treasury = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    }

    /// @notice Exactly MINT_FEE. Zero parent means standalone; otherwise a live parent is required.
    /// @dev Snapshots payees at mint; later parent transfers do not move existing credits.
    function mintLyricCell(uint256 soundTokenId, LyricCellInput calldata input)
        external
        payable
        nonReentrant
        returns (uint256 tokenId)
    {
        if (msg.value != MINT_FEE) revert IncorrectFee();
        if (totalSupply >= MAX_SUPPLY) revert SoldOut();
        bytes32 hash = scaffoldHash(input);
        if (scaffoldClaimed[hash]) revert DuplicateScaffold();

        address holder;
        address composer;
        if (soundTokenId != 0) {
            try soundNFT.ownerOf(soundTokenId) returns (address owner) {
                holder = owner;
            } catch {
                revert InvalidSoundToken(soundTokenId);
            }
            if (holder == address(0)) revert InvalidSoundToken(soundTokenId);
            try soundNFT.creatorOf(soundTokenId) returns (address creator) {
                composer = creator;
            } catch {
                revert InvalidSoundCreator(soundTokenId);
            }
            if (composer == address(0)) revert InvalidSoundCreator(soundTokenId);
        }

        tokenId = ++totalSupply;
        scaffoldClaimed[hash] = true;
        scaffoldHashOf[tokenId] = hash;
        soundTokenIdOf[tokenId] = soundTokenId;
        creatorOf[tokenId] = msg.sender;
        _scaffolds[tokenId] = input;

        totalPendingWithdrawals += msg.value;
        if (soundTokenId == 0) {
            _credit(treasury, msg.value);
        } else {
            uint256 holderShare = msg.value * HOLDER_BPS / 10_000;
            uint256 composerShare = msg.value * COMPOSER_BPS / 10_000;
            _credit(holder, holderShare);
            _credit(composer, composerShare);
            _credit(treasury, msg.value - holderShare - composerShare);
        }
        emit LyricCellMinted(tokenId, msg.sender, hash, soundTokenId);
        // Supply, identity, complete data and all payment effects precede the receiver callback.
        _safeMint(msg.sender, tokenId);
    }

    /// @notice Withdraw only the caller's credit, to the caller. A refusal rolls back this withdrawal.
    function withdraw() external nonReentrant {
        uint256 amount = pendingWithdrawals[msg.sender];
        if (amount == 0) revert NoPayments();
        pendingWithdrawals[msg.sender] = 0;
        totalPendingWithdrawals -= amount;
        emit Withdrawn(msg.sender, amount);
        (bool success,) = msg.sender.call{value: amount}("");
        if (!success) revert WithdrawalFailed();
    }

    /// @notice Validates then commits the typed input, independent of calldata layout and parent link.
    function scaffoldHash(LyricCellInput calldata input) public pure returns (bytes32) {
        if (!_safeAscii(bytes(input.title), 64)) revert InvalidTitle();
        if (!_safeAscii(bytes(input.artist), 48)) revert InvalidArtist();
        if (input.sourceKind > 3) revert InvalidSourceKind();
        if (!_validCid(bytes(input.scaffoldCid))) revert InvalidCid();
        if (input.totalBeats == 0 || input.totalBeats > 1024) revert InvalidTotalBeats();
        if (input.slices.length == 0 || input.slices.length > 8) revert InvalidSliceCount();
        for (uint256 i; i < input.slices.length; ++i) {
            LyricSlice calldata s = input.slices[i];
            if (
                s.beatStart >= s.beatEnd || s.beatEnd > input.totalBeats || s.frameStart >= s.frameEnd
                    || s.sampleStart >= s.sampleEnd || s.cellCount == 0 || s.cellCount > 16 || s.eventCount == 0
                    || s.eventCount > 256 || s.voice > 6 || !_safeAscii(bytes(s.lyricLine), 96)
            ) revert InvalidSlice(i);
        }
        return keccak256(abi.encode(input));
    }

    function scaffold(uint256 tokenId) external view returns (LyricCellInput memory) {
        _requireOwned(tokenId);
        return _scaffolds[tokenId];
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return LyricMetadata.render(tokenId, soundTokenIdOf[tokenId], scaffoldHashOf[tokenId], _scaffolds[tokenId]);
    }

    /// @dev Every secondary royalty goes to the immutable treasury, including unknown token IDs.
    function royaltyInfo(uint256, uint256 salePrice) external view override returns (address, uint256) {
        // Division avoids overflow even for the full uint256 sale-price range. 200 / 10000 == 1 / 50.
        return (treasury, salePrice / 50);
    }

    /// @dev Metadata is immutable. ERC-4906 update events are therefore never needed.
    function supportsInterface(bytes4 interfaceId) public view override(ERC721, IERC165) returns (bool) {
        return
            interfaceId == 0x49064906 || interfaceId == type(IERC2981).interfaceId
                || super.supportsInterface(interfaceId);
    }

    function _credit(address payee, uint256 amount) private {
        // Add, never assign: holder, composer, treasury and minter may be the same address.
        pendingWithdrawals[payee] += amount;
        emit PaymentCredited(payee, amount);
    }

    function _safeAscii(bytes calldata value, uint256 limit) private pure returns (bool) {
        if (value.length == 0 || value.length > limit) return false;
        for (uint256 i; i < value.length; ++i) {
            bytes1 c = value[i];
            if (c < 0x20 || c > 0x7e || c == "<" || c == ">" || c == '"' || c == "'" || c == "\\") return false;
        }
        return true;
    }

    /// @dev One optional base32 (uniform case) or base58btc path component, as in PlaneSoundNFT.
    /// Alphabet validation does not assert a CID codec or resolve any content.
    function _validCid(bytes calldata value) private pure returns (bool) {
        if (value.length > 96) return false;
        bool lower32 = true;
        bool upper32 = true;
        bool base58 = true;
        for (uint256 i; i < value.length; ++i) {
            bytes1 c = value[i];
            bool upper = c >= "A" && c <= "Z";
            bool lower = c >= "a" && c <= "z";
            bool digit32 = c >= "2" && c <= "7";
            lower32 = lower32 && (lower || digit32);
            upper32 = upper32 && (upper || digit32);
            base58 = base58 && ((c >= "1" && c <= "9") || (upper && c != "I" && c != "O") || (lower && c != "l"));
            if (!lower32 && !upper32 && !base58) return false;
        }
        return true;
    }
}
