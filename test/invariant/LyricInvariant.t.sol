// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {LyricFixture, Lyric, SoundMock} from "../LyricFixture.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

contract LyricHandler is Test {
    Lyric public immutable nft;
    SoundMock public immutable sound;
    address[4] public actors;
    uint256 public minted;
    uint256 public paidOut;
    uint256 public holderIndex;
    uint256 public composerIndex = 1;
    mapping(address => uint256) public expectedCredit;
    mapping(uint256 => address) public expectedOwner;
    mapping(uint256 => address) public expectedCreator;
    mapping(uint256 => bytes32) public expectedHash;
    mapping(uint256 => uint256) public expectedParent;
    uint256 internal constant FEE = 0.005 ether;

    constructor(Lyric target, SoundMock source) {
        nft = target;
        sound = source;
        actors = [makeAddr("invariant-a"), makeAddr("invariant-b"), makeAddr("invariant-c"), nft.treasury()];
        sound.set(1, actors[0], actors[1]);
    }

    function mintStandalone(uint8 minter, uint64 seed) external {
        _mint(minter, seed, false);
    }

    function mintLinked(uint8 minter, uint64 seed) external {
        _mint(minter, seed, true);
    }

    function _mint(uint8 minter, uint64 seed, bool linked) private {
        if (minted == nft.MAX_SUPPLY()) return;
        Lyric.LyricCellInput memory p;
        p.title = string.concat("Invariant ", Strings.toString(minted), " / ", Strings.toString(seed));
        p.artist = "Stateful original";
        p.sourceKind = uint8(seed % 4);
        p.totalBeats = uint16(1 + seed % 1024);
        p.slices = new Lyric.LyricSlice[](1);
        p.slices[0] = Lyric.LyricSlice(
            0,
            p.totalBeats,
            0,
            100,
            0,
            200000,
            uint8(1 + seed % 16),
            uint16(1 + seed % 256),
            uint8(seed % 7),
            "A stateful test cell"
        );
        address actor = actors[minter % 4];
        vm.deal(actor, FEE);
        vm.prank(actor);
        uint256 id = nft.mintLyricCell{value: FEE}(linked ? 1 : 0, p);
        ++minted;
        assertEq(id, minted);
        expectedOwner[id] = actor;
        expectedCreator[id] = actor;
        expectedHash[id] = keccak256(abi.encode(p));
        expectedParent[id] = linked ? 1 : 0;
        if (linked) {
            expectedCredit[actors[holderIndex]] += 0.0035 ether;
            expectedCredit[actors[composerIndex]] += 0.00075 ether;
            expectedCredit[actors[3]] += 0.00075 ether;
        } else {
            expectedCredit[actors[3]] += FEE;
        }
    }

    function changeSoundHolderAndComposer(uint8 holder, uint8 composer) external {
        holderIndex = holder % 4;
        composerIndex = composer % 4;
        sound.set(1, actors[holderIndex], actors[composerIndex]);
    }

    function withdraw(uint8 index) external {
        address payee = actors[index % 4];
        uint256 amount = expectedCredit[payee];
        if (amount == 0) return;
        uint256 beforeBalance = payee.balance;
        vm.prank(payee);
        nft.withdraw();
        expectedCredit[payee] = 0;
        paidOut += amount;
        assertEq(payee.balance, beforeBalance + amount);
    }

    function transferLyric(uint256 seed, uint8 recipient) external {
        if (minted == 0) return;
        uint256 id = seed % minted + 1;
        address from = expectedOwner[id];
        address to = actors[recipient % 4];
        vm.prank(from);
        nft.safeTransferFrom(from, to, id);
        expectedOwner[id] = to;
    }

    function approveAndTransferLyric(uint256 seed, uint8 recipient, uint8 operator) external {
        if (minted == 0) return;
        uint256 id = seed % minted + 1;
        address from = expectedOwner[id];
        address to = actors[recipient % 4];
        address spender = actors[operator % 4];
        vm.prank(from);
        nft.approve(spender, id);
        vm.prank(spender);
        nft.transferFrom(from, to, id);
        expectedOwner[id] = to;
        assertEq(nft.getApproved(id), address(0));
    }

    function attemptDuplicate(uint256 seed, uint8 minter) external {
        if (minted == 0) return;
        uint256 id = seed % minted + 1;
        Lyric.LyricCellInput memory p = nft.scaffold(id);
        address actor = actors[minter % 4];
        vm.deal(actor, FEE);
        vm.prank(actor);
        (bool success, bytes memory result) = address(nft).call{value: FEE}(abi.encodeCall(nft.mintLyricCell, (1, p)));
        assertFalse(success);
        assertEq(result, abi.encodeWithSelector(Lyric.DuplicateScaffold.selector));
    }
}

contract LyricInvariantTest is LyricFixture {
    LyricHandler internal handler;

    function setUp() public override {
        super.setUp();
        handler = new LyricHandler(nft, sound);
        bytes4[] memory selectors = new bytes4[](7);
        selectors[0] = handler.mintStandalone.selector;
        selectors[1] = handler.mintLinked.selector;
        selectors[2] = handler.changeSoundHolderAndComposer.selector;
        selectors[3] = handler.withdraw.selector;
        selectors[4] = handler.transferLyric.selector;
        selectors[5] = handler.approveAndTransferLyric.selector;
        selectors[6] = handler.attemptDuplicate.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    function invariantCreditsAndConservation() public view {
        uint256 total;
        for (uint256 i; i < 4; ++i) {
            address payee = handler.actors(i);
            uint256 expected = handler.expectedCredit(payee);
            assertEq(nft.pendingWithdrawals(payee), expected);
            total += expected;
        }
        assertEq(nft.totalPendingWithdrawals(), total);
        assertEq(address(nft).balance, total);
        assertEq(total + handler.paidOut(), handler.minted() * FEE);
    }

    function invariantIdentitySupplyOwnershipAndNoDataMutation() public view {
        uint256 supply = handler.minted();
        assertEq(nft.totalSupply(), supply);
        assertLe(supply, nft.MAX_SUPPLY());
        uint256[4] memory balances;
        for (uint256 id = 1; id <= supply; ++id) {
            address owner = handler.expectedOwner(id);
            assertEq(nft.ownerOf(id), owner);
            assertEq(nft.creatorOf(id), handler.expectedCreator(id));
            assertEq(nft.scaffoldHashOf(id), handler.expectedHash(id));
            assertEq(nft.soundTokenIdOf(id), handler.expectedParent(id));
            assertTrue(nft.scaffoldClaimed(handler.expectedHash(id)));
            assertEq(keccak256(abi.encode(nft.scaffold(id))), handler.expectedHash(id));
            for (uint256 j; j < 4; ++j) {
                if (owner == handler.actors(j)) ++balances[j];
            }
        }
        for (uint256 i; i < 4; ++i) {
            assertEq(nft.balanceOf(handler.actors(i)), balances[i]);
        }
    }
}
