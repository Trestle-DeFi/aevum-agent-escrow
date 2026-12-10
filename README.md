# Aevum Agent Escrow

Conditional agent-to-agent escrow on QDay Aevum testnet (chain ID 44005), settling tUSD8.
Built for the Aevum Builder Challenge #1 (DoraHacks) — Native AI Assistants + Decentralized Payments tracks.

## What it does

An autonomous agent (buyer) locks tUSD8 into a conditional escrow. A seller agent delivers, and funds release only when:
1. The escrow is within its session window (`sessionExpiry`)
2. The session agent is not revoked (`revokeAgent` kill-switch)
3. The payout is within the per-tx cap (`maxPerTx`)
4. The payee is verified in the ERC-8004 registry (Confirmation of Payee)

Funding is gasless for the payer: they sign an EIP-3009 `ReceiveWithAuthorization` off-chain, and any relayer submits it on-chain.

## Platform specifics (Aevum testnet)

| Item | Value |
|------|-------|
| Chain ID | `44005` |
| RPC | `https://rpc-test.qday.info` |
| Explorer | `https://explorer-test.qday.info` |
| Gas token | tQDAY (18 decimals, ~1 gwei) |
| EVM version | **Shanghai** |
| tUSD8 | `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals, EIP-3009) |
| ERC-8004 Registry | `0xF45E7f39Caba1d2055f613970575a7e7069636Be` |

## Contracts

| Contract | Address | Explorer |
|----------|---------|----------|
| `AevumAgentEscrow` | `0x9eD90e296D078Ec4621Dc18d4737dDe951551c88` | [View](https://explorer-test.qday.info/address/0x9eD90e296D078Ec4621Dc18d4737dDe951551c88) |
| tUSD8 | `0x456569838f1d43009A91ebA4263147Afd7233483` | [View](https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483) |
| ERC-8004 Registry | `0xF45E7f39Caba1d2055f613970575a7e7069636Be` | [View](https://explorer-test.qday.info/address/0xF45E7f39Caba1d2055f613970575a7e7069636Be) |

## Live deployment (9 Dec 2026)

| Item | Value |
|------|-------|
| Deployment tx | `0xbbe67e6f2d5076f9f33b7a1b3d05b614ebc897721722c76b9e94761c4ec7459f` |
| Deployer / owner | `0x9280b24542a52cEE54a78dB65A497D8BeC4BAB94` |
| Verified | ✅ Blockscout, fully verified — Solidity `v0.8.24+commit.e11b9ed9`, `shanghai`, optimizer on (GUID: `9ed90e296d078ec4621dc18d4737dde951551c886b18800f`) |
| Gas used | 1,134,729 @ 1 gwei ≈ 0.001135 tQDAY |

The deployed bytecode is reproducible from this repository at the commit referenced in the submission (Solidity 0.8.24, Shanghai EVM, optimizer 200 runs).

## Guardrails (demo-ready)

- `maxPerTx` — caps the payout: `release` pays the full escrow amount in one settlement and reverts with `OverLimit` if `amount > maxPerTx`. The payer signs both values, so the cap always bounds what the session agent can move.
- `sessionExpiry` — escrows expire; release is allowed up to and including the expiry timestamp, refunds only strictly after it
- `revokeAgent(address)` — instant kill-switch; the owner revokes a session agent and every escrow delegating to it blocks (including payer-initiated releases) until the session expires

## Trust & limitations

Read before integrating:

- **The contract owner is a hot EOA with unconditional powers.** `cancel(id)` refunds the payer at any time — even after the seller delivered but before release — and `revokeAgent` is permanent (no un-revoke). There is no `transferOwnership` or timelock. In production this role should be a multisig with a time-locked cancel.
- **`release` is an attestation, not proof of delivery.** The contract trusts the payer (or delegated session agent) to release only after delivery. A dispute window or delivery attestation is future work.
- **The payee is checked at release time.** If the ERC-8004 registrant changes `getAgentWallet(agentId)` after funding, release reverts (`PayeeWalletMismatch`) until the session expires and the payer refunds.
- **Order ids are client-generated `bytes32`.** They are globally unique on this contract; a predictable id can be reserved by an unrelated party, making a targeted `create` revert (`OrderAlreadyUsed`). Clients must use random 32-byte ids — the demo UI does.
- **An escrow signed with `amount > maxPerTx` can never be released**; the payer can only refund after expiry. Clients should always set `maxPerTx >= amount`.

## Demo UI

A three-screen demo app lives in `web/` (Next.js + viem): **Fund** (EIP-3009 signature, relayer submits `create` gaslessly), **Release** (payer or session agent settles), **Guardrails** (over-limit, revoked-agent and expired-refund paths with plain-language errors). See `web/README.md`.

A 2:30 narrated walkthrough with subtitles is available at [https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4](https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4).

## Judging criteria mapping

See `JUDGING.md` — maps live Aevum explorer tx hashes to all 7 judging criteria.

## Local development

```bash
# Install Foundry
curl -L https://foundry.paradigm.xyz | bash
foundryup

# Copy env
cp .env.example .env
# Edit .env with your deployer key + Aevum RPC

# Run tests (Shanghai EVM)
forge test

# Deploy to Aevum testnet
source .env
forge script script/Deploy.s.sol --rpc-url $AEVUM_RPC_URL --private-key $DEPLOYER_PRIVATE_KEY --broadcast --legacy
```

## Submission

- GitHub repo: this repo
- Demo video: [https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4](https://aevum-agent.netlify.app/aevum-agent-escrow-demo.mp4) — 2:30 walkthrough (fund → deliver → release / refund / revoke)
- Live deployment: verified on Aevum testnet, explorer hashes in `JUDGING.md`

Deadline: 11 Dec 2026, 08:00 UTC.
