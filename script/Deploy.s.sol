// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {StakingVault} from "../src/StakingVault.sol";
import {RewardToken} from "../src/RewardToken.sol";

/// @notice Deploys RewardToken + StakingVault and starts a reward period.
/// @dev Usage:
///   forge script script/Deploy.s.sol \
///     --rpc-url $SEPOLIA_RPC_URL \
///     --private-key $PRIVATE_KEY \
///     --broadcast --verify
///
///   The staking token defaults to the PortfolioToken (PORT) deployed in Proyek 1.
///   Override any value via the environment variables below.
contract Deploy is Script {
    function run() external returns (StakingVault vault, RewardToken reward) {
        // Staking token: PORT from the erc20-mint-dapp project on Sepolia.
        address stakingToken =
            vm.envOr("STAKING_TOKEN", address(0xc433A842b35F273DcC6F36138f09A649bB1cC3e5));
        // Total reward tokens to fund the first period (scaled, 1e18).
        uint256 rewardFund = vm.envOr("REWARD_FUND", uint256(70_000 ether));
        string memory rewardName = vm.envOr("REWARD_NAME", string("Staking Reward"));
        string memory rewardSymbol = vm.envOr("REWARD_SYMBOL", string("RWD"));

        vm.startBroadcast();
        address deployer = msg.sender;

        reward = new RewardToken(rewardName, rewardSymbol, deployer);
        vault = new StakingVault(stakingToken, address(reward), deployer);

        // Fund the vault and activate the reward period in one deploy.
        reward.mint(address(vault), rewardFund);
        vault.notifyRewardAmount(rewardFund);

        vm.stopBroadcast();

        console2.log("RewardToken (RWD) deployed at:", address(reward));
        console2.log("StakingVault deployed at:", address(vault));
        console2.log("Staking token (PORT):", stakingToken);
        console2.log("Reward fund (wei):", rewardFund);
        console2.log("Reward period ends at:", vault.periodFinish());
        console2.log("Owner:", deployer);
    }
}
