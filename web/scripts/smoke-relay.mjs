/**
 * End-to-end smoke test for the gasless relayer route (server must be running
 * on localhost:3000). Signs a real EIP-3009 authorization and POSTs it to
 * /api/relay, which submits a real `create()` on Aevum testnet.
 *
 * Usage:
 *   RPC_URL=https://rpc-test.qday.info \
 *   ESCROW_ADDRESS=0x9eD90e296D078Ec4621Dc18d4737dDe951551c88 \
 *   TUSD8_ADDRESS=0x456569838f1d43009A91ebA4263147Afd7233483 \
 *   REGISTRY_ADDRESS=0xF45E7f39Caba1d2055f613970575a7e7069636Be \
 *   PAYER_KEY=0x... \
 *   AMOUNT_HUMAN=0.2 EXPIRY_CHAIN_SECS=3600 \
 *   node scripts/smoke-relay.mjs
 */
import { createPublicClient, defineChain, http, parseSignature, parseUnits } from "viem";
import { privateKeyToAccount } from "viem/accounts";

const RPC = process.env.RPC_URL || "https://rpc-test.qday.info";
const ESCROW = process.env.ESCROW_ADDRESS;
const TUSD8 = process.env.TUSD8_ADDRESS;
const REGISTRY = process.env.REGISTRY_ADDRESS;
const PAYER_KEY = process.env.PAYER_KEY;
const AMOUNT_HUMAN = process.env.AMOUNT_HUMAN || "0.2";
const EXPIRY_CHAIN_SECS = BigInt(process.env.EXPIRY_CHAIN_SECS || "3600");
const RELAY_URL = process.env.RELAY_URL || "http://localhost:3000/api/relay";

if (!ESCROW || !TUSD8 || !REGISTRY || !PAYER_KEY) {
  console.error("Set ESCROW_ADDRESS, TUSD8_ADDRESS, REGISTRY_ADDRESS and PAYER_KEY");
  process.exit(1);
}

const aevum = defineChain({
  id: 44005,
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: [RPC] } },
  blockExplorers: { default: { name: "Aevum", url: "https://explorer-test.qday.info" } },
});

const pc = createPublicClient({ chain: aevum, transport: http(RPC) });
const account = privateKeyToAccount(PAYER_KEY);

const cfgAbi = [
  {
    type: "function",
    name: "authorizationNonce",
    stateMutability: "view",
    inputs: [
      {
        name: "cfg",
        type: "tuple",
        components: [
          { name: "orderId", type: "bytes32" },
          { name: "payer", type: "address" },
          { name: "payee", type: "address" },
          { name: "payeeAgentId", type: "uint256" },
          { name: "amount", type: "uint256" },
          { name: "maxPerTx", type: "uint256" },
          { name: "sessionExpiry", type: "uint256" },
          { name: "sessionAgent", type: "address" },
        ],
      },
      { name: "validAfter", type: "uint256" },
      { name: "validBefore", type: "uint256" },
    ],
    outputs: [{ type: "bytes32" }],
  },
];

const payee = (await pc.readContract({
  address: REGISTRY,
  abi: [
    {
      type: "function",
      name: "getAgentWallet",
      stateMutability: "view",
      inputs: [{ name: "agentId", type: "uint256" }],
      outputs: [{ type: "address" }],
    },
  ],
  functionName: "getAgentWallet",
  args: [1n],
}));

const latest = await pc.getBlock({ blockTag: "latest" });
const orderId = `0x${BigInt(Math.floor(Math.random() * 2 ** 62)).toString(16).padStart(64, "0")}`;
const amount = parseUnits(AMOUNT_HUMAN, 6);
const validAfter = 0n;
const validBefore = latest.timestamp + 1800n;
const cfg = {
  orderId,
  payer: account.address,
  payee,
  payeeAgentId: 1n,
  amount,
  maxPerTx: amount + parseUnits("0.1", 6),
  sessionExpiry: latest.timestamp + EXPIRY_CHAIN_SECS,
  sessionAgent: "0x0000000000000000000000000000000000000000",
};

const nonce = await pc.readContract({
  address: ESCROW,
  abi: cfgAbi,
  functionName: "authorizationNonce",
  args: [cfg, validAfter, validBefore],
});

const signature = await account.signTypedData({
  domain: { name: "tUSD8", version: "2", chainId: 44005, verifyingContract: TUSD8 },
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
    from: account.address,
    to: ESCROW,
    value: amount,
    validAfter,
    validBefore,
    nonce,
  },
});
const { v, r, s } = parseSignature(signature);

console.log("Payer:", account.address);
console.log("Payee (agent 1):", payee);
console.log("Amount:", AMOUNT_HUMAN, "tUSD8");
console.log("Posting to relayer…");

const res = await fetch(RELAY_URL, {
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
console.log("HTTP", res.status, JSON.stringify(out, null, 2));
if (res.ok && out.escrowId) {
  console.log("SMOKE OK — escrow id", out.escrowId, "tx", out.txHash);
} else {
  console.error("SMOKE FAILED");
  process.exit(1);
}
