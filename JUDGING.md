# Judging Criteria Mapping — Aevum Agent Escrow

Maps live Aevum testnet explorer tx hashes to the 7 hackathon judging criteria.
Proof tx hashes are filled in from the live demo runs (see the Proof transactions table below).

| # | Criterion | What we demo | Tx hash (Aevum explorer) | Status |
|---|-----------|--------------|--------------------------|--------|
| 1 | UX & presentation | 3-screen UI: fund → deliver → release/refund; plain-language errors | see Proof transactions | UI live |
| 2 | Demo clear & structured | 3–5 min video: agent funds, seller delivers, release fires; on-chain state changes visible | see Proof transactions | video pending |
| 3 | Documentation | README + JUDGING.md + architecture + env vars + repro steps | see Proof transactions | done |
| 4 | Innovation & originality | Conditional agent escrow + EIP-3009 gasless funding + ERC-8004 payee gate on Aevum | Create #1, Release #1 | live tx captured |
| 5 | Technical quality & platform integration | Session-agent spend limits (`maxPerTx`), spend caps, revocation (`revokeAgent`), verified Shanghai bytecode | Create #4, Release #4 | live tx captured |
| 6 | Real-world utility & market potential | Agent-to-agent commerce, machine-to-machine payments, dispute-free conditional release | Create #1, Release #1, Refunds | live tx captured |
| 7 | Safety, trust & controls | `revokeAgent` kill-switch, `sessionExpiry`, `maxPerTx`, payee verification, instant revocation | Releases #2/#4/#5 reverts, `revokeAgent` | live tx captured |

Reproduce the on-chain flow with `script/LiveDemo.s.sol` (chain 44005 guard; steps: `create`, `release`, `refund`, `revoke` via `DEMO_STEP`; run with `--broadcast --legacy`).

## Contract addresses (Aevum testnet, chain 44005)

| Contract | Address | Explorer link |
|----------|---------|---------------|
| AevumAgentEscrow | 0x9eD90e296D078Ec4621Dc18d4737dDe951551c88 | https://explorer-test.qday.info/address/0x9eD90e296D078Ec4621Dc18d4737dDe951551c88 |
| tUSD8 | 0x456569838f1d43009A91ebA4263147Afd7233483 | https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483 |
| ERC-8004 Registry | 0xF45E7f39Caba1d2055f613970575a7e7069636Be | https://explorer-test.qday.info/address/0xF45E7f39Caba1d2055f613970575a7e7069636Be |

**Deployment:** tx `0xbbe67e6f2d5076f9f33b7a1b3d05b614ebc897721722c76b9e94761c4ec7459f` — verified on Blockscout (Solidity v0.8.24, shanghai, fully verified). The deployed bytecode is reproducible from this repository's committed source.

## Proof transactions (live, chain 44005)

All transactions are from/to the deployed escrow `0x9eD90e296D078Ec4621Dc18d4737dDe951551c88`.
Revert-reason proofs were additionally verified by simulating the exact call from the payer
(`OverLimit` = `0xb92612ed`, `SessionExpired` = `0x1fd05a4a`, `AgentRevokedError` = `0xaed55b89`).

| Step | What it shows | Tx hash | Status |
|------|---------------|---------|--------|
| Deployment | Contract creation, verified source | `0xbbe67e6f2d5076f9f33b7a1b3d05b614ebc897721722c76b9e94761c4ec7459f` | ✅ |
| Create #1 (gasless) | EIP-3009 signed funding: 1 tUSD8 locked by payer signature, relayer-free | `0xd2a5952d3d22a675a0cedb52a1a72223c303972e3928a4427789ba1ac11076d0` | ✅ |
| Release #1 | Payee gate passes; 1 tUSD8 settles to the ERC-8004 agent wallet | `0x9cf9630825cb9f533cd36ec85b79a1135fc806975318c100b78479e5ab07fe0d` | ✅ |
| Create #2 | 2 tUSD8 escrow with 420s session window | `0xf92d95e586a65fd8115039b31bef321baebfc47f5c9374b8ef69155764054192` | ✅ |
| Release #2 after expiry | `release` reverts `SessionExpired` once the window closes | `0x2da8795b337dc021a27dc44d056d403c1962199701619d6d97403ac5f942c2f4` | ✅ |
| Refund #2 | Payer recovers 2 tUSD8 strictly after `sessionExpiry` | `0xfb529286ceb4b4d36fee60682fa70e825ae105b1171e84869b1238e77ab90fa0` | ✅ |
| Refund #3 | Second expiry refund | `0x35d9210fc4c11527affd28beaab56cace8137b8ba2b45976b9510650568ae73f` | ✅ |
| Create #4 (over-limit) | 2 tUSD8 escrow with `maxPerTx` = 1 tUSD8 | `0x9e9ab840bba19a1e5f6d50ebf880e5eb7a8bf273bc93906308598ae23b30d151` | ✅ |
| Release #4 over-limit | `release` reverts `OverLimit`: payout exceeds the signed cap | `0x9361300cadcb59090fec99a20056787d4ab100efcf0d1da9dc3316eb502179d5` | ✅ |
| Create #5 (delegated) | 1 tUSD8 escrow delegated to session agent `0x…dEaD` | `0xb12d823d266fa9aff9d23a111bdc13cb3e45401c2dc537e963bb4630be2d9091` | ✅ |
| `revokeAgent` kill-switch | Owner instantly revokes the session agent | `0xf80b0bb39cc990f064ff534f3472a27ac0c3fc393eac3f8f4bd6f7f88a3ce971` | ✅ |
| Release #5 after revocation | `release` reverts `AgentRevokedError` — every escrow of the agent blocks | `0xdebd7a1c2d211c3ca0aeb9009bad0233498a1fb0e4f86e0c581c17d630bb2fe3` | ✅ |

**Note on Aevum testnet timing:** block timestamps on chain 44005 race far ahead of wall clock
(an hour of chain time can pass between two transactions). Session windows are therefore
expressed in *chain seconds*; the demo scripts use long windows for flows that must stay
releasable and short windows when expiry is the point being demonstrated.

## Demo flow (3–5 min video)

1. **Fund**: Buyer agent signs EIP-3009 auth off-chain; relayer calls `create`; tUSD8 locked in escrow. Show tx hash + explorer.
2. **Deliver**: Seller agent delivers the service/digital good.
3. **Release**: Buyer calls `release`; payee verified via ERC-8004 registry; funds transfer. Show tx hash + explorer.
4. **Guardrails**: Attempt over-limit payout → blocked (`maxPerTx`). Revoke session agent → all escrows block (`revokeAgent`). Expired session → refund only (`sessionExpiry`).
