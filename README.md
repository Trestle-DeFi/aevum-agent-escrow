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
| `AevumAgentEscrow` | TBD — deploy to Aevum testnet | TBD |
| tUSD8 | `0x456569838f1d43009A91ebA4263147Afd7233483` | TBD |
| ERC-8004 Registry | `0xF45E7f39Caba1d2055f613970575a7e7069636Be` | TBD |

> Explorer source verification isn't live yet — contract addresses + a link to this repo's exact commit serve as proof of deployment.

## Guardrails (demo-ready)

- `maxPerTx` — blocks payouts over the per-escrow cap (prompt-injection / over-limit demo)
- `sessionExpiry` — escrows expire; refunds only after expiry
- `revokeAgent(address)` — instant kill-switch; owner revokes a session agent, all its escrows block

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
- Demo video: 3–5 min walkthrough (fund → deliver → release / refund / revoke)
- Live deployment: verified on Aevum testnet, explorer hashes in `JUDGING.md`

Deadline: 11 Dec 2026, 08:00 UTC.
