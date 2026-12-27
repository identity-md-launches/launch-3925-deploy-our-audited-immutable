// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PlaneLyricCellNFT as Lyric} from "../../src/PlaneLyricCellNFT.sol";
import {MainnetFixture, ILiveSound} from "../MainnetIntegration.t.sol";

/// @dev Actor 0 creates the parent on the fork. Actor 3 is always the treasury.
/// Each wallet has a fixed opening balance. No operation tops it back up.
contract SettlementHandler is Test {
    Lyric private immutable nft;
    uint256 private immutable parent;
    uint256 private constant FEE = 0.005 ether;
    address[4] private actors;
    address private holder;
    uint256 private editions;

    struct WalletLedger {
        uint256 opening;
        uint256 spent;
        uint256 earned;
        uint256 collected;
    }

    mapping(address => WalletLedger) private accounts;

    constructor(Lyric target, uint256 soundId, address[4] memory wallets) {
        nft = target;
        parent = soundId;
        actors = wallets;
        holder = wallets[0];
        for (uint256 i; i < wallets.length; ++i) {
            address actor = wallets[i];
            vm.deal(actor, actor.balance + 1 ether);
            accounts[actor].opening = actor.balance;
        }
        // This contract can pay, but cannot receive a safe mint.
        vm.deal(address(this), FEE);
    }

    function _nextEdition() private view returns (Lyric.LyricCellInput memory p) {
        p.title = string.concat("Settlement ", vm.toString(editions + 1));
        p.artist = "Ensemble";
        p.totalBeats = 1;
        p.slices = new Lyric.LyricSlice[](1);
        p.slices[0] = Lyric.LyricSlice(0, 1, 0, 27, 0, 54000, 1, 1, 0, "One beat");
    }

    function mint(uint8 buyerSeed, bool linked) external {
        address buyer = actors[buyerSeed % actors.length];
        uint256 soundId = linked ? parent : 0;
        Lyric.LyricCellInput memory p = _nextEdition();
        vm.prank(buyer);
        uint256 id = nft.mintLyricCell{value: FEE}(soundId, p);
        ++editions;
        assertEq(id, editions);
        assertEq(nft.ownerOf(id), buyer);
        assertEq(nft.soundTokenIdOf(id), soundId);
        accounts[buyer].spent += FEE;
        if (soundId == 0) {
            accounts[actors[3]].earned += FEE;
        } else {
            accounts[holder].earned += 0.0035 ether;
            accounts[actors[0]].earned += 0.00075 ether;
            accounts[actors[3]].earned += 0.00075 ether;
        }
    }

    function rejectMint(bool linked) external {
        Lyric.LyricCellInput memory p = _nextEdition();
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(this)));
        nft.mintLyricCell{value: FEE}(linked ? parent : 0, p);
        assertEq(address(this).balance, FEE);
        assertFalse(nft.scaffoldClaimed(keccak256(abi.encode(p))));
        assertEq(nft.creatorOf(editions + 1), address(0));
    }

    function moveParent(uint8 recipient) external {
        address next = actors[recipient % actors.length];
        ILiveSound live = ILiveSound(address(nft.soundNFT()));
        vm.prank(holder);
        live.transferFrom(holder, next, parent);
        holder = next;
        assertEq(live.ownerOf(parent), holder);
        assertEq(live.creatorOf(parent), actors[0]);
    }

    function moveEdition(uint256 seed, uint8 recipient) external {
        uint256 id = 1 + seed % editions;
        address owner = nft.ownerOf(id);
        address next = actors[recipient % actors.length];
        vm.prank(owner);
        nft.safeTransferFrom(owner, next, id);
        assertEq(nft.ownerOf(id), next);
    }

    function collect(uint8 payeeSeed) external {
        address payee = actors[payeeSeed % actors.length];
        WalletLedger storage account = accounts[payee];
        if (account.earned == account.collected) {
            vm.expectRevert(Lyric.NoPayments.selector);
        }
        vm.prank(payee);
        nft.withdraw();
        account.collected = account.earned;
    }

    function checkSettlement(uint256 initialBalance) external view {
        uint256 pending;
        uint256 received;
        uint256 tokens;
        for (uint256 i; i < actors.length; ++i) {
            address actor = actors[i];
            WalletLedger memory account = accounts[actor];
            uint256 owed = account.earned - account.collected;
            assertEq(nft.pendingWithdrawals(actor), owed, "incorrect share");
            assertEq(actor.balance + account.spent, account.opening + account.collected, "wallet cash flow");
            pending += owed;
            received += account.collected;
            tokens += nft.balanceOf(actor);
        }
        assertEq(tokens, editions);
        assertEq(nft.totalSupply(), editions);
        assertEq(pending + received, editions * FEE);
        assertEq(nft.totalPendingWithdrawals(), pending);
        assertEq(address(nft).balance, initialBalance + pending);
    }
}

abstract contract SettlementChecks is Test {
    SettlementHandler private handler;
    uint256 private openingBalance;
    Lyric private target;

    function _start(Lyric collection, uint256 parent, address[4] memory actors) internal {
        target = collection;
        openingBalance = address(collection).balance;
        handler = new SettlementHandler(collection, parent, actors);
        // Seed an edition and real liabilities before the very first random operation.
        handler.mint(2, true);
        bytes4[] memory selectors = new bytes4[](parent == 0 ? 4 : 5);
        selectors[0] = handler.mint.selector;
        selectors[1] = handler.collect.selector;
        selectors[2] = handler.rejectMint.selector;
        selectors[3] = handler.moveEdition.selector;
        if (parent != 0) selectors[4] = handler.moveParent.selector;
        targetContract(address(handler));
        targetSelector(FuzzSelector(address(handler), selectors));
        // Keep the fuzzer's transaction gas accounting separate from all four wallets.
        targetSender(makeAddr("settlement-driver"));
    }

    function invariant_walletBalancesMatchMintsAndCollections() public view {
        handler.checkSettlement(openingBalance);
    }

    function afterInvariant() public {
        for (uint8 i; i < 4; ++i) {
            handler.collect(i);
        }
        handler.checkSettlement(openingBalance);
        assertEq(target.totalPendingWithdrawals(), 0);
        assertEq(address(target).balance, openingBalance);
    }
}

contract StandaloneSettlementInvariantTest is SettlementChecks {
    function setUp() public {
        Lyric collection = new Lyric();
        _start(collection, 0, [makeAddr("solo"), makeAddr("duet"), makeAddr("trio"), collection.treasury()]);
    }
}

contract MainnetSettlementInvariantTest is MainnetFixture, SettlementChecks {
    function setUp() public override {
        super.setUp();
        uint256 parent = _mintSound();
        assertGt(parent, 0);
        assertEq(live.creatorOf(parent), writer);
        assertEq(live.ownerOf(parent), writer);
        _start(nft, parent, [writer, holder, minter, TREASURY]);
    }
}
