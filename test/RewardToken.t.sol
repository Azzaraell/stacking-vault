// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {RewardToken} from "../src/RewardToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract RewardTokenTest is Test {
    RewardToken internal token;
    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");

    function setUp() public {
        token = new RewardToken("Reward Token", "RWD", owner);
    }

    function test_Constructor_SetsMetadata() public view {
        assertEq(token.name(), "Reward Token");
        assertEq(token.symbol(), "RWD");
        assertEq(token.owner(), owner);
        assertEq(token.totalSupply(), 0);
    }

    function test_Mint_HappyPath() public {
        vm.prank(owner);
        token.mint(alice, 1_000 ether);
        assertEq(token.balanceOf(alice), 1_000 ether);
        assertEq(token.totalSupply(), 1_000 ether);
    }

    function test_Mint_RevertsForNonOwner() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        token.mint(alice, 1 ether);
    }

    function test_Mint_RevertsOnZeroAmount() public {
        vm.prank(owner);
        vm.expectRevert(RewardToken.ZeroAmount.selector);
        token.mint(alice, 0);
    }
}
