# Judging Criteria Mapping — Aevum Agent Escrow

Maps live Aevum testnet explorer tx hashes to the 7 hackathon judging criteria.
Proof tx hashes are filled in from the live demo runs (see the Proof transactions table below).

| # | Criterion | What we demo | Tx hash (Aevum explorer) | Status |
|---|-----------|--------------|--------------------------|--------|
| 1 | UX & presentation | 3-screen UI: fund → deliver → release/refund; plain-language errors | — | pending |
| 2 | Demo clear & structured | 3–5 min video: agent funds, seller delivers, release fires; on-chain state changes visible | — | pending |
| 3 | Documentation | README + JUDGING.md + architecture + env vars + repro steps | — | pending |
| 4 | Innovation & originality | Conditional agent escrow + EIP-3009 gasless funding + ERC-8004 payee gate on Aevum | — | pending |
| 5 | Technical quality & platform integration | Smart account + session-key spend limits (`maxPerTx`), spend caps, revocation (`revokeAgent`) | — | pending |
| 6 | Real-world utility & market potential | Agent-to-agent commerce, machine-to-machine payments, dispute-free conditional release | — | pending |
| 7 | Safety, trust & controls | `revokeAgent` kill-switch, `sessionExpiry`, `maxPerTx`, payee verification, instant revocation | — | pending |

## Contract addresses (Aevum testnet, chain 44005)

| Contract | Address | Explorer link |
|----------|---------|---------------|
| AevumAgentEscrow | 0x9eD90e296D078Ec4621Dc18d4737dDe951551c88 | https://explorer-test.qday.info/address/0x9eD90e296D078Ec4621Dc18d4737dDe951551c88 |
| tUSD8 | 0x456569838f1d43009A91ebA4263147Afd7233483 | https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483 |
| ERC-8004 Registry | 0xF45E7f39Caba1d2055f613970575a7e7069636Be | https://explorer-test.qday.info/address/0xF45E7f39Caba1d2055f613970575a7e7069636Be |

**Deployment:** tx `0xbbe67e6f2d5076f9f33b7a1b3d05b614ebc897721722c76b9e94761c4ec7459f` — verified on Blockscout (Solidity v0.8.24, shanghai, fully verified). The deployed bytecode is reproducible from this repository's committed source.

## Proof transactions (live, chain 44005)

| Step | What it shows | Tx hash | Status |
|------|---------------|---------|--------|
| Deployment | Contract creation, verified source | `0xbbe67e6f2d5076f9f33b7a1b3d05b614ebc897721722c76b9e94761c4ec7459f` | ✅ |
| Create (gasless) | EIP-3009 signed funding locks tUSD8 in escrow | pending | ⏳ |
| Release | Payee gate passes, tUSD8 settles to ERC-8004 agent wallet | pending | ⏳ |
| Over-limit guardrail | `release` reverts `OverLimit` when `amount > maxPerTx` | pending | ⏳ |
| Revoked-agent guardrail | `release` reverts `AgentRevokedError` after `revokeAgent` | pending | ⏳ |
| Expired-session refund | `refund` returns funds to payer strictly after `sessionExpiry` | pending | ⏳ |

## Demo flow (3–5 min video)

1. **Fund**: Buyer agent signs EIP-3009 auth off-chain; relayer calls `create`; tUSD8 locked in escrow. Show tx hash + explorer.
2. **Deliver**: Seller agent delivers the service/digital good.
3. **Release**: Buyer calls `release`; payee verified via ERC-8004 registry; funds transfer. Show tx hash + explorer.
4. **Guardrails**: Attempt over-limit payout → blocked (`maxPerTx`). Revoke session agent → all escrows block (`revokeAgent`). Expired session → refund only (`sessionExpiry`).
