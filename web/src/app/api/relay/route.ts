import {
  createPublicClient,
  decodeEventLog,
  encodeFunctionData,
  http,
  type Address,
} from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { AEVUM, ESCROW_ADDRESS } from "../../../lib/chains";
import { escrowAbi } from "../../../lib/abi";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const pc = createPublicClient({ chain: AEVUM, transport: http() });

function relayerAccount() {
  const key = process.env.RELAYER_PRIVATE_KEY;
  if (!key || /^0x0+$/.test(key)) return undefined;
  return privateKeyToAccount(key as `0x${string}`);
}

function parseBody(body: unknown) {
  const b = body as Record<string, unknown>;
  const cfgRaw = b.cfg as Record<string, string> | undefined;
  if (!cfgRaw) throw new Error("Missing cfg");
  const hex32 = (v: unknown, name: string) => {
    if (typeof v !== "string" || !/^0x[0-9a-fA-F]{64}$/.test(v))
      throw new Error(`Invalid ${name}`);
    return v as `0x${string}`;
  };
  const addr = (v: unknown, name: string) => {
    if (typeof v !== "string" || !/^0x[0-9a-fA-F]{40}$/.test(v))
      throw new Error(`Invalid ${name}`);
    return v as Address;
  };
  const uint = (v: unknown, name: string) => {
    if (typeof v !== "string" || !/^\d+$/.test(v)) throw new Error(`Invalid ${name}`);
    return BigInt(v);
  };
  const cfg = {
    orderId: hex32(cfgRaw.orderId, "orderId"),
    payer: addr(cfgRaw.payer, "payer"),
    payee: addr(cfgRaw.payee, "payee"),
    payeeAgentId: uint(cfgRaw.payeeAgentId, "payeeAgentId"),
    amount: uint(cfgRaw.amount, "amount"),
    maxPerTx: uint(cfgRaw.maxPerTx, "maxPerTx"),
    sessionExpiry: uint(cfgRaw.sessionExpiry, "sessionExpiry"),
    sessionAgent: addr(cfgRaw.sessionAgent, "sessionAgent"),
  } as const;
  const nonce = hex32(b.nonce, "nonce");
  const validAfter = uint(b.validAfter, "validAfter");
  const validBefore = uint(b.validBefore, "validBefore");
  const v = Number(b.v);
  if (!Number.isInteger(v) || (v !== 27 && v !== 28)) throw new Error("Invalid v");
  const r = hex32(b.r, "r");
  const s = hex32(b.s, "s");
  return { cfg, nonce, validAfter, validBefore, v, r, s };
}

export async function POST(req: Request) {
  try {
    const account = relayerAccount();
    if (!account) {
      return Response.json(
        { error: "Relayer is not configured: set RELAYER_PRIVATE_KEY in web/.env.local" },
        { status: 500 }
      );
    }
    const { cfg, nonce, validAfter, validBefore, v, r, s } = parseBody(await req.json());

    // Basic sanity before touching the chain.
    if (cfg.amount <= 0n) throw new Error("Amount must be positive");
    if (cfg.payee === "0x0000000000000000000000000000000000000000")
      throw new Error("Payee must not be zero");
    if (cfg.payer === "0x0000000000000000000000000000000000000000")
      throw new Error("Payer must not be zero");
    if (validBefore <= BigInt(Math.floor(Date.now() / 1000)))
      throw new Error("Authorization has already expired");

    // The signature only covers these terms via this exact nonce — never relay a
    // create whose derived nonce differs from the signed one.
    const derived = (await pc.readContract({
      address: ESCROW_ADDRESS,
      abi: escrowAbi,
      functionName: "authorizationNonce",
      args: [cfg, validAfter, validBefore],
    })) as `0x${string}`;
    if (derived !== nonce) throw new Error("Nonce mismatch: terms do not match the signature");

    const data = encodeFunctionData({
      abi: escrowAbi,
      functionName: "create",
      args: [
        cfg,
        { validAfter, validBefore, v, r, s },
      ],
    });

    // Simulate first so callers get a clean revert reason instead of a mined failure.
    await pc.call({ to: ESCROW_ADDRESS, data, account: account.address });

    const gasPrice = await pc.getGasPrice();
    const estimated = await pc.estimateGas({
      to: ESCROW_ADDRESS,
      data,
      account: account.address,
    });
    const hash = await sendLegacy(account, ESCROW_ADDRESS, data, gasPrice, (estimated * 14n) / 10n);
    const receipt = await pc.waitForTransactionReceipt({ hash, timeout: 180_000 });
    if (receipt.status !== "success") {
      return Response.json(
        { error: "Create transaction reverted on-chain", txHash: hash },
        { status: 502 }
      );
    }
    let escrowId: string | undefined;
    for (const log of receipt.logs) {
      try {
        const ev = decodeEventLog({ abi: escrowAbi, data: log.data, topics: log.topics });
        if (ev.eventName === "EscrowCreated") {
          escrowId = (ev.args as { id: bigint }).id.toString();
          break;
        }
      } catch {
        /* unrelated log */
      }
    }
    return Response.json({ txHash: hash, escrowId, sessionExpiry: cfg.sessionExpiry.toString() });
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return Response.json({ error: message }, { status: 400 });
  }
}

/** Aevum accepts legacy (type-0) transactions most reliably. */
async function sendLegacy(
  account: ReturnType<typeof privateKeyToAccount>,
  to: Address,
  data: `0x${string}`,
  gasPrice: bigint,
  gas: bigint
): Promise<`0x${string}`> {
  const nonce = await pc.getTransactionCount({ address: account.address });
  return account.signTransaction({
    to,
    data,
    gasPrice,
    gas,
    nonce,
    chainId: AEVUM.id,
    type: "legacy",
  }).then((raw) => pc.sendRawTransaction({ serializedTransaction: raw }));
}
