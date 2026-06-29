import {useEffect, useState} from "react";
import {
  useAccount,
  useConnect,
  useDisconnect,
  useReadContracts,
  useWriteContract,
  useWaitForTransactionReceipt,
  useChainId,
  useSwitchChain,
} from "wagmi";
import {formatEther, parseEther, maxUint256} from "viem";
import {
  CHAIN,
  VAULT_ADDRESS,
  VAULT_ABI,
  STAKING_TOKEN_ADDRESS,
  REWARD_TOKEN_ADDRESS,
  ERC20_ABI,
} from "./contract.ts";

export function App() {
  const {address, isConnected} = useAccount();
  const {connect, connectors, isPending: connecting} = useConnect();
  const {disconnect} = useDisconnect();
  const chainId = useChainId();
  const {switchChain} = useSwitchChain();

  const wrongNetwork = isConnected && chainId !== CHAIN.id;

  return (
    <main className="container">
      <header>
        <h1>🔒 StakingVault</h1>
        <p className="sub">Stake PORT, earn RWD on {CHAIN.name}</p>
      </header>

      {!isConnected ? (
        <button
          className="primary"
          disabled={connecting}
          onClick={() => connect({connector: connectors[0]})}
        >
          {connecting ? "Connecting…" : "Connect Wallet"}
        </button>
      ) : (
        <div className="account">
          <span className="addr">{shorten(address!)}</span>
          <button className="ghost" onClick={() => disconnect()}>
            Disconnect
          </button>
        </div>
      )}

      {wrongNetwork && (
        <div className="warn">
          Wrong network.{" "}
          <button className="link" onClick={() => switchChain({chainId: CHAIN.id})}>
            Switch to {CHAIN.name}
          </button>
        </div>
      )}

      {isConnected && !wrongNetwork && <StakePanel address={address!} />}

      <footer>
        Vault:{" "}
        <a
          href={`${CHAIN.blockExplorers?.default.url}/address/${VAULT_ADDRESS}`}
          target="_blank"
          rel="noreferrer"
        >
          {shorten(VAULT_ADDRESS)}
        </a>
      </footer>
    </main>
  );
}

function StakePanel({address}: {address: `0x${string}`}) {
  const [amount, setAmount] = useState("1");

  const {data, refetch, isLoading} = useReadContracts({
    contracts: [
      {address: STAKING_TOKEN_ADDRESS, abi: ERC20_ABI, functionName: "symbol"},
      {address: STAKING_TOKEN_ADDRESS, abi: ERC20_ABI, functionName: "balanceOf", args: [address]},
      {
        address: STAKING_TOKEN_ADDRESS,
        abi: ERC20_ABI,
        functionName: "allowance",
        args: [address, VAULT_ADDRESS],
      },
      {address: REWARD_TOKEN_ADDRESS, abi: ERC20_ABI, functionName: "symbol"},
      {address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "balanceOf", args: [address]},
      {address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "earned", args: [address]},
      {address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "totalStaked"},
    ],
    // Poll so claimable rewards tick up live between transactions.
    query: {refetchInterval: 1000},
  });

  const {writeContract, data: txHash, isPending, error, reset} = useWriteContract();
  const {isLoading: confirming, isSuccess: confirmed} = useWaitForTransactionReceipt({hash: txHash});

  useEffect(() => {
    if (confirmed) refetch();
  }, [confirmed, refetch]);

  const [stakeSymbol, walletBal, allowance, rewardSymbol, staked, earned, totalStaked] = (
    data ?? []
  ).map((r) => r.result);

  const qty = safeParseEther(amount);
  const needsApproval = ((allowance as bigint) ?? 0n) < qty;
  const busy = isPending || confirming;

  function onApprove() {
    reset();
    writeContract({
      address: STAKING_TOKEN_ADDRESS,
      abi: ERC20_ABI,
      functionName: "approve",
      args: [VAULT_ADDRESS, maxUint256],
    });
  }

  function onStake() {
    if (qty <= 0n) return;
    reset();
    writeContract({address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "stake", args: [qty]});
  }

  function onWithdraw() {
    if (qty <= 0n) return;
    reset();
    writeContract({address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "withdraw", args: [qty]});
  }

  function onClaim() {
    reset();
    writeContract({address: VAULT_ADDRESS, abi: VAULT_ABI, functionName: "getReward"});
  }

  if (isLoading) return <p>Loading vault data…</p>;

  const stk = (stakeSymbol as string) ?? "PORT";
  const rwd = (rewardSymbol as string) ?? "RWD";

  return (
    <section className="panel">
      <h2>Staking</h2>

      <dl className="stats">
        <Stat label="Wallet balance" value={`${fmt(walletBal)} ${stk}`} />
        <Stat label="Your stake" value={`${fmt(staked)} ${stk}`} />
        <Stat label="Claimable rewards" value={`${fmt(earned)} ${rwd}`} />
        <Stat label="Total staked (all users)" value={`${fmt(totalStaked)} ${stk}`} />
      </dl>

      <div className="mint">
        <label>
          Amount ({stk})
          <input type="number" min="0" value={amount} onChange={(e) => setAmount(e.target.value)} />
        </label>

        <div className="actions">
          {needsApproval ? (
            <button className="primary" disabled={busy} onClick={onApprove}>
              {busy ? "Confirm…" : `Approve ${stk}`}
            </button>
          ) : (
            <button className="primary" disabled={busy || qty <= 0n} onClick={onStake}>
              {busy ? "Confirm…" : "Stake"}
            </button>
          )}
          <button className="ghost" disabled={busy || qty <= 0n} onClick={onWithdraw}>
            Withdraw
          </button>
          <button className="ghost" disabled={busy} onClick={onClaim}>
            Claim rewards
          </button>
        </div>
      </div>

      {confirmed && <p className="ok">✅ Transaction confirmed!</p>}
      {error && <p className="err">{(error as {shortMessage?: string}).shortMessage ?? "Error"}</p>}
    </section>
  );
}

function Stat({label, value}: {label: string; value: string}) {
  return (
    <div>
      <dt>{label}</dt>
      <dd>{value}</dd>
    </div>
  );
}

function shorten(addr: string) {
  return `${addr.slice(0, 6)}…${addr.slice(-4)}`;
}

function safeParseEther(v: string): bigint {
  try {
    return parseEther(v || "0");
  } catch {
    return 0n;
  }
}

// Token amounts come back scaled by 1e18; show whole tokens.
function fmt(v: unknown): string {
  if (typeof v !== "bigint") return "—";
  return Number(formatEther(v)).toLocaleString();
}
