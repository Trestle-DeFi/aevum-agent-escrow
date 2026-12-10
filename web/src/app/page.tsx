"use client";

import { useCallback, useEffect, useState } from "react";
import {
  encodeFunctionData,
  formatEther,
  formatUnits,
  getAddress,
  keccak256,
  parseSignature,
  parseUnits,
  toHex,
  type Address,
} from "viem";
import {
  AEVUM,
  DEFAULT_AGENT_ID,
  DEFAULT_PAYEE,
  ESCROW_ADDRESS,
  EXPIRY_PRESETS,
  REGISTRY_ADDRESS,
  TUSD8_ADDRESS,
  addressLink,
  txLink,
} from "../lib/chains";
import { escrowAbi, registryAbi } from "../lib/abi";
import {
  connect,
  ensureAevumChain,
  fetchBalances,
  friendlyError,
  injected,
  publicClient,
  walletClientFor,
} from "../lib/wallet";

type Tab = "fund" | "release" | "guardrails";
type Notice = { kind: "info" | "ok" | "bad"; msg: string } | null;

type EscrowView = {
  id: bigint;
  payer: Address;
  payee: Address;
  payeeAgentId: bigint;
  amount: bigint;
  sessionExpiry: bigint;
  maxPerTx: bigint;
  sessionAgent: Address;
  released: boolean;
  refunded: boolean;
  cancelled: boolean;
};

const ZERO = "0x0000000000000000000000000000000000000000" as Address;
const DEMO_VIDEO_URL = "https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4";

function Status({ kind, children }: { kind: "info" | "ok" | "bad"; children: React.ReactNode }) {
  return <div className={`status ${kind}`}>{children}</div>;
}

export default function Home() {
  const [tab, setTab] = useState<Tab>("fund");
  const [account, setAccount] = useState<Address | undefined>();
  const [balances, setBalances] = useState<{ native: bigint; token: bigint } | null>(null);
  const [globalErr, setGlobalErr] = useState("");

  const refreshBalances = useCallback(async (addr: Address) => {
    try {
      setBalances(await fetchBalances(addr));
    } catch {
      setBalances(null);
    }
  }, []);

  const onConnect = useCallback(async () => {
    setGlobalErr("");
    try {
      await ensureAevumChain();
      const addr = await connect();
      setAccount(addr);
      await refreshBalances(addr);
    } catch (err) {
      setGlobalErr(friendlyError(err));
    }
  }, [refreshBalances]);

  useEffect(() => {
    const eth = injected();
    if (!eth?.on) return;
    const on = eth.on.bind(eth) as (ev: string, cb: (a?: unknown) => void) => void;
    on("accountsChanged", (accs) => {
      const list = accs as string[];
      setAccount(list && list.length ? (list[0] as Address) : undefined);
    });
    on("chainChanged", () => undefined);
  }, []);

  return (
    <div className="wrap">
      <header className="top">
        <h1>
          Aevum Agent Escrow
          <span>Conditional agent payments on QDay Aevum testnet (chain {AEVUM.id})</span>
        </h1>
        <div className="walletbox">
          {account ? (
            <>
              <span className="addr">
                {account.slice(0, 10)}…{account.slice(-8)}{" "}
                <a href={addressLink(account)} target="_blank" rel="noreferrer">
                  ↗
                </a>
              </span>
              <span>
                {balances
                  ? `${formatEther(balances.native)} tQDAY · ${formatUnits(balances.token, 6)} tUSD8`
                  : "loading balances…"}
              </span>
            </>
          ) : (
            <button onClick={onConnect}>Connect wallet</button>
          )}
        </div>
      </header>

      {globalErr && <Status kind="bad">{globalErr}</Status>}

      <nav className="tabs">
        <button className={tab === "fund" ? "active" : ""} onClick={() => setTab("fund")}>
          1 · Fund escrow
        </button>
        <button className={tab === "release" ? "active" : ""} onClick={() => setTab("release")}>
          2 · Deliver &amp; release
        </button>
        <button className={tab === "guardrails" ? "active" : ""} onClick={() => setTab("guardrails")}>
          3 · Guardrails
        </button>
      </nav>

      {tab === "fund" && <FundTab account={account} onDone={() => account && refreshBalances(account)} />}
      {tab === "release" && (
        <ReleaseTab account={account} onDone={() => account && refreshBalances(account)} />
      )}
      {tab === "guardrails" && (
        <GuardrailsTab account={account} onDone={() => account && refreshBalances(account)} />
      )}

      <footer className="foot">
        Escrow{" "}
        <a href={addressLink(ESCROW_ADDRESS)} target="_blank" rel="noreferrer">
          {ESCROW_ADDRESS.slice(0, 12)}…{ESCROW_ADDRESS.slice(-8)}
        </a>{" "}
        · tUSD8{" "}
        <a href={addressLink(TUSD8_ADDRESS)} target="_blank" rel="noreferrer">
          {TUSD8_ADDRESS.slice(0, 10)}…
        </a>{" "}
        · ERC-8004{" "}
        <a href={addressLink(REGISTRY_ADDRESS)} target="_blank" rel="noreferrer">
          {REGISTRY_ADDRESS.slice(0, 10)}…
        </a>
        <div style={{ marginTop: 10 }}>
          <a className="demo-link" href={DEMO_VIDEO_URL} target="_blank" rel="noreferrer">
            ▶ Watch the 2:30 demo video
          </a>
        </div>
        <div style={{ marginTop: 6 }}>
          Note: Aevum testnet block timestamps run faster than wall clock — session windows
          are labeled in <b>chain time</b>.
        </div>
      </footer>
    </div>
  );
}

/* ------------------------------- Fund tab ------------------------------- */

function FundTab({ account, onDone }: { account?: Address; onDone: () => void }) {
  const [amount, setAmount] = useState("1");
  const [maxPerTx, setMaxPerTx] = useState("2");
  const [payee, setPayee] = useState<string>(DEFAULT_PAYEE);
  const [agentId, setAgentId] = useState(String(DEFAULT_AGENT_ID));
  const [sessionAgent, setSessionAgent] = useState("");
  const [preset, setPreset] = useState(EXPIRY_PRESETS[0].secs);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<Notice>(null);

  async function fund() {
    if (!account) return;
    setBusy(true);
    setStatus({ kind: "info", msg: "Building escrow terms…" });
    try {
      const amountRaw = parseUnits(amount || "0", 6);
      if (amountRaw <= 0n) throw new Error("Amount must be greater than 0.");
      setStatus({ kind: "info", msg: "Requesting EIP-3009 signature (gasless — you pay no gas)…" });
      const { expiry } = await signAndRelay(account, {
        amount: amountRaw,
        maxPerTx: parseUnits(maxPerTx || "0", 6),
        payee: getAddress(payee),
        payeeAgentId: BigInt(agentId || "1"),
        expirySecs: BigInt(preset),
        sessionAgent: sessionAgent ? getAddress(sessionAgent) : ZERO,
      });
      setStatus({
        kind: "ok",
        msg: `Escrow funded with ${amount} tUSD8 (session window: ${preset.toLocaleString()} chain-seconds from ${expiry}).`,
      });
      onDone();
    } catch (err) {
      setStatus({ kind: "bad", msg: friendlyError(err) });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <h2>Fund a new escrow (gasless)</h2>
      <p className="hint">
        You sign an EIP-3009 authorization for the <b>exact escrow terms</b> — payee, amount,
        spend cap, session window and agent are all committed to the signature. The relayer
        pays the gas; only your signature is needed. (tUSD8 has <b>6 decimals</b>: 1 tUSD8 =
        1,000,000 base units.)
      </p>
      <div className="grid">
        <div>
          <label>Amount (tUSD8)</label>
          <input value={amount} onChange={(e) => setAmount(e.target.value)} inputMode="decimal" />
        </div>
        <div>
          <label>maxPerTx cap (tUSD8) — release reverts if amount &gt; cap</label>
          <input value={maxPerTx} onChange={(e) => setMaxPerTx(e.target.value)} inputMode="decimal" />
        </div>
      </div>
      <div className="grid" style={{ marginTop: 12 }}>
        <div>
          <label>Payee (payout wallet)</label>
          <input value={payee} onChange={(e) => setPayee(e.target.value)} />
        </div>
        <div>
          <label>ERC-8004 agent id (payee must be its registered wallet)</label>
          <input value={agentId} onChange={(e) => setAgentId(e.target.value)} inputMode="numeric" />
        </div>
      </div>
      <div className="grid" style={{ marginTop: 12 }}>
        <div>
          <label>Session agent (optional — can release for you; empty = payer only)</label>
          <input
            placeholder="0x… (leave empty for none)"
            value={sessionAgent}
            onChange={(e) => setSessionAgent(e.target.value)}
          />
        </div>
        <div>
          <label>Session window (testnet chain time)</label>
          <select value={preset} onChange={(e) => setPreset(Number(e.target.value))}>
            {EXPIRY_PRESETS.map((p) => (
              <option key={p.secs} value={p.secs}>
                {p.label}
              </option>
            ))}
          </select>
        </div>
      </div>
      <div className="row" style={{ marginTop: 16 }}>
        <button onClick={fund} disabled={busy || !account}>
          {busy ? "Working…" : "Sign & fund escrow"}
        </button>
      </div>
      {status && <Status kind={status.kind}>{status.msg}</Status>}
    </div>
  );
}

/* ----------------------------- Release tab ----------------------------- */

function ReleaseTab({ account, onDone }: { account?: Address; onDone: () => void }) {
  const [idInput, setIdInput] = useState("1");
  const [escrow, setEscrow] = useState<EscrowView | null>(null);
  const [registryWallet, setRegistryWallet] = useState<Address | null>(null);
  const [loadErr, setLoadErr] = useState("");
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<Notice>(null);

  async function load() {
    setLoadErr("");
    setEscrow(null);
    setStatus(null);
    try {
      const pc = publicClient();
      const raw = await pc.readContract({
        address: ESCROW_ADDRESS,
        abi: escrowAbi,
        functionName: "escrows",
        args: [BigInt(idInput || "0")],
      });
      const get = (name: string, i: number) =>
        (Array.isArray(raw) ? raw[i] : (raw as unknown as Record<string, unknown>)[name]) as never;
      const view: EscrowView = {
        id: get("id", 0),
        payer: get("payer", 2),
        payee: get("payee", 3),
        payeeAgentId: get("payeeAgentId", 4),
        amount: get("amount", 5),
        sessionExpiry: get("sessionExpiry", 7),
        maxPerTx: get("maxPerTx", 8),
        sessionAgent: get("sessionAgent", 9),
        released: get("released", 10),
        refunded: get("refunded", 11),
        cancelled: get("cancelled", 12),
      };
      if (view.payer === ZERO) {
        setLoadErr(`Escrow #${idInput} does not exist.`);
        return;
      }
      setEscrow(view);
      try {
        const wallet = (await pc.readContract({
          address: REGISTRY_ADDRESS,
          abi: registryAbi,
          functionName: "getAgentWallet",
          args: [view.payeeAgentId],
        })) as Address;
        setRegistryWallet(wallet);
      } catch {
        setRegistryWallet(null);
      }
    } catch (err) {
      setLoadErr(friendlyError(err));
    }
  }

  async function settle(kind: "release" | "refund") {
    if (!account || !escrow) return;
    setBusy(true);
    setStatus({ kind: "info", msg: kind === "release" ? "Releasing…" : "Requesting refund…" });
    try {
      const out = await sendSettle(account, escrow.id, kind);
      if (!out.reverted) {
        setStatus({
          kind: "ok",
          msg: `${kind === "release" ? "Released" : "Refunded"} escrow #${escrow.id}.\nTx: ${out.hash}\n${txLink(out.hash)}`,
        });
      } else {
        setStatus({
          kind: "bad",
          msg: `Transaction reverted on-chain: ${out.reason}\nTx: ${out.hash}\n${txLink(out.hash)}`,
        });
      }
      onDone();
      await load();
    } catch (err) {
      setStatus({ kind: "bad", msg: friendlyError(err) });
    } finally {
      setBusy(false);
    }
  }

  const settled = escrow && (escrow.released || escrow.refunded || escrow.cancelled);
  const nowTs = useLatestBlockTs(escrow != null);
  const expired = escrow && nowTs ? nowTs > escrow.sessionExpiry : false;

  return (
    <div className="card">
      <h2>Deliver &amp; release</h2>
      <p className="hint">
        After the seller delivers, the payer (or the delegated session agent) releases the
        escrow. The payout must match the wallet registered in the ERC-8004 Identity Registry,
        stay under the signed cap, and happen inside the session window.
      </p>
      <div className="row">
        <div style={{ maxWidth: 220 }}>
          <label>Escrow id</label>
          <input value={idInput} onChange={(e) => setIdInput(e.target.value)} inputMode="numeric" />
        </div>
        <button className="secondary" onClick={load}>
          Load escrow
        </button>
      </div>
      {loadErr && <Status kind="bad">{loadErr}</Status>}
      {escrow && (
        <>
          <div className="kv">
            <span className="k">Status</span>
            <span className="v">
              {escrow.released ? (
                <span className="badge ok">RELEASED</span>
              ) : escrow.refunded ? (
                <span className="badge warn">REFUNDED</span>
              ) : escrow.cancelled ? (
                <span className="badge warn">CANCELLED</span>
              ) : (
                <span className="badge ok">FUNDED — awaiting decision</span>
              )}
            </span>
            <span className="k">Amount / cap</span>
            <span className="v">
              {formatUnits(escrow.amount, 6)} / {formatUnits(escrow.maxPerTx, 6)} tUSD8
              {escrow.amount > escrow.maxPerTx ? " (over cap — release will revert)" : ""}
            </span>
            <span className="k">Payer</span>
            <span className="v">
              {escrow.payer} {account && account === escrow.payer ? "(you)" : ""}
            </span>
            <span className="k">Payee</span>
            <span className="v">{escrow.payee}</span>
            <span className="k">ERC-8004 agent</span>
            <span className="v">
              #{escrow.payeeAgentId.toString()} → registry wallet {registryWallet ?? "?"}{" "}
              {registryWallet && registryWallet.toLowerCase() === escrow.payee.toLowerCase() ? (
                <span className="badge ok">MATCH</span>
              ) : (
                <span className="badge bad">MISMATCH</span>
              )}
            </span>
            <span className="k">Session agent</span>
            <span className="v">
              {escrow.sessionAgent === ZERO ? "none (payer releases)" : escrow.sessionAgent}
            </span>
            <span className="k">Session expiry</span>
            <span className="v">
              {escrow.sessionExpiry.toString()} (chain time){" "}
              {expired ? <span className="badge warn">EXPIRED</span> : <span className="badge ok">ACTIVE</span>}
            </span>
          </div>
          <div className="row" style={{ marginTop: 16 }}>
            <button
              onClick={() => settle("release")}
              disabled={busy || !!settled || !account || account !== escrow.payer}
            >
              Release to payee
            </button>
            <button
              className="secondary"
              onClick={() => settle("refund")}
              disabled={busy || !!settled || !account || account !== escrow.payer}
            >
              Refund (after expiry)
            </button>
            {!account && <span className="hint">Connect the payer wallet to settle.</span>}
          </div>
        </>
      )}
      {status && <Status kind={status.kind}>{status.msg}</Status>}
    </div>
  );
}

/* --------------------------- Guardrails tab --------------------------- */

function GuardrailsTab({ account, onDone }: { account?: Address; onDone: () => void }) {
  return (
    <>
      <OverLimitCard account={account} onDone={onDone} />
      <RevokedAgentCard account={account} onDone={onDone} />
      <ExpiryCard account={account} onDone={onDone} />
    </>
  );
}

function OverLimitCard({ account, onDone }: { account?: Address; onDone: () => void }) {
  const [escrowId, setEscrowId] = useState<bigint | null>(null);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<Notice>(null);

  async function run(fn: () => Promise<void>) {
    setBusy(true);
    try {
      await fn();
    } catch (err) {
      setStatus({ kind: "bad", msg: friendlyError(err) });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <h2>Guardrail · Spend cap</h2>
      <p className="hint">
        Funds an escrow whose amount (1 tUSD8) exceeds its signed maxPerTx cap (0.5 tUSD8),
        then attempts to release. The contract reverts with{" "}
        <span className="mono">OverLimit</span> — a hijacked or over-eager agent cannot move
        more than the payer authorized.
      </p>
      <div className="row">
        {!escrowId ? (
          <button
            disabled={busy || !account}
            onClick={() =>
              run(async () => {
                setStatus({ kind: "info", msg: "Funding 1 tUSD8 with cap 0.5 tUSD8…" });
                const { id } = await signAndRelay(account!, {
                  amount: parseUnits("1", 6),
                  maxPerTx: parseUnits("0.5", 6),
                  payee: DEFAULT_PAYEE,
                  payeeAgentId: BigInt(DEFAULT_AGENT_ID),
                  expirySecs: 86400n,
                  sessionAgent: ZERO,
                });
                setEscrowId(id);
                setStatus({ kind: "ok", msg: `Escrow #${id} funded (amount 1 > cap 0.5).` });
                onDone();
              })
            }
          >
            1 · Fund over-limit escrow
          </button>
        ) : (
          <>
            <span className="mono">Escrow #{escrowId.toString()}</span>
            <button
              disabled={busy}
              onClick={() =>
                run(async () => {
                  setStatus({ kind: "info", msg: "Attempting release (expected to revert)…" });
                  const out = await sendSettle(account!, escrowId, "release");
                  if (out.reverted) {
                    setStatus({
                      kind: "ok",
                      msg: `Blocked as intended — ${out.reason}\nTx: ${out.hash}\n${txLink(out.hash)}`,
                    });
                  } else {
                    setStatus({
                      kind: "bad",
                      msg: `Unexpected: the release went through.\nTx: ${out.hash}`,
                    });
                  }
                })
              }
            >
              2 · Attempt release (blocked)
            </button>
            <button
              className="ghost"
              onClick={() => {
                setEscrowId(null);
                setStatus(null);
              }}
            >
              reset
            </button>
          </>
        )}
      </div>
      {status && <Status kind={status.kind}>{status.msg}</Status>}
    </div>
  );
}

function RevokedAgentCard({ account, onDone }: { account?: Address; onDone: () => void }) {
  const [escrowId, setEscrowId] = useState<bigint | null>(null);
  const [agent, setAgent] = useState<Address | null>(null);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<Notice>(null);

  async function run(fn: () => Promise<void>) {
    setBusy(true);
    try {
      await fn();
    } catch (err) {
      setStatus({ kind: "bad", msg: friendlyError(err) });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <h2>Guardrail · Agent kill-switch</h2>
      <p className="hint">
        Funds an escrow delegated to a freshly generated session agent, then the owner revokes
        that agent. Every release for the agent&apos;s escrows reverts with{" "}
        <span className="mono">AgentRevokedError</span> — instant containment for a compromised
        or misbehaving agent.
      </p>
      <div className="row">
        {!escrowId ? (
          <button
            disabled={busy || !account}
            onClick={() =>
              run(async () => {
                const randomAgent = getAddress(
                  `0x${keccak256(toHex(`${Date.now()}-${Math.random()}`)).slice(-40)}`
                );
                setStatus({ kind: "info", msg: `Funding escrow with agent ${randomAgent}…` });
                const { id } = await signAndRelay(account!, {
                  amount: parseUnits("1", 6),
                  maxPerTx: parseUnits("1", 6),
                  payee: DEFAULT_PAYEE,
                  payeeAgentId: BigInt(DEFAULT_AGENT_ID),
                  expirySecs: 86400n,
                  sessionAgent: randomAgent,
                });
                setEscrowId(id);
                setAgent(randomAgent);
                setStatus({ kind: "ok", msg: `Escrow #${id} funded, delegated to ${randomAgent}.` });
                onDone();
              })
            }
          >
            1 · Fund escrow with session agent
          </button>
        ) : (
          <>
            <span className="mono">Escrow #{escrowId.toString()}</span>
            <button
              disabled={busy}
              onClick={() =>
                run(async () => {
                  setStatus({ kind: "info", msg: "Owner revoking the session agent…" });
                  const res = await fetch("/api/relay/owner", {
                    method: "POST",
                    headers: { "content-type": "application/json" },
                    body: JSON.stringify({ agent }),
                  });
                  const out = await res.json();
                  if (!res.ok) throw new Error(out.error || "Owner action failed");
                  setStatus({
                    kind: "ok",
                    msg: `Agent revoked.\nTx: ${out.txHash}\n${txLink(out.txHash)}`,
                  });
                })
              }
            >
              2 · Revoke agent (owner)
            </button>
            <button
              disabled={busy}
              onClick={() =>
                run(async () => {
                  setStatus({ kind: "info", msg: "Attempting release (expected to revert)…" });
                  const out = await sendSettle(account!, escrowId, "release");
                  if (out.reverted) {
                    setStatus({
                      kind: "ok",
                      msg: `Blocked as intended — ${out.reason}\nTx: ${out.hash}\n${txLink(out.hash)}`,
                    });
                  } else {
                    setStatus({
                      kind: "bad",
                      msg: `Unexpected: the release went through.\nTx: ${out.hash}`,
                    });
                  }
                })
              }
            >
              3 · Attempt release (blocked)
            </button>
            <button
              className="ghost"
              onClick={() => {
                setEscrowId(null);
                setAgent(null);
                setStatus(null);
              }}
            >
              reset
            </button>
          </>
        )}
      </div>
      {status && <Status kind={status.kind}>{status.msg}</Status>}
    </div>
  );
}

function ExpiryCard({ account, onDone }: { account?: Address; onDone: () => void }) {
  const [escrowId, setEscrowId] = useState<bigint | null>(null);
  const [expiry, setExpiry] = useState<bigint | null>(null);
  const [nowTs, setNowTs] = useState<bigint | null>(null);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState<Notice>(null);

  useEffect(() => {
    if (!escrowId || !expiry) return;
    const t = setInterval(async () => {
      try {
        const block = await publicClient().getBlock({ blockTag: "latest" });
        setNowTs(block.timestamp);
      } catch {
        /* ignore */
      }
    }, 5000);
    return () => clearInterval(t);
  }, [escrowId, expiry]);

  async function run(fn: () => Promise<void>) {
    setBusy(true);
    try {
      await fn();
    } catch (err) {
      setStatus({ kind: "bad", msg: friendlyError(err) });
    } finally {
      setBusy(false);
    }
  }

  const expired = expiry != null && nowTs != null && nowTs > expiry;

  return (
    <div className="card">
      <h2>Guardrail · Session expiry</h2>
      <p className="hint">
        Funds an escrow with a 1-chain-hour window, then tries to release after it has passed.
        Release reverts with <span className="mono">SessionExpired</span>, and the payer
        recovers the funds with <span className="mono">refund</span> — no funds are ever lost.
      </p>
      <div className="row">
        {!escrowId ? (
          <button
            disabled={busy || !account}
            onClick={() =>
              run(async () => {
                setStatus({ kind: "info", msg: "Funding 1 tUSD8 with a short window…" });
                const { id, expiry } = await signAndRelay(account!, {
                  amount: parseUnits("1", 6),
                  maxPerTx: parseUnits("1", 6),
                  payee: DEFAULT_PAYEE,
                  payeeAgentId: BigInt(DEFAULT_AGENT_ID),
                  expirySecs: 3600n,
                  sessionAgent: ZERO,
                });
                setEscrowId(id);
                setExpiry(expiry);
                setStatus({ kind: "ok", msg: `Escrow #${id} funded. Waiting for expiry…` });
                onDone();
              })
            }
          >
            1 · Fund short-window escrow
          </button>
        ) : (
          <>
            <span className="mono">Escrow #{escrowId.toString()}</span>
            {!expired && (
              <span className="hint">Waiting for expiry… (chain time races — usually &lt; 1 min)</span>
            )}
            {expired && (
              <>
                <button
                  disabled={busy}
                  onClick={() =>
                    run(async () => {
                      setStatus({ kind: "info", msg: "Attempting release (expected to revert)…" });
                      const out = await sendSettle(account!, escrowId, "release");
                      if (out.reverted) {
                        setStatus({
                          kind: "ok",
                          msg: `Blocked as intended — ${out.reason}\nTx: ${out.hash}\n${txLink(out.hash)}`,
                        });
                      } else {
                        setStatus({
                          kind: "bad",
                          msg: `Unexpected: the release went through.\nTx: ${out.hash}`,
                        });
                      }
                    })
                  }
                >
                  2 · Attempt release (blocked)
                </button>
                <button
                  className="secondary"
                  disabled={busy}
                  onClick={() =>
                    run(async () => {
                      setStatus({ kind: "info", msg: "Refunding…" });
                      const out = await sendSettle(account!, escrowId, "refund");
                      if (!out.reverted) {
                        setStatus({
                          kind: "ok",
                          msg: `Refunded escrow #${escrowId.toString()}.\nTx: ${out.hash}\n${txLink(out.hash)}`,
                        });
                      } else {
                        setStatus({
                          kind: "bad",
                          msg: `Refund reverted: ${out.reason}\nTx: ${out.hash}`,
                        });
                      }
                    })
                  }
                >
                  3 · Refund (works after expiry)
                </button>
                <button
                  className="ghost"
                  onClick={() => {
                    setEscrowId(null);
                    setExpiry(null);
                    setStatus(null);
                  }}
                >
                  reset
                </button>
              </>
            )}
          </>
        )}
      </div>
      {status && <Status kind={status.kind}>{status.msg}</Status>}
    </div>
  );
}

/* ------------------------------ helpers ------------------------------ */

type SignAndRelayArgs = {
  amount: bigint;
  maxPerTx: bigint;
  payee: Address;
  payeeAgentId: bigint;
  expirySecs: bigint;
  sessionAgent: Address;
};

/** Sign the EIP-3009 authorization in the wallet and let the relayer submit create(). */
async function signAndRelay(
  payer: Address,
  opts: SignAndRelayArgs
): Promise<{ id: bigint; expiry: bigint }> {
  const pc = publicClient();
  const orderId = keccak256(toHex(`aevum-demo-${Date.now()}-${Math.random()}`));
  const latest = await pc.getBlock({ blockTag: "latest" });
  const validAfter = 0n;
  const validBefore = latest.timestamp + 1800n;
  const cfg = {
    orderId,
    payer,
    payee: opts.payee,
    payeeAgentId: opts.payeeAgentId,
    amount: opts.amount,
    maxPerTx: opts.maxPerTx,
    sessionExpiry: latest.timestamp + opts.expirySecs,
    sessionAgent: opts.sessionAgent,
  };

  const nonce = (await pc.readContract({
    address: ESCROW_ADDRESS,
    abi: escrowAbi,
    functionName: "authorizationNonce",
    args: [cfg, validAfter, validBefore],
  })) as `0x${string}`;

  const wc = await walletClientFor(payer);
  const signature = await wc.signTypedData({
    domain: {
      name: "tUSD8",
      version: "2",
      chainId: AEVUM.id,
      verifyingContract: TUSD8_ADDRESS,
    },
        types: {
          ReceiveWithAuthorization: [
            { name: "from", type: "address" },
            { name: "to", type: "address" },
            { name: "value", type: "uint256" },
            { name: "validAfter", type: "uint256" },
            { name: "validBefore", type: "uint256" },
            { name: "nonce", type: "bytes32" },
          ],
        },
        primaryType: "ReceiveWithAuthorization",
        message: {
          from: payer,
          to: ESCROW_ADDRESS,
          value: cfg.amount,
          validAfter,
          validBefore,
          nonce,
        },
      });
  const { v, r, s } = parseSignature(signature as `0x${string}`);

  const res = await fetch("/api/relay", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      cfg: {
        orderId,
        payer: cfg.payer,
        payee: cfg.payee,
        payeeAgentId: cfg.payeeAgentId.toString(),
        amount: cfg.amount.toString(),
        maxPerTx: cfg.maxPerTx.toString(),
        sessionExpiry: cfg.sessionExpiry.toString(),
        sessionAgent: cfg.sessionAgent,
      },
      nonce,
      validAfter: validAfter.toString(),
      validBefore: validBefore.toString(),
      v: String(v),
      r,
      s,
    }),
  });
  const out = await res.json();
  if (!res.ok) throw new Error(out.error || "Relayer failed");
  return { id: BigInt(out.escrowId), expiry: BigInt(out.sessionExpiry) };
}

/** Send release/refund from the connected wallet and decode on-chain reverts. */
async function sendSettle(
  account: Address,
  id: bigint,
  kind: "release" | "refund"
): Promise<{ reverted: boolean; hash: string; reason?: string }> {
  const pc = publicClient();
  const wc = await walletClientFor(account);
  const data = encodeFunctionData({ abi: escrowAbi, functionName: kind, args: [id] });
  const gasPrice = await pc.getGasPrice();
  const hash = await wc.sendTransaction({
    to: ESCROW_ADDRESS,
    data,
    type: "legacy",
    gasPrice,
    gas: 400000n,
  });
  const receipt = await pc.waitForTransactionReceipt({ hash, timeout: 180_000 });
  if (receipt.status === "success") return { reverted: false, hash };
  let reason = "the contract reverted.";
  try {
    await pc.call({ to: ESCROW_ADDRESS, data, account });
  } catch (err) {
    reason = friendlyError(err);
  }
  return { reverted: true, hash, reason };
}

function useLatestBlockTs(enabled: boolean): bigint | null {
  const [ts, setTs] = useState<bigint | null>(null);
  useEffect(() => {
    if (!enabled) return;
    let stop = false;
    const tick = async () => {
      try {
        const block = await publicClient().getBlock({ blockTag: "latest" });
        if (!stop) setTs(block.timestamp);
      } catch {
        /* ignore */
      }
    };
    tick();
    const t = setInterval(tick, 5000);
    return () => {
      stop = true;
      clearInterval(t);
    };
  }, [enabled]);
  return ts;
}
