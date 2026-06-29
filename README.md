# StakingVault — ERC-20 Staking Rewards (Foundry + React)

A staking rewards vault you can fork as a starter template: stake one ERC-20
token, earn a second ERC-20 token distributed linearly over a configurable
reward period. Built with Foundry + OpenZeppelin and a minimal React/wagmi
frontend, with 100% test coverage on the contracts.

The accounting follows the Synthetix `StakingRewards` pattern. The example
deployment stakes the **PORT** token from the sibling
[erc20-mint-dapp](https://github.com/Azzaraell/erc20-mint-dapp) repo, but any
standard ERC-20 works — point the deploy script and frontend env at your own
token addresses.

## What it demonstrates

- **Synthetix-style reward accounting** — a single `rewardPerTokenStored`
  accumulator makes staking, withdrawing, and claiming O(1) regardless of the
  number of stakers (no per-user loops, no unbounded gas).
- **Security hardening** — `ReentrancyGuard` on all state-changing user actions,
  `SafeERC20` for all token transfers, and checks-effects-interactions ordering.
- **Solvency guard** — `notifyRewardAmount` reverts if the configured rate would
  pay out more reward tokens than the contract actually holds.
- **Operational controls** — owner can fund/restart periods (with leftover
  roll-over), change the period length while idle, and recover stray tokens
  (never the staking token).

## Contracts

| Contract | Purpose |
|----------|---------|
| `src/StakingVault.sol` | The staking + reward distribution logic |
| `src/RewardToken.sol` | Ownable mintable ERC-20 (RWD) used to fund rewards |

### Core flow

```
owner:  deploy vault(stakingToken=PORT, rewardToken=RWD)
owner:  mint RWD -> vault, then notifyRewardAmount(amount)   # starts the period
user:   approve(vault, amount); stake(amount)
user:   earned() grows every second while staked
user:   getReward()        # claim accrued RWD
user:   withdraw(amount)   # pull staked PORT back out
user:   exit()             # withdraw all + claim in one tx
```

## Test & coverage

```bash
forge test
forge coverage --no-match-coverage "(test|script)"
```

```
| File                 | % Lines         | % Statements    | % Branches      | % Funcs         |
| src/RewardToken.sol  | 100.00% (3/3)   | 100.00% (3/3)   | 100.00% (1/1)   | 100.00% (1/1)   |
| src/StakingVault.sol | 100.00% (71/71) | 100.00% (80/80) | 100.00% (14/14) | 100.00% (15/15) |
```

33 tests pass, including fuzz tests for stake/withdraw round-trips and for the
property that a lone staker is never owed more than the funded rewards.

## Deploy (Sepolia)

```bash
cp .env.example .env        # fill PRIVATE_KEY (testnet-only wallet) + RPC

forge script script/Deploy.s.sol \
  --rpc-url $SEPOLIA_RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast --verify
```

The deploy script deploys RWD, deploys the vault against the existing PORT token,
mints the reward fund into the vault, and activates the first reward period — a
fully live staking program in one transaction batch.

Config is overridable via env (`STAKING_TOKEN`, `REWARD_FUND`, `REWARD_NAME`,
`REWARD_SYMBOL`); defaults are baked into `Deploy.s.sol`.

## Frontend

A minimal React + wagmi dApp lives in `frontend/`: connect an injected wallet,
approve, stake, withdraw, and claim. Claimable rewards refresh on a 1s interval
so they tick up live during a demo.

```bash
cd frontend
npm install
cp .env.example .env     # then fill in the deployed addresses
npm run dev
```

Set `VITE_VAULT_ADDRESS` and `VITE_REWARD_TOKEN_ADDRESS` (and
`VITE_STAKING_TOKEN_ADDRESS` if you deployed your own staking token) in `.env` to
the addresses from the deploy step. Unset values fall back to a placeholder zero
address, except the staking token, which falls back to the example PORT token.

## Notes

- `block.timestamp` is used for reward timing; the lint warning is expected and
  acceptable here — period lengths (days) dwarf any validator timestamp drift.
- Reward rounding: integer division of `rewardRate = reward / duration` leaves
  negligible dust in the vault, recoverable via `recoverERC20` on the reward token.
- Token assumptions: the vault credits the exact `amount` staked, so it targets
  standard ERC-20s (like PORT). Fee-on-transfer and rebasing tokens are not
  supported — their actual transferred balance would diverge from the recorded stake.

## Screenshots

| Test coverage | dApp UI |
|---|---|
| ![coverage](assets/coverage.png) | ![UI](assets/ui.png) |
