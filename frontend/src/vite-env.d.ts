/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_VAULT_ADDRESS?: string;
  readonly VITE_STAKING_TOKEN_ADDRESS?: string;
  readonly VITE_REWARD_TOKEN_ADDRESS?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
