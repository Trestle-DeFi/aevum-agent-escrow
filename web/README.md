# Aevum Agent Escrow — Demo UI

Three-screen demo for the live escrow at
[`0x9eD90e296D078Ec4621Dc18d4737dDe951551c88`](https://explorer-test.qday.info/address/0x9eD90e296D078Ec4621Dc18d4737dDe951551c88)
(QDay Aevum testnet, chain 44005). Built with Next.js (App Router) + [viem](https://viem.sh); no
wallet SDKs — plain injected-wallet (`window.ethereum`) flows with MetaMask/Rabby.

## Demo video

[https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4](https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4) — a 2:30 walkthrough of gasless funding, delivery and release, on-chain proof, and the spend-cap, revocation, and expiry guardrails.

## Screens

1. **Fund escrow (gasless)** — build escrow terms, compute the on-chain
   `authorizationNonce`, sign the EIP-3009 `ReceiveWithAuthorization` typed data in your
   wallet, and the server-side relayer submits `create()` and pays the gas. Every term
   (payee, agent id, amount, cap, session window, agent, validity window) is committed to
   the signature.
2. **Deliver & release** — load any escrow, see its payee-vs-registry wallet match, cap and
   expiry status, then `release` (payer / session agent) or `refund` (payer, after expiry).
3. **Guardrails** — three guided flows with plain-language error decoding:
   - **Spend cap**: amount > `maxPerTx` → release reverts `OverLimit`.
   - **Agent kill-switch**: owner `revokeAgent` → release reverts `AgentRevokedError`.
   - **Session expiry**: release after expiry reverts `SessionExpired`, then `refund` succeeds.

Reverted transactions are broadcast for real (explorer links included) and their revert
reasons are decoded from the escrow's custom errors.

## Run locally

```bash
cd web
npm install
cp .env.example .env.local
# Edit .env.local:
#   RELAYER_PRIVATE_KEY — a test wallet with a little tQDAY (submits create(), pays gas)
#   OWNER_PRIVATE_KEY   — the escrow owner key (for the revokeAgent guardrail demo)
npm run dev
# → http://localhost:3000
```

Connect a wallet holding tUSD8 (faucet: <https://faucet.qday.info>) — that wallet is the
payer. The payer needs no tQDAY for funding (gasless), only for release/refund.

## Configuration

All chain settings are env-driven (see `.env.example`): RPC URL, explorer, chain id, escrow
/ tUSD8 / registry addresses and the default payee (ERC-8004 agent 1).

## Deployment

The app can be deployed to Netlify as a Next.js application. Netlify's Git integration
rebuilds and redeploys it after each push to the deployment branch. The App Router API routes
are deployed as serverless functions; required secrets must be configured only in the hosting
provider's server-side environment.

## Notes

- **tUSD8 has 6 decimals** (verified on-chain: `decimals() == 6`; 1 tUSD8 = 1,000,000 base
  units). All amounts in this UI use 6-decimal parsing.
- **Aevum testnet block timestamps race ahead of wall clock** (an hour of chain time can
  pass between two transactions). Session-window presets are therefore labeled in
  *chain time*; the "short window" preset expires within minutes of wall time.
- Transactions are sent as legacy (type-0) — Aevum rejects some EIP-1559 fields.
- `eth_getLogs` is limited to 1,000-block ranges on Aevum; the UI reads escrows by id and
  from transaction receipts instead of scanning history.
- The relayer only ever calls `create()` on the escrow, simulates first, verifies that the
  derived nonce matches the signed one, and rate is bounded by its own tQDAY balance.
- The owner route exists for the kill-switch demo only. In production this role should be
  a multisig behind a timelock — see the escrow README's "Trust & limitations".
