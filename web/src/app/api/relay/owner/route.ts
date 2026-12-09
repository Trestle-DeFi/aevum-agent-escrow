import {
  createPublicClient,
  encodeFunctionData,
  getAddress,
  http,
  type Address,
} from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { AEVUM, ESCROW_ADDRESS } from "../../../../lib/chains";
import { escrowAbi } from "../../../../lib/abi";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const pc = createPublicClient({ chain: AEVUM, transport: http() });

function ownerAccount() {
  const key = process.env.OWNER_PRIVATE_KEY;
  if (!key || /^0x0+$/.test(key)) return undefined;
  return privateKeyToAccount(key as `0x${string}`);
}

/**
 * Demo-only owner action: revoke a session agent (the Guardrails kill-switch demo).
 * The escrow owner is a hot EOA on a testnet; in production this role should be a
 * multisig behind a timelock.
 */
export async function POST(req: Request) {
  try {
    const account = ownerAccount();
    if (!account) {
      return Response.json(
        { error: "Owner action not configured: set OWNER_PRIVATE_KEY in web/.env.local" },
        { status: 500 }
      );
    }
    const body = (await req.json()) as { agent?: string };
    if (!body.agent || !/^0x[0-9a-fA-F]{40}$/.test(body.agent)) {
      throw new Error("Invalid agent address");
    }
    const agent = getAddress(body.agent) as Address;
    if (agent === "0x0000000000000000000000000000000000000000") {
      throw new Error("Agent must not be zero");
    }

    const owner = (await pc.readContract({
      address: ESCROW_ADDRESS,
      abi: escrowAbi,
      functionName: "owner",
    })) as Address;
    if (account.address.toLowerCase() !== owner.toLowerCase()) {
      return Response.json(
        { error: `Configured OWNER_PRIVATE_KEY is not the contract owner (${owner})` },
        { status: 403 }
      );
    }

    const data = encodeFunctionData({ abi: escrowAbi, functionName: "revokeAgent", args: [agent] });
    await pc.call({ to: ESCROW_ADDRESS, data, account: account.address });

    const gasPrice = await pc.getGasPrice();
    const estimated = await pc.estimateGas({
      to: ESCROW_ADDRESS,
      data,
      account: account.address,
    });
    const nonce = await pc.getTransactionCount({ address: account.address });
    const raw = await account.signTransaction({
      to: ESCROW_ADDRESS,
      data,
      gasPrice,
      gas: (estimated * 14n) / 10n,
      nonce,
      chainId: AEVUM.id,
      type: "legacy",
    });
    const hash = await pc.sendRawTransaction({ serializedTransaction: raw });
    const receipt = await pc.waitForTransactionReceipt({ hash, timeout: 180_000 });
    if (receipt.status !== "success") {
      return Response.json({ error: "Revoke transaction reverted", txHash: hash }, { status: 502 });
    }
    return Response.json({ txHash: hash });
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    return Response.json({ error: message }, { status: 400 });
  }
}
