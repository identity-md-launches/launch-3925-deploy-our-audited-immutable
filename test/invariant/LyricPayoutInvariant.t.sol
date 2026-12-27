// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {LyricFixture, Lyric, SoundMock, IERC721Receiver} from "../LyricFixture.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @dev A payee that can be told to refuse ETH, and that accepts NFTs so it can also mint.
contract SwitchablePayee is IERC721Receiver {
    bool public refusing = true;

    function setRefusing(bool value) external {
        refusing = value;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {
        require(!refusing, "refused");
    }
}

/// @dev Drives mints across several live parents, a payee that refuses ETH, every rejected-mint path,
///      withdrawals by credited and uncredited callers, and ETH forced into the contract.
///      Ghost state is computed from the brief's split (7,000 / 1,500 / 1,500 + dust), not read back.
contract LyricPayoutHandler is Test {
    Lyric public immutable nft;
    SoundMock public immutable sound;
    SwitchablePayee public immutable switcher;
    address[5] public actors;
    uint256 internal constant FEE = 0.005 ether;
    uint256 internal constant PARENTS = 3;

    uint256 public minted;
    uint256 public totalWithdrawn;
    uint256 public forced;
    uint256 public rejectedAttempts;
    mapping(address => uint256) public credited;
    mapping(address => uint256) public withdrawn;
    mapping(uint256 => address) public ownerOfToken;
    bytes32[] public hashes;

    constructor(Lyric target, SoundMock source) {
        nft = target;
        sound = source;
        switcher = new SwitchablePayee();
        actors = [makeAddr("payout-a"), makeAddr("payout-b"), makeAddr("payout-c"), address(switcher), nft.treasury()];
        for (uint256 i = 1; i <= PARENTS; ++i) {
            sound.set(i, actors[i % 5], actors[(i + 1) % 5]);
        }
    }

    function actorCount() external pure returns (uint256) {
        return 5;
    }

    function _scaffold(uint256 seed) private view returns (Lyric.LyricCellInput memory p) {
        p.title = string.concat("Payout ", Strings.toString(minted), "-", Strings.toString(seed % 1e12));
        p.artist = "Invariant author";
        p.sourceKind = uint8(seed % 4);
        p.totalBeats = uint16(1 + seed % 1024);
        p.slices = new Lyric.LyricSlice[](1 + seed % 8);
        for (uint256 i; i < p.slices.length; ++i) {
            p.slices[i] = Lyric.LyricSlice(
                0, p.totalBeats, 0, 27, 0, 54000, uint8(1 + (seed >> i) % 16), 1, uint8(i % 7), "cell line"
            );
        }
    }

    function _snapshotOk() private view {
        assertEq(nft.totalSupply(), minted, "supply moved on a rejected call");
        assertEq(nft.totalPendingWithdrawals() + totalWithdrawn, minted * FEE, "credits moved on a rejected call");
    }

    function mint(uint8 minterSeed, uint8 parentSeed, uint256 seed) external {
        if (minted == nft.MAX_SUPPLY()) return;
        uint256 parent = parentSeed % (PARENTS + 1);
        address minter = actors[minterSeed % 5];
        Lyric.LyricCellInput memory p = _scaffold(seed);
        address holder;
        address composer;
        if (parent != 0) {
            holder = sound.owners(parent);
            composer = sound.creators(parent);
        }
        vm.deal(minter, minter.balance + FEE);
        vm.prank(minter);
        uint256 id = nft.mintLyricCell{value: FEE}(parent, p);
        ++minted;
        assertEq(id, minted, "ids are sequential from one");
        ownerOfToken[id] = minter;
        hashes.push(keccak256(abi.encode(p)));
        if (parent == 0) {
            credited[nft.treasury()] += FEE;
        } else {
            uint256 h = FEE * 7_000 / 10_000;
            uint256 c = FEE * 1_500 / 10_000;
            credited[holder] += h;
            credited[composer] += c;
            credited[nft.treasury()] += FEE - h - c;
        }
    }

    function mintWrongFee(uint8 minterSeed, uint256 value) external {
        value = bound(value, 0, 1 ether);
        if (value == FEE) value = FEE + 1;
        address minter = actors[minterSeed % 5];
        vm.deal(minter, minter.balance + value);
        vm.prank(minter);
        try nft.mintLyricCell{value: value}(0, _scaffold(value)) {
            revert("wrong fee accepted");
        } catch (bytes memory reason) {
            assertEq(reason, abi.encodeWithSelector(Lyric.IncorrectFee.selector));
        }
        ++rejectedAttempts;
        _snapshotOk();
    }

    function mintUnknownParent(uint8 minterSeed, uint256 parent, uint256 seed) external {
        parent = bound(parent, PARENTS + 1, type(uint256).max);
        address minter = actors[minterSeed % 5];
        vm.deal(minter, minter.balance + FEE);
        vm.prank(minter);
        try nft.mintLyricCell{value: FEE}(parent, _scaffold(seed)) {
            revert("unknown parent accepted");
        } catch (bytes memory reason) {
            assertEq(reason, abi.encodeWithSelector(Lyric.InvalidSoundToken.selector, parent));
        }
        ++rejectedAttempts;
        _snapshotOk();
    }

    function mintDuplicate(uint8 minterSeed, uint8 parentSeed, uint256 which) external {
        if (minted == 0) return;
        uint256 id = which % minted + 1;
        Lyric.LyricCellInput memory p = nft.scaffold(id);
        address minter = actors[minterSeed % 5];
        vm.deal(minter, minter.balance + FEE);
        vm.prank(minter);
        try nft.mintLyricCell{value: FEE}(parentSeed % (PARENTS + 1), p) {
            revert("duplicate accepted");
        } catch (bytes memory reason) {
            assertEq(reason, abi.encodeWithSelector(Lyric.DuplicateScaffold.selector));
        }
        ++rejectedAttempts;
        _snapshotOk();
    }

    function withdraw(uint8 actorSeed) external {
        address payee = actors[actorSeed % 5];
        uint256 owed = credited[payee] - withdrawn[payee];
        uint256 before = payee.balance;
        vm.prank(payee);
        try nft.withdraw() {
            assertGt(owed, 0, "withdraw succeeded with nothing owed");
            assertFalse(payee == address(switcher) && switcher.refusing(), "refusing payee was paid");
            withdrawn[payee] += owed;
            totalWithdrawn += owed;
            assertEq(payee.balance, before + owed, "paid a different amount");
        } catch (bytes memory reason) {
            if (owed == 0) {
                assertEq(reason, abi.encodeWithSelector(Lyric.NoPayments.selector));
            } else {
                assertTrue(payee == address(switcher) && switcher.refusing(), "a willing payee could not withdraw");
                assertEq(reason, abi.encodeWithSelector(Lyric.WithdrawalFailed.selector));
            }
            assertEq(nft.pendingWithdrawals(payee), owed, "failed withdrawal moved the credit");
        }
    }

    function withdrawByStranger(uint256 seed) external {
        address stranger = address(uint160(uint256(keccak256(abi.encode("stranger", seed)))));
        vm.prank(stranger);
        try nft.withdraw() {
            revert("stranger withdrew");
        } catch (bytes memory reason) {
            assertEq(reason, abi.encodeWithSelector(Lyric.NoPayments.selector));
        }
    }

    function setRefusing(bool value) external {
        switcher.setRefusing(value);
    }

    function moveParent(uint8 parentSeed, uint8 holderSeed, uint8 composerSeed) external {
        uint256 parent = 1 + parentSeed % PARENTS;
        sound.set(parent, actors[holderSeed % 5], actors[composerSeed % 5]);
    }

    function forceEther(uint256 amount) external {
        amount = bound(amount, 1, 1 ether);
        vm.deal(address(nft), address(nft).balance + amount);
        forced += amount;
    }

    function transfer(uint256 which, uint8 toSeed) external {
        if (minted == 0) return;
        uint256 id = which % minted + 1;
        address from = ownerOfToken[id];
        address to = actors[toSeed % 5];
        vm.prank(from);
        nft.safeTransferFrom(from, to, id);
        ownerOfToken[id] = to;
    }
}

contract LyricPayoutInvariantTest is LyricFixture {
    LyricPayoutHandler internal handler;

    function setUp() public override {
        super.setUp();
        handler = new LyricPayoutHandler(nft, sound);
        bytes4[] memory selectors = new bytes4[](10);
        selectors[0] = handler.mint.selector;
        selectors[1] = handler.mintWrongFee.selector;
        selectors[2] = handler.mintUnknownParent.selector;
        selectors[3] = handler.mintDuplicate.selector;
        selectors[4] = handler.withdraw.selector;
        selectors[5] = handler.withdrawByStranger.selector;
        selectors[6] = handler.setRefusing.selector;
        selectors[7] = handler.moveParent.selector;
        selectors[8] = handler.forceEther.selector;
        selectors[9] = handler.transfer.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    /// forge-config: default.invariant.runs = 96
    function invariant_balanceCoversExactlyWhatIsOwedPlusForced() public view {
        assertEq(address(nft).balance, nft.totalPendingWithdrawals() + handler.forced());
    }

    /// forge-config: default.invariant.runs = 96
    function invariant_eachPayeeOwedCreditedMinusWithdrawn() public view {
        uint256 sum;
        for (uint256 i; i < handler.actorCount(); ++i) {
            address payee = handler.actors(i);
            uint256 owed = handler.credited(payee) - handler.withdrawn(payee);
            assertEq(nft.pendingWithdrawals(payee), owed);
            assertLe(handler.withdrawn(payee), handler.credited(payee));
            sum += owed;
        }
        // Every credit went to one of the handler's actors: nothing is owed to anyone else.
        assertEq(nft.totalPendingWithdrawals(), sum);
    }

    /// forge-config: default.invariant.runs = 96
    function invariant_feesAreConservedAndForcedEtherIsNeverClaimable() public view {
        assertEq(nft.totalPendingWithdrawals() + handler.totalWithdrawn(), handler.minted() * FEE);
        assertLe(handler.totalWithdrawn(), handler.minted() * FEE);
    }

    /// forge-config: default.invariant.runs = 96
    function invariant_supplyAndEditionsStayFixed() public view {
        uint256 supply = handler.minted();
        assertEq(nft.totalSupply(), supply);
        assertLe(supply, nft.MAX_SUPPLY());
        for (uint256 id = 1; id <= supply; ++id) {
            bytes32 h = handler.hashes(id - 1);
            assertEq(nft.scaffoldHashOf(id), h);
            assertTrue(nft.scaffoldClaimed(h));
            assertEq(nft.ownerOf(id), handler.ownerOfToken(id));
        }
    }
}
