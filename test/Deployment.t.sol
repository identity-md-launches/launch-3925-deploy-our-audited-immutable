// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PlaneLyricCellNFT as Lyric} from "../src/PlaneLyricCellNFT.sol";
import {DeployPlaneLyricCellNFT} from "../script/DeployPlaneLyricCellNFT.s.sol";

contract DeploymentProbe {
    function deploy(bytes32 salt) external returns (Lyric instance) {
        instance = new Lyric{salt: salt}();
    }
}

contract DeploymentTest is Test {
    function testFactoryDeploymentOnEmptyChainHasNoFactoryPrivileges() public {
        address sound = 0x7e84608894f8e5138611166845c68C63F5d9B6f5;
        vm.etch(sound, hex"");
        vm.chainId(1);
        DeploymentProbe factory = new DeploymentProbe();
        Lyric nft = factory.deploy(keccak256("deployment rehearsal"));
        assertEq(address(nft.soundNFT()), sound);
        assertEq(nft.treasury(), 0x293a101C65A367263141E0F354f1c6fCD190CEf3);
        assertEq(nft.totalSupply(), 0);
        assertLt(address(nft).code.length, 24_577);
        assertLt(type(Lyric).creationCode.length, 49_153);
        (bool success,) = address(nft).staticcall(abi.encodeWithSignature("owner()"));
        assertFalse(success);
        vm.prank(address(factory));
        (success,) = address(nft).call(abi.encodeWithSignature("withdraw()"));
        assertFalse(success);
    }

    function testRehearsalScriptUsesExactFixedConfiguration() public {
        DeployPlaneLyricCellNFT rehearsal = new DeployPlaneLyricCellNFT();
        Lyric nft = rehearsal.run();
        assertEq(nft.name(), "Plane Sound Lyric Cells");
        assertEq(address(nft.soundNFT()), 0x7e84608894f8e5138611166845c68C63F5d9B6f5);
        assertEq(nft.treasury(), 0x293a101C65A367263141E0F354f1c6fCD190CEf3);
    }

    function testRuntimeHasNoReachableEscapeOpcodes() public {
        Lyric nft = new Lyric();
        bytes memory code = address(nft).code;
        bool reachable = true;
        for (uint256 i; i < code.length; ++i) {
            uint8 op = uint8(code[i]);
            if (op == 0x5b) reachable = true;
            if (op >= 0x60 && op <= 0x7f) {
                i += op - 0x5f;
                continue;
            }
            if (reachable) assertTrue(op != 0xf4 && op != 0xf2 && op != 0xff, "forbidden opcode");
            if (op == 0x00 || op == 0x56 || op == 0xf3 || op == 0xfd || op == 0xfe || op == 0xff) reachable = false;
        }
    }
}
