// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title StakingVault
/// @notice Stake one ERC-20 token to earn a second ERC-20 token, distributed
///         linearly over a configurable reward period.
/// @dev Uses the Synthetix `StakingRewards` accounting model: rewards are tracked
///      with a global `rewardPerTokenStored` accumulator so claims are O(1) and
///      independent of the number of stakers. Hardened with `SafeERC20`,
///      `ReentrancyGuard`, and checks-effects-interactions ordering.
contract StakingVault is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice The token users deposit to participate.
    IERC20 public immutable stakingToken;

    /// @notice The token paid out as rewards.
    IERC20 public immutable rewardToken;

    /// @notice Reward tokens distributed per second during an active period.
    uint256 public rewardRate;

    /// @notice Length of a reward period in seconds.
    uint256 public rewardsDuration = 7 days;

    /// @notice Timestamp at which the current reward period ends.
    uint256 public periodFinish;

    /// @notice Last time reward accounting was updated.
    uint256 public lastUpdateTime;

    /// @notice Accumulated reward per staked token, scaled by 1e18.
    uint256 public rewardPerTokenStored;

    /// @dev Reward-per-token already accounted for each user.
    mapping(address => uint256) public userRewardPerTokenPaid;

    /// @dev Rewards accrued and claimable for each user.
    mapping(address => uint256) public rewards;

    uint256 private _totalStaked;
    mapping(address => uint256) private _balances;

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardPaid(address indexed user, uint256 reward);
    event RewardAdded(uint256 reward, uint256 periodFinish);
    event RewardsDurationUpdated(uint256 newDuration);
    event Recovered(address indexed token, uint256 amount);

    error ZeroAmount();
    error ZeroAddress();
    error StakingAndRewardTokenIdentical();
    error InsufficientStakedBalance(uint256 requested, uint256 available);
    error RewardPeriodActive();
    error RewardTooHigh(uint256 provided, uint256 balance);
    error CannotRecoverStakingToken();

    /// @param _stakingToken Token users deposit.
    /// @param _rewardToken Token paid as rewards. Must differ from the staking
    ///        token: the solvency check in `notifyRewardAmount` reads this
    ///        contract's reward-token balance, so a shared token would count
    ///        staked principal as reward backing and let deposits be paid out.
    /// @param _owner Initial owner (manages reward funding and duration).
    constructor(address _stakingToken, address _rewardToken, address _owner) Ownable(_owner) {
        if (_stakingToken == address(0) || _rewardToken == address(0)) revert ZeroAddress();
        if (_stakingToken == _rewardToken) revert StakingAndRewardTokenIdentical();
        stakingToken = IERC20(_stakingToken);
        rewardToken = IERC20(_rewardToken);
    }

    /// @dev Settle global and per-user reward accounting before state changes.
    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
                                 VIEWS
    //////////////////////////////////////////////////////////////*/

    /// @notice Total amount of staking token currently deposited.
    function totalStaked() external view returns (uint256) {
        return _totalStaked;
    }

    /// @notice Staked balance of `account`.
    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    /// @notice The last timestamp rewards apply to (now, or period end if elapsed).
    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    /// @notice Current accumulated reward per staked token, scaled by 1e18.
    function rewardPerToken() public view returns (uint256) {
        if (_totalStaked == 0) {
            return rewardPerTokenStored;
        }
        uint256 elapsed = lastTimeRewardApplicable() - lastUpdateTime;
        return rewardPerTokenStored + (elapsed * rewardRate * 1e18) / _totalStaked;
    }

    /// @notice Reward tokens `account` can currently claim.
    function earned(address account) public view returns (uint256) {
        uint256 delta = rewardPerToken() - userRewardPerTokenPaid[account];
        return (_balances[account] * delta) / 1e18 + rewards[account];
    }

    /// @notice Total reward tokens distributed across the full current period.
    function getRewardForDuration() external view returns (uint256) {
        return rewardRate * rewardsDuration;
    }

    /*//////////////////////////////////////////////////////////////
                            USER ACTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Stake `amount` of the staking token. Requires prior approval.
    function stake(uint256 amount) external nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        _totalStaked += amount;
        _balances[msg.sender] += amount;
        stakingToken.safeTransferFrom(msg.sender, address(this), amount);
        emit Staked(msg.sender, amount);
    }

    /// @notice Withdraw `amount` of previously staked tokens.
    function withdraw(uint256 amount) public nonReentrant updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        uint256 staked = _balances[msg.sender];
        if (amount > staked) revert InsufficientStakedBalance(amount, staked);
        _totalStaked -= amount;
        _balances[msg.sender] = staked - amount;
        stakingToken.safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    /// @notice Claim all accrued rewards for the caller.
    function getReward() public nonReentrant updateReward(msg.sender) {
        uint256 reward = rewards[msg.sender];
        if (reward > 0) {
            rewards[msg.sender] = 0;
            rewardToken.safeTransfer(msg.sender, reward);
            emit RewardPaid(msg.sender, reward);
        }
    }

    /// @notice Withdraw the full staked balance and claim all rewards in one call.
    function exit() external {
        withdraw(_balances[msg.sender]);
        getReward();
    }

    /*//////////////////////////////////////////////////////////////
                            OWNER ACTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Fund the contract with `reward` tokens and (re)start a reward period.
    /// @dev Reward tokens must already be held by this contract before calling.
    ///      Any unspent rewards from the current period roll into the new one.
    function notifyRewardAmount(uint256 reward) external onlyOwner updateReward(address(0)) {
        if (block.timestamp >= periodFinish) {
            rewardRate = reward / rewardsDuration;
        } else {
            uint256 remaining = periodFinish - block.timestamp;
            uint256 leftover = remaining * rewardRate;
            rewardRate = (reward + leftover) / rewardsDuration;
        }

        // Guard against rounding insolvency: the contract must hold enough reward
        // tokens to cover the full period at the computed rate.
        uint256 balance = rewardToken.balanceOf(address(this));
        if (rewardRate * rewardsDuration > balance) {
            revert RewardTooHigh(rewardRate * rewardsDuration, balance);
        }

        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + rewardsDuration;
        emit RewardAdded(reward, periodFinish);
    }

    /// @notice Update the reward period length. Only allowed when no period is active.
    function setRewardsDuration(uint256 newDuration) external onlyOwner {
        if (block.timestamp < periodFinish) revert RewardPeriodActive();
        if (newDuration == 0) revert ZeroAmount();
        rewardsDuration = newDuration;
        emit RewardsDurationUpdated(newDuration);
    }

    /// @notice Recover tokens accidentally sent to the contract.
    /// @dev The staking token cannot be recovered, to protect staker deposits.
    function recoverERC20(address token, uint256 amount) external onlyOwner {
        if (token == address(stakingToken)) revert CannotRecoverStakingToken();
        IERC20(token).safeTransfer(owner(), amount);
        emit Recovered(token, amount);
    }
}
