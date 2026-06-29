// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract StakingVaultTest is Test {
    StakingVault internal vault;
    MockERC20 internal stakingToken;
    MockERC20 internal rewardToken;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    uint256 internal constant STAKE_AMOUNT = 100 ether;
    uint256 internal constant REWARD_AMOUNT = 7000 ether; // 1000/day over 7 days
    uint256 internal constant DURATION = 7 days;

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardPaid(address indexed user, uint256 reward);
    event RewardAdded(uint256 reward, uint256 periodFinish);
    event RewardsDurationUpdated(uint256 newDuration);
    event Recovered(address indexed token, uint256 amount);

    function setUp() public {
        stakingToken = new MockERC20("Stake", "STK");
        rewardToken = new MockERC20("Reward", "RWD");
        vault = new StakingVault(address(stakingToken), address(rewardToken), owner);

        // Fund users with staking token and pre-approve the vault.
        stakingToken.mint(alice, 1_000 ether);
        stakingToken.mint(bob, 1_000 ether);
        vm.prank(alice);
        stakingToken.approve(address(vault), type(uint256).max);
        vm.prank(bob);
        stakingToken.approve(address(vault), type(uint256).max);
    }

    /// @dev Fund the vault with reward tokens and start a reward period.
    function _startRewards(uint256 amount) internal {
        rewardToken.mint(address(vault), amount);
        vm.prank(owner);
        vault.notifyRewardAmount(amount);
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    function test_Constructor_SetsState() public view {
        assertEq(address(vault.stakingToken()), address(stakingToken));
        assertEq(address(vault.rewardToken()), address(rewardToken));
        assertEq(vault.owner(), owner);
        assertEq(vault.rewardsDuration(), DURATION);
        assertEq(vault.totalStaked(), 0);
    }

    function test_Constructor_RevertsOnZeroStakingToken() public {
        vm.expectRevert(StakingVault.ZeroAddress.selector);
        new StakingVault(address(0), address(rewardToken), owner);
    }

    function test_Constructor_RevertsOnZeroRewardToken() public {
        vm.expectRevert(StakingVault.ZeroAddress.selector);
        new StakingVault(address(stakingToken), address(0), owner);
    }

    function test_Constructor_RevertsWhenStakingAndRewardIdentical() public {
        // A shared token would let the solvency check treat staked principal as
        // reward backing, so the constructor must reject it.
        vm.expectRevert(StakingVault.StakingAndRewardTokenIdentical.selector);
        new StakingVault(address(stakingToken), address(stakingToken), owner);
    }

    /*//////////////////////////////////////////////////////////////
                                 STAKE
    //////////////////////////////////////////////////////////////*/

    function test_Stake_HappyPath() public {
        vm.expectEmit(true, false, false, true);
        emit Staked(alice, STAKE_AMOUNT);

        vm.prank(alice);
        vault.stake(STAKE_AMOUNT);

        assertEq(vault.balanceOf(alice), STAKE_AMOUNT);
        assertEq(vault.totalStaked(), STAKE_AMOUNT);
        assertEq(stakingToken.balanceOf(address(vault)), STAKE_AMOUNT);
    }

    function test_Stake_RevertsOnZeroAmount() public {
        vm.prank(alice);
        vm.expectRevert(StakingVault.ZeroAmount.selector);
        vault.stake(0);
    }

    /*//////////////////////////////////////////////////////////////
                               WITHDRAW
    //////////////////////////////////////////////////////////////*/

    function test_Withdraw_HappyPath() public {
        vm.startPrank(alice);
        vault.stake(STAKE_AMOUNT);

        vm.expectEmit(true, false, false, true);
        emit Withdrawn(alice, STAKE_AMOUNT);
        vault.withdraw(STAKE_AMOUNT);
        vm.stopPrank();

        assertEq(vault.balanceOf(alice), 0);
        assertEq(vault.totalStaked(), 0);
        assertEq(stakingToken.balanceOf(alice), 1_000 ether);
    }

    function test_Withdraw_RevertsOnZeroAmount() public {
        vm.prank(alice);
        vm.expectRevert(StakingVault.ZeroAmount.selector);
        vault.withdraw(0);
    }

    function test_Withdraw_RevertsWhenExceedingBalance() public {
        vm.startPrank(alice);
        vault.stake(STAKE_AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(
                StakingVault.InsufficientStakedBalance.selector, STAKE_AMOUNT + 1, STAKE_AMOUNT
            )
        );
        vault.withdraw(STAKE_AMOUNT + 1);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                          REWARD ACCOUNTING
    //////////////////////////////////////////////////////////////*/

    function test_NotifyRewardAmount_SetsRate() public {
        rewardToken.mint(address(vault), REWARD_AMOUNT);

        vm.expectEmit(false, false, false, true);
        emit RewardAdded(REWARD_AMOUNT, block.timestamp + DURATION);
        vm.prank(owner);
        vault.notifyRewardAmount(REWARD_AMOUNT);

        assertEq(vault.rewardRate(), REWARD_AMOUNT / DURATION);
        assertEq(vault.periodFinish(), block.timestamp + DURATION);
        assertEq(vault.getRewardForDuration(), (REWARD_AMOUNT / DURATION) * DURATION);
    }

    function test_NotifyRewardAmount_RevertsForNonOwner() public {
        rewardToken.mint(address(vault), REWARD_AMOUNT);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vault.notifyRewardAmount(REWARD_AMOUNT);
    }

    function test_NotifyRewardAmount_RevertsWhenRewardExceedsBalance() public {
        // No tokens funded to the vault, so any positive rate is insolvent.
        vm.prank(owner);
        vm.expectRevert(
            abi.encodeWithSelector(
                StakingVault.RewardTooHigh.selector, (REWARD_AMOUNT / DURATION) * DURATION, 0
            )
        );
        vault.notifyRewardAmount(REWARD_AMOUNT);
    }

    function test_NotifyRewardAmount_RollsLeftoverIntoNewPeriod() public {
        _startRewards(REWARD_AMOUNT);
        uint256 rateBefore = vault.rewardRate();

        // Halfway through the period, top up with the same amount again.
        vm.warp(block.timestamp + DURATION / 2);
        rewardToken.mint(address(vault), REWARD_AMOUNT);
        vm.prank(owner);
        vault.notifyRewardAmount(REWARD_AMOUNT);

        // New rate ~= 1.5x original (half the old period rolled in).
        assertGt(vault.rewardRate(), rateBefore);
        assertApproxEqRel(vault.rewardRate(), (rateBefore * 3) / 2, 1e15);
    }

    function test_SingleStaker_EarnsFullRewardsOverPeriod() public {
        vm.prank(alice);
        vault.stake(STAKE_AMOUNT);
        _startRewards(REWARD_AMOUNT);

        vm.warp(block.timestamp + DURATION);

        uint256 earned = vault.earned(alice);
        // Allow tiny rounding dust from integer division of the rate.
        assertApproxEqRel(earned, REWARD_AMOUNT, 1e12);
    }

    function test_TwoStakers_SplitRewardsByShare() public {
        // Alice stakes 100, Bob stakes 300 -> 25% / 75% split.
        vm.prank(alice);
        vault.stake(100 ether);
        vm.prank(bob);
        vault.stake(300 ether);
        _startRewards(REWARD_AMOUNT);

        vm.warp(block.timestamp + DURATION);

        uint256 aliceEarned = vault.earned(alice);
        uint256 bobEarned = vault.earned(bob);
        assertApproxEqRel(bobEarned, aliceEarned * 3, 1e12);
        assertApproxEqRel(aliceEarned + bobEarned, REWARD_AMOUNT, 1e12);
    }

    function test_GetReward_TransfersAndResets() public {
        vm.prank(alice);
        vault.stake(STAKE_AMOUNT);
        _startRewards(REWARD_AMOUNT);
        vm.warp(block.timestamp + DURATION);

        uint256 expected = vault.earned(alice);
        assertGt(expected, 0);

        vm.expectEmit(true, false, false, true);
        emit RewardPaid(alice, expected);
        vm.prank(alice);
        vault.getReward();

        assertEq(rewardToken.balanceOf(alice), expected);
        assertEq(vault.earned(alice), 0);
        assertEq(vault.rewards(alice), 0);
    }

    function test_GetReward_NoOpWhenNothingEarned() public {
        vm.prank(alice);
        vault.getReward(); // no stake, no reward -> no transfer, no revert
        assertEq(rewardToken.balanceOf(alice), 0);
    }

    function test_Exit_WithdrawsAndClaims() public {
        vm.prank(alice);
        vault.stake(STAKE_AMOUNT);
        _startRewards(REWARD_AMOUNT);
        vm.warp(block.timestamp + DURATION);

        uint256 expectedReward = vault.earned(alice);

        vm.prank(alice);
        vault.exit();

        assertEq(vault.balanceOf(alice), 0);
        assertEq(stakingToken.balanceOf(alice), 1_000 ether);
        assertEq(rewardToken.balanceOf(alice), expectedReward);
    }

    function test_RewardPerToken_ZeroWhenNothingStaked() public {
        _startRewards(REWARD_AMOUNT);
        vm.warp(block.timestamp + 1 days);
        // No stakers: accumulator stays at its stored value (0).
        assertEq(vault.rewardPerToken(), 0);
    }

    function test_LastTimeRewardApplicable_CapsAtPeriodFinish() public {
        _startRewards(REWARD_AMOUNT);
        uint256 finish = vault.periodFinish();
        vm.warp(finish + 100);
        assertEq(vault.lastTimeRewardApplicable(), finish);
    }

    /*//////////////////////////////////////////////////////////////
                          SET REWARDS DURATION
    //////////////////////////////////////////////////////////////*/

    function test_SetRewardsDuration_UpdatesWhenIdle() public {
        vm.expectEmit(false, false, false, true);
        emit RewardsDurationUpdated(14 days);
        vm.prank(owner);
        vault.setRewardsDuration(14 days);
        assertEq(vault.rewardsDuration(), 14 days);
    }

    function test_SetRewardsDuration_RevertsForNonOwner() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vault.setRewardsDuration(14 days);
    }

    function test_SetRewardsDuration_RevertsWhenPeriodActive() public {
        _startRewards(REWARD_AMOUNT);
        vm.prank(owner);
        vm.expectRevert(StakingVault.RewardPeriodActive.selector);
        vault.setRewardsDuration(14 days);
    }

    function test_SetRewardsDuration_RevertsOnZero() public {
        vm.prank(owner);
        vm.expectRevert(StakingVault.ZeroAmount.selector);
        vault.setRewardsDuration(0);
    }

    /*//////////////////////////////////////////////////////////////
                              RECOVER ERC20
    //////////////////////////////////////////////////////////////*/

    function test_RecoverERC20_TransfersToOwner() public {
        MockERC20 stray = new MockERC20("Stray", "STR");
        stray.mint(address(vault), 50 ether);

        vm.expectEmit(true, false, false, true);
        emit Recovered(address(stray), 50 ether);
        vm.prank(owner);
        vault.recoverERC20(address(stray), 50 ether);

        assertEq(stray.balanceOf(owner), 50 ether);
    }

    function test_RecoverERC20_RevertsForStakingToken() public {
        vm.prank(owner);
        vm.expectRevert(StakingVault.CannotRecoverStakingToken.selector);
        vault.recoverERC20(address(stakingToken), 1);
    }

    function test_RecoverERC20_RevertsForNonOwner() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vault.recoverERC20(address(rewardToken), 1);
    }

    /*//////////////////////////////////////////////////////////////
                                 FUZZ
    //////////////////////////////////////////////////////////////*/

    function testFuzz_StakeWithdraw_RoundTrips(uint256 amount) public {
        amount = bound(amount, 1, 1_000 ether);
        vm.startPrank(alice);
        vault.stake(amount);
        assertEq(vault.balanceOf(alice), amount);
        vault.withdraw(amount);
        vm.stopPrank();
        assertEq(vault.balanceOf(alice), 0);
        assertEq(stakingToken.balanceOf(alice), 1_000 ether);
    }

    function testFuzz_Earned_NeverExceedsFunded(uint256 stakeAmt, uint256 elapsed) public {
        stakeAmt = bound(stakeAmt, 1 ether, 1_000 ether);
        elapsed = bound(elapsed, 0, DURATION);

        vm.prank(alice);
        vault.stake(stakeAmt);
        _startRewards(REWARD_AMOUNT);

        vm.warp(block.timestamp + elapsed);
        // A lone staker can never be owed more than the funded rewards.
        assertLe(vault.earned(alice), REWARD_AMOUNT);
    }
}
