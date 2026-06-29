import {sepolia} from "wagmi/chains";

export const CHAIN = sepolia;

// Vault + reward token come from `forge script script/Deploy.s.sol`.
// Fill these in after deploying, or override via .env (VITE_*_ADDRESS).
// Placeholder zero address keeps the build/type-check green until deployed.
const PLACEHOLDER = "0x0000000000000000000000000000000000000000";

export const VAULT_ADDRESS = (import.meta.env.VITE_VAULT_ADDRESS ??
  PLACEHOLDER) as `0x${string}`;

// Fallback is the example staking token (PORT) on Sepolia from the
// erc20-mint-dapp repo. Override with your own token via VITE_STAKING_TOKEN_ADDRESS.
export const STAKING_TOKEN_ADDRESS = (import.meta.env.VITE_STAKING_TOKEN_ADDRESS ??
  "0xc433A842b35F273DcC6F36138f09A649bB1cC3e5") as `0x${string}`;

export const REWARD_TOKEN_ADDRESS = (import.meta.env.VITE_REWARD_TOKEN_ADDRESS ??
  PLACEHOLDER) as `0x${string}`;

// Minimal ERC-20 ABI: reads + approve needed for staking flow.
export const ERC20_ABI = [
  {type: "function", name: "symbol", stateMutability: "view", inputs: [], outputs: [{type: "string"}]},
  {
    type: "function",
    name: "balanceOf",
    stateMutability: "view",
    inputs: [{name: "account", type: "address"}],
    outputs: [{type: "uint256"}],
  },
  {
    type: "function",
    name: "allowance",
    stateMutability: "view",
    inputs: [
      {name: "owner", type: "address"},
      {name: "spender", type: "address"},
    ],
    outputs: [{type: "uint256"}],
  },
  {
    type: "function",
    name: "approve",
    stateMutability: "nonpayable",
    inputs: [
      {name: "spender", type: "address"},
      {name: "amount", type: "uint256"},
    ],
    outputs: [{type: "bool"}],
  },
] as const;

// Minimal StakingVault ABI: only what the dApp calls.
export const VAULT_ABI = [
  {
    type: "function",
    name: "balanceOf",
    stateMutability: "view",
    inputs: [{name: "account", type: "address"}],
    outputs: [{type: "uint256"}],
  },
  {
    type: "function",
    name: "earned",
    stateMutability: "view",
    inputs: [{name: "account", type: "address"}],
    outputs: [{type: "uint256"}],
  },
  {type: "function", name: "totalStaked", stateMutability: "view", inputs: [], outputs: [{type: "uint256"}]},
  {
    type: "function",
    name: "stake",
    stateMutability: "nonpayable",
    inputs: [{name: "amount", type: "uint256"}],
    outputs: [],
  },
  {
    type: "function",
    name: "withdraw",
    stateMutability: "nonpayable",
    inputs: [{name: "amount", type: "uint256"}],
    outputs: [],
  },
  {type: "function", name: "getReward", stateMutability: "nonpayable", inputs: [], outputs: []},
] as const;
