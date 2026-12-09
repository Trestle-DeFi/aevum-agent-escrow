import { defineChain, type Address } from "viem";

export const AEVUM = defineChain({
  id: Number(process.env.NEXT_PUBLIC_CHAIN_ID || 44005),
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: {
    default: {
      http: [process.env.NEXT_PUBLIC_RPC_URL || "https://rpc-test.qday.info"],
    },
  },
  blockExplorers: {
    default: {
      name: "Aevum Explorer",
      url: process.env.NEXT_PUBLIC_EXPLORER_URL || "https://explorer-test.qday.info",
    },
  },
});

export const ESCROW_ADDRESS = (
  process.env.NEXT_PUBLIC_ESCROW_ADDRESS ||
  "0x9eD90e296D078Ec4621Dc18d4737dDe951551c88"
) as Address;

export const TUSD8_ADDRESS = (
  process.env.NEXT_PUBLIC_TUSD8_ADDRESS ||
  "0x456569838f1d43009A91ebA4263147Afd7233483"
) as Address;

export const REGISTRY_ADDRESS = (
  process.env.NEXT_PUBLIC_REGISTRY_ADDRESS ||
  "0xF45E7f39Caba1d2055f613970575a7e7069636Be"
) as Address;

export const DEFAULT_PAYEE = (
  process.env.NEXT_PUBLIC_DEFAULT_PAYEE ||
  "0xd30D72981F2f735fd41e293b37d80F83cbbCC5d9"
) as Address;

export const DEFAULT_AGENT_ID = Number(
  process.env.NEXT_PUBLIC_DEFAULT_AGENT_ID || 1
);

export const EXPLORER_URL =
  process.env.NEXT_PUBLIC_EXPLORER_URL || "https://explorer-test.qday.info";

export function txLink(hash: string): string {
  return `${EXPLORER_URL}/tx/${hash}`;
}

export function addressLink(addr: string): string {
  return `${EXPLORER_URL}/address/${addr}`;
}

/**
 * Aevum testnet block timestamps race far ahead of wall clock (an hour of
 * chain time can pass between two transactions). Session windows are therefore
 * expressed in *chain seconds*; these presets say so explicitly.
 */
export const EXPIRY_PRESETS = [
  { label: "24 chain-hours (safe for release)", secs: 86_400 },
  { label: "6 chain-hours", secs: 21_600 },
  { label: "1 chain-hour (short — expires quickly)", secs: 3_600 },
];
