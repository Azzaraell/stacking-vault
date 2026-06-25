// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title RewardToken
/// @notice Simple ownable ERC-20 used to fund StakingVault reward distributions.
/// @dev The owner mints the supply that is then transferred into the vault and
///      activated via `StakingVault.notifyRewardAmount`.
contract RewardToken is ERC20, Ownable {
    error ZeroAmount();

    constructor(string memory name, string memory symbol, address _owner)
        ERC20(name, symbol)
        Ownable(_owner)
    {}

    /// @notice Mint `amount` (scaled, 1e18) reward tokens to `to`.
    function mint(address to, uint256 amount) external onlyOwner {
        if (amount == 0) revert ZeroAmount();
        _mint(to, amount);
    }
}
