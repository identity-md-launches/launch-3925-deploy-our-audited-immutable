// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PlaneLyricCellNFT as Lyric} from "../src/PlaneLyricCellNFT.sol";

/// @dev The exact ABI from the baseline commit c33ac768. Never sends a real transaction.
interface ILiveSound {
    struct SoundLayer {
        uint8 voice;
        uint16 gainBps;
        int16 panBps;
        int8 octave;
        int16 detuneCents;
        uint8 pulses;
        int8 rotation;
        uint8 direction;
        uint16 durationCentiBeats;
        bool respond;
        bool muted;
        int8[] melody;
    }

    struct SoundWorldInput {
        string name;
        uint8 scale;
        int16 rootCents;
        uint16 speedBps;
        bool boardEnabled;
        uint32 epoch;
        bytes32 bundleHash;
        string bundleCid;
        SoundLayer[] layers;
    }
    function mintSoundWorld(SoundWorldInput calldata input) external payable returns (uint256);
    function transferFrom(address from, address to, uint256 tokenId) external;
    function ownerOf(uint256 tokenId) external view returns (address);
    function creatorOf(uint256 tokenId) external view returns (address);
    function totalSupply() external view returns (uint256);
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function treasury() external view returns (address);
    function MINT_FEE() external view returns (uint256);
}

contract MainnetRefusingPayee {
    function claim(Lyric nft) external {
        nft.withdraw();
    }

    receive() external payable {
        revert("payment refused");
    }
}

/// @dev Shared by tests using the unmodified parent at Ethereum block 26,716,496.
abstract contract MainnetFixture is Test {
    address internal constant SOUND = 0x7e84608894f8e5138611166845c68C63F5d9B6f5;
    address internal constant TREASURY = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    bytes32 internal constant SOUND_CODE_HASH = 0x69634aa5eb5af98f2f8f55fb72638d2f491dcae060d507414b2244aaa4bf5272;
    uint256 internal constant FEE = 0.005 ether;
    ILiveSound internal live = ILiveSound(SOUND);
    Lyric internal nft;
    address internal writer;
    address internal holder;
    address internal minter;
    uint256 internal initialNftBalance;

    function setUp() public virtual {
        if (block.chainid == 31337) {
            vm.skip(true, "requires Ethereum mainnet fork at block 26716496");
            return;
        }
        require(block.chainid == 1, "wrong fork chain");
        require(block.number == 26_716_496, "use pinned mainnet block 26716496");
        require(SOUND.code.length != 0, "fork missing live dependency");
        require(SOUND.codehash == SOUND_CODE_HASH, "live dependency code mismatch");
        nft = new Lyric();
        initialNftBalance = address(nft).balance;
        writer = makeAddr("fork-composer");
        holder = makeAddr("fork-holder");
        minter = makeAddr("fork-lyric-minter");
        vm.deal(writer, 1 ether);
        vm.deal(minter, 1 ether);
    }

    function _scaffold(string memory title) internal pure returns (Lyric.LyricCellInput memory p) {
        p.title = title;
        p.artist = "Original fork exercise";
        p.totalBeats = 64;
        p.slices = new Lyric.LyricSlice[](1);
        p.slices[0] = Lyric.LyricSlice(0, 16, 0, 160, 0, 320000, 4, 8, 0, "An original integration test");
    }

    function _mintSound() internal returns (uint256 id) {
        ILiveSound.SoundWorldInput memory p;
        p.name = "Original integration study";
        p.speedBps = 1000;
        p.layers = new ILiveSound.SoundLayer[](1);
        p.layers[0].gainBps = 1000;
        p.layers[0].pulses = 1;
        p.layers[0].durationCentiBeats = 100;
        // A single repeated scale degree is a basic exercise, not a reconstruction of music.
        p.layers[0].melody = new int8[](1);
        vm.prank(writer);
        id = live.mintSoundWorld{value: FEE}(p);
    }
}

/// @notice Run explicitly with forge test --match-contract MainnetIntegrationTest --fork-url ... --fork-block-number ...
/// Default offline verification explicitly skips these tests rather than contacting an RPC.
contract MainnetIntegrationTest is MainnetFixture {
    function testForkLiveBaselineAndStandalone() public {
        assertEq(live.name(), "Tiled Planes Sound World");
        assertEq(live.symbol(), "PLNSND");
        assertEq(address(nft.soundNFT()), SOUND);
        assertEq(nft.HOLDER_BPS(), 7000);
        assertEq(nft.COMPOSER_BPS(), 1500);
        assertEq(live.treasury(), TREASURY);
        assertEq(live.MINT_FEE(), FEE);
        assertEq(live.totalSupply(), 0);
        assertEq(SOUND.code.length, 20_962);
        assertEq(nft.treasury(), TREASURY);
        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(0, _scaffold("Standalone fork study"));
        assertEq(nft.pendingWithdrawals(nft.treasury()), FEE);
        (address royaltyReceiver, uint256 royalty) = nft.royaltyInfo(1, 1 ether);
        assertEq(royaltyReceiver, TREASURY);
        assertEq(royalty, 0.02 ether);
    }

    function testForkLinkedMintUsesLiveOwnerAndCreatorAfterTransfer() public {
        uint256 id = _mintSound();
        assertEq(live.ownerOf(id), writer);
        assertEq(live.creatorOf(id), writer);
        vm.prank(writer);
        live.transferFrom(writer, holder, id);
        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(id, _scaffold("Linked fork study"));
        assertEq(nft.soundTokenIdOf(1), id);
        assertEq(nft.pendingWithdrawals(holder), 0.0035 ether);
        assertEq(nft.pendingWithdrawals(writer), 0.00075 ether);
        assertEq(nft.pendingWithdrawals(nft.treasury()), 0.00075 ether);
        assertEq(address(nft).balance, initialNftBalance + FEE);
        vm.prank(holder);
        live.transferFrom(holder, writer, id);
        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(id, _scaffold("Second linked fork study"));
        assertEq(nft.pendingWithdrawals(holder), 0.0035 ether);
        assertEq(nft.pendingWithdrawals(writer), 0.005 ether);
        uint256 holderBalanceBefore = holder.balance;
        vm.prank(holder);
        nft.withdraw();
        assertEq(holder.balance, holderBalanceBefore + 0.0035 ether);
        assertEq(nft.totalPendingWithdrawals() + initialNftBalance, address(nft).balance);
        (bool success,) = address(nft).staticcall{gas: 16_769_999}(abi.encodeCall(nft.tokenURI, (1)));
        assertTrue(success);
    }

    function testForkRefusingHolderCannotBlockMintOrOtherWithdrawals() public {
        uint256 id = _mintSound();
        MainnetRefusingPayee refusing = new MainnetRefusingPayee();
        vm.prank(writer);
        live.transferFrom(writer, address(refusing), id);
        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(id, _scaffold("Refusing holder study"));
        vm.expectRevert(Lyric.WithdrawalFailed.selector);
        refusing.claim(nft);
        assertEq(nft.pendingWithdrawals(address(refusing)), 0.0035 ether);
        vm.prank(writer);
        nft.withdraw();
        vm.prank(TREASURY);
        nft.withdraw();
        assertEq(nft.totalPendingWithdrawals(), 0.0035 ether);
        assertEq(address(nft).balance, initialNftBalance + 0.0035 ether);
    }

    function testForkTreasuryParentCreatorAliasConservesFees() public {
        writer = TREASURY;
        vm.deal(writer, writer.balance + FEE);
        uint256 parent = _mintSound();
        vm.prank(writer);
        live.transferFrom(writer, holder, parent);
        vm.prank(minter);
        nft.mintLyricCell{value: FEE}(parent, _scaffold("Treasury creator study"));
        assertEq(nft.pendingWithdrawals(holder), 0.0035 ether);
        assertEq(nft.pendingWithdrawals(TREASURY), 0.0015 ether);
        vm.prank(holder);
        nft.withdraw();
        vm.prank(TREASURY);
        nft.withdraw();
        assertEq(nft.totalPendingWithdrawals(), 0);
        assertEq(address(nft).balance, initialNftBalance);
    }

    function testForkMissingParentRevertsWithoutCredits() public {
        uint256 missingId = live.totalSupply() + 1;
        vm.prank(minter);
        vm.expectRevert(abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, missingId));
        nft.mintLyricCell{value: FEE}(missingId, _scaffold("Missing fork study"));
        assertEq(nft.totalSupply(), 0);
        assertEq(address(nft).balance, initialNftBalance);
    }
}
