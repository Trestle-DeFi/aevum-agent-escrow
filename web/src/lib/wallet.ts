"use client";

import {
  createPublicClient,
  createWalletClient,
  custom,
  decodeErrorResult,
  http,
  type Address,
} from "viem";
import { AEVUM, ESCROW_ADDRESS, TUSD8_ADDRESS } from "./chains";
import { ERROR_HELP, escrowAbi, tusd8Abi } from "./abi";

export type Eth = {
  request: (args: { method: string; params?: unknown[] | object }) => Promise<unknown>;
  on?: (...args: unknown[]) => void;
  removeListener?: (...args: unknown[]) => void;
};

export function injected(): Eth | undefined {
  return (globalThis as { ethereum?: Eth }).ethereum;
}

export function publicClient() {
  return createPublicClient({ chain: AEVUM, transport: http() });
}

export async function connect(): Promise<Address> {
  const eth = injected();
  if (!eth) throw new Error("No browser wallet found. Install MetaMask or Rabby.");
  const accounts = (await eth.request({
    method: "eth_requestAccounts",
  })) as string[];
  return accounts[0] as Address;
}

export async function ensureAevumChain(): Promise<void> {
  const eth = injected();
  if (!eth) return;
  const chainIdHex = (await eth.request({ method: "eth_chainId" })) as string;
  if (parseInt(chainIdHex, 16) === AEVUM.id) return;
  try {
    await eth.request({
      method: "wallet_switchEthereumChain",
      params: [{ chainId: "0x" + AEVUM.id.toString(16) }],
    });
  } catch {
    await eth.request({
      method: "wallet_addEthereumChain",
      params: [
        {
          chainId: "0x" + AEVUM.id.toString(16),
          chainName: AEVUM.name,
          nativeCurrency: AEVUM.nativeCurrency,
          rpcUrls: AEVUM.rpcUrls.default.http,
          blockExplorers: [{ name: "Aevum Explorer", url: AEVUM.blockExplorers.default.url }],
        },
      ],
    });
  }
}

export async function walletClientFor(account: Address) {
  const eth = injected();
  if (!eth) throw new Error("No browser wallet found.");
  return createWalletClient({ account, chain: AEVUM, transport: custom(eth) });
}

export async function fetchBalances(account: Address) {
  const pc = publicClient();
  const [native, token] = await Promise.all([
    pc.getBalance({ address: account }),
    pc.readContract({
      address: TUSD8_ADDRESS,
      abi: tusd8Abi,
      functionName: "balanceOf",
      args: [account],
    }),
  ]);
  return { native, token: token as bigint };
}

export async function nextEscrowId(): Promise<bigint> {
  const pc = publicClient();
  return (await pc.readContract({
    address: ESCROW_ADDRESS,
    abi: escrowAbi,
    functionName: "nextId",
  })) as bigint;
}

/** Pull a `0x…` revert-data string out of arbitrary wallet/RPC error objects. */
export function extractRevertData(err: unknown): string | undefined {
  const seen = new Set<unknown>();
  let cur: unknown = err;
  while (cur && typeof cur === "object" && !seen.has(cur)) {
    seen.add(cur);
    const rec = cur as Record<string, unknown>;
    for (const key of ["data", "revertData", "innerHash", "raw"]) {
      const v = rec[key];
      if (typeof v === "string" && v.startsWith("0x") && v.length >= 10) return v;
    }
    cur = rec["cause"] ?? rec["error"];
  }
  // Fallback: scan the message for embedded revert data.
  const msg = err instanceof Error ? err.message : String(err);
  const m = msg.match(/0x[0-9a-fA-F]{8,}/);
  return m ? m[0] : undefined;
}

/** Decode revert data against the escrow ABI and produce a plain-language message. */
export function friendlyError(err: unknown): string {
  const data = extractRevertData(err);
  if (data) {
    try {
      const decoded = decodeErrorResult({ abi: escrowAbi, data: data as `0x${string}` });
      return ERROR_HELP[decoded.errorName] || `Contract error: ${decoded.errorName}`;
    } catch {
      /* not an escrow error — fall through */
    }
  }
  const msg = err instanceof Error ? err.message : String(err);
  for (const name of Object.keys(ERROR_HELP)) {
    if (msg.includes(name)) return ERROR_HELP[name];
  }
  if (msg.includes("User rejected")) return "You rejected the request in your wallet.";
  return msg.slice(0, 300);
}
