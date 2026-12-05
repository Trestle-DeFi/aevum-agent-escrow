# Judging Criteria Mapping — Aevum Agent Escrow

Maps live Aevum testnet explorer tx hashes to the 7 hackathon judging criteria.
Fill in hashes after deployment.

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
| AevumAgentEscrow | TBD | TBD |
| tUSD8 | 0x456569838f1d43009A91ebA4263147Afd7233483 | TBD |
| ERC-8004 Registry | 0xF45E7f39Caba1d2055f613970575a7e7069636Be | TBD |

## Demo flow (3–5 min video)

1. **Fund**: Buyer agent signs EIP-3009 auth off-chain; relayer calls `create`; tUSD8 locked in escrow. Show tx hash + explorer.
2. **Deliver**: Seller agent delivers the service/digital good.
3. **Release**: Buyer calls `release`; payee verified via ERC-8004 registry; funds transfer. Show tx hash + explorer.
4. **Guardrails**: Attempt over-limit payout → blocked (`maxPerTx`). Revoke session agent → all escrows block (`revokeAgent`). Expired session → refund only (`sessionExpiry`).
