// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PlaneLyricCellNFT as Lyric, IPlaneSoundNFT} from "../src/PlaneLyricCellNFT.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

contract SoundMock is IPlaneSoundNFT {
    mapping(uint256 => address) public owners;
    mapping(uint256 => address) public creators;
    bool public ownerReverts;
    bool public creatorReverts;

    function set(uint256 id, address owner, address creator) external {
        owners[id] = owner;
        creators[id] = creator;
    }

    function fail(bool owner, bool creator) external {
        ownerReverts = owner;
        creatorReverts = creator;
    }

    function ownerOf(uint256 id) external view returns (address) {
        require(!ownerReverts, "owner reverted");
        return owners[id];
    }

    function creatorOf(uint256 id) external view returns (address) {
        require(!creatorReverts, "creator reverted");
        return creators[id];
    }
}

/// @dev Standalone tests need only the deployed collection and funded actors.
abstract contract StandaloneFixture is Test {
    Lyric internal nft;
    address internal alice;
    address internal bob;
    address internal composer;
    address internal treasury;
    uint256 internal constant FEE = 0.005 ether;
    address internal constant SOUND = 0x7e84608894f8e5138611166845c68C63F5d9B6f5;

    function setUp() public virtual {
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        composer = makeAddr("composer");
        nft = new Lyric();
        treasury = nft.treasury();
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(composer, 100 ether);
    }

    function input() internal pure returns (Lyric.LyricCellInput memory p) {
        p.title = "An original cell study";
        p.artist = "Test composer";
        p.totalBeats = 64;
        p.slices = new Lyric.LyricSlice[](1);
        p.slices[0] = Lyric.LyricSlice({
            beatStart: 0,
            beatEnd: 16,
            frameStart: 0,
            frameEnd: 160,
            sampleStart: 0,
            sampleEnd: 320000,
            cellCount: 4,
            eventCount: 8,
            voice: 0,
            lyricLine: "A quiet test of light"
        });
    }

    function unique(uint256 seed) internal pure returns (Lyric.LyricCellInput memory p) {
        p = input();
        p.title = string.concat("Cell ", Strings.toString(seed % 10 ** 58));
    }

    function maximum() internal pure returns (Lyric.LyricCellInput memory p) {
        p.title = repeat("?", 64);
        p.artist = repeat("#", 48);
        p.scaffoldCid = repeat("a", 96);
        p.sourceKind = 3;
        p.totalBeats = 1024;
        p.slices = new Lyric.LyricSlice[](8);
        for (uint256 i; i < 8; ++i) {
            p.slices[i] = Lyric.LyricSlice({
                beatStart: 1023,
                beatEnd: 1024,
                frameStart: type(uint32).max - 1,
                frameEnd: type(uint32).max,
                sampleStart: type(uint64).max - 1,
                sampleEnd: type(uint64).max,
                cellCount: 16,
                eventCount: 256,
                voice: 6,
                lyricLine: repeat("%", 96)
            });
        }
    }

    function repeat(string memory c, uint256 count) internal pure returns (string memory) {
        bytes memory r = new bytes(count);
        for (uint256 i; i < count; ++i) {
            r[i] = bytes(c)[0];
        }
        return string(r);
    }

    function mint(address caller, uint256 parent, Lyric.LyricCellInput memory p) internal returns (uint256) {
        vm.prank(caller);
        return nft.mintLyricCell{value: FEE}(parent, p);
    }

    function assertEmpty() internal view {
        assertEq(nft.totalSupply(), 0);
        assertEq(nft.totalPendingWithdrawals(), 0);
        assertEq(address(nft).balance, 0);
    }
}

/// @dev The original unit suite also exercises synthetic dependency responses.
abstract contract LyricFixture is StandaloneFixture {
    SoundMock internal sound;

    function setUp() public virtual override {
        super.setUp();
        SoundMock implementation = new SoundMock();
        vm.etch(SOUND, address(implementation).code);
        sound = SoundMock(SOUND);
        sound.set(1, bob, composer);
    }
}
