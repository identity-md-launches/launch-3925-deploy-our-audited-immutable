// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {LyricFixture, Lyric, IERC721Receiver} from "./LyricFixture.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @dev Same storage layout as SoundMock (owners slot 0, creators slot 1), but each lookup burns gas,
///      so the try/catch around it in mintLyricCell is exercised near the 63/64 boundary.
contract GreedySound {
    mapping(uint256 => address) public owners;
    mapping(uint256 => address) public creators;

    function _burn() private pure returns (bytes32 x) {
        x = bytes32(0);
        for (uint256 i; i < 400; ++i) {
            x = keccak256(abi.encode(x, i));
        }
    }

    function ownerOf(uint256 id) external view returns (address) {
        _burn();
        return owners[id];
    }

    function creatorOf(uint256 id) external view returns (address) {
        _burn();
        return creators[id];
    }
}

/// @dev A smart-contract wallet whose NFT hook and ETH receive both do real work.
contract GreedyWallet is IERC721Receiver {
    uint256 public hooks;
    uint256 public received;

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        for (uint256 i; i < 5; ++i) {
            hooks += 1;
        }
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {
        for (uint256 i; i < 5; ++i) {
            received += msg.value;
        }
    }
}

/// @notice mintLyricCell catches failed dependency calls (try/catch around soundNFT.ownerOf/creatorOf)
///         and withdraw makes a value call. Each must do the same at a wallet's estimated gas as with
///         gas to spare: no linked mint that silently degrades and no withdrawal that skips its payment.
contract WalletGasLyricTest is LyricFixture, WalletGas {
    function _mintData(uint256 parent, Lyric.LyricCellInput memory p) private view returns (bytes memory) {
        return abi.encodeCall(nft.mintLyricCell, (parent, p));
    }

    function testWalletGasStandaloneMint() public {
        assertSameAtWalletGas(alice, address(nft), FEE, _mintData(0, input()));
    }

    function testWalletGasLinkedMint() public {
        assertSameAtWalletGas(alice, address(nft), FEE, _mintData(1, input()));
    }

    function testWalletGasLinkedMaximumScaffold() public {
        assertSameAtWalletGas(alice, address(nft), FEE, _mintData(1, maximum()));
    }

    function testWalletGasLinkedMintWithCostlyDependency() public {
        vm.etch(SOUND, address(new GreedySound()).code);
        assertEq(sound.owners(1), bob, "storage kept across etch");
        assertSameAtWalletGas(alice, address(nft), FEE, _mintData(1, input()));
    }

    function testWalletGasMintBySmartWallet() public {
        GreedyWallet w = new GreedyWallet();
        vm.deal(address(w), 1 ether);
        assertSameAtWalletGas(address(w), address(nft), FEE, _mintData(1, input()));
    }

    function testWalletGasWithdrawEveryPayee() public {
        mint(alice, 1, input());
        bytes memory data = abi.encodeCall(nft.withdraw, ());
        assertSameAtWalletGas(bob, address(nft), data);
        assertSameAtWalletGas(composer, address(nft), data);
        assertSameAtWalletGas(treasury, address(nft), data);
        // The helper leaves nothing changed.
        assertEq(nft.pendingWithdrawals(bob), 0.0035 ether);
        assertEq(nft.totalPendingWithdrawals(), FEE);
    }

    function testWalletGasWithdrawToSmartWallet() public {
        GreedyWallet w = new GreedyWallet();
        sound.set(2, address(w), address(w));
        mint(alice, 2, input());
        assertEq(nft.pendingWithdrawals(address(w)), 0.00425 ether);
        assertSameAtWalletGas(address(w), address(nft), abi.encodeCall(nft.withdraw, ()));
    }

    /// @dev Sweep every gas limit band below what a linked mint with a costly dependency needs: the call
    ///      either does all of its work or none of it. A catch that turned an out-of-gas lookup into a
    ///      standalone mint, or credited the wrong payees, would show here as a partial success.
    function testFuzzLinkedMintIsAllOrNothingAtAnyGas(uint256 gasLimit) public {
        vm.etch(SOUND, address(new GreedySound()).code);
        gasLimit = bound(gasLimit, 21_000, 1_500_000);
        Lyric.LyricCellInput memory p = input();
        vm.prank(alice);
        (bool ok,) = address(nft).call{gas: gasLimit, value: FEE}(_mintData(1, p));
        if (ok) {
            assertEq(nft.totalSupply(), 1);
            assertEq(nft.soundTokenIdOf(1), 1);
            assertEq(nft.pendingWithdrawals(bob), 0.0035 ether);
            assertEq(nft.pendingWithdrawals(composer), 0.00075 ether);
            assertEq(nft.pendingWithdrawals(treasury), 0.00075 ether);
            assertEq(nft.ownerOf(1), alice);
        } else {
            assertEmpty();
            assertEq(nft.pendingWithdrawals(treasury), 0);
            assertFalse(nft.scaffoldClaimed(nft.scaffoldHash(p)));
        }
    }

    function testFuzzWithdrawIsAllOrNothingAtAnyGas(uint256 gasLimit) public {
        GreedyWallet w = new GreedyWallet();
        sound.set(2, address(w), composer);
        mint(alice, 2, input());
        gasLimit = bound(gasLimit, 21_000, 300_000);
        uint256 before = address(w).balance;
        vm.prank(address(w));
        (bool ok,) = address(nft).call{gas: gasLimit}(abi.encodeCall(nft.withdraw, ()));
        if (ok) {
            assertEq(address(w).balance, before + 0.0035 ether);
            assertEq(nft.pendingWithdrawals(address(w)), 0);
            assertEq(nft.totalPendingWithdrawals(), FEE - 0.0035 ether);
        } else {
            assertEq(address(w).balance, before);
            assertEq(nft.pendingWithdrawals(address(w)), 0.0035 ether);
            assertEq(nft.totalPendingWithdrawals(), FEE);
        }
        assertEq(address(nft).balance, nft.totalPendingWithdrawals());
    }
}
