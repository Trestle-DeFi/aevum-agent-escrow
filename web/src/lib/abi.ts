export const escrowAbi = [
  {
    type: "function",
    name: "create",
    stateMutability: "nonpayable",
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
      {
        name: "auth",
        type: "tuple",
        components: [
          { name: "validAfter", type: "uint256" },
          { name: "validBefore", type: "uint256" },
          { name: "v", type: "uint8" },
          { name: "r", type: "bytes32" },
          { name: "s", type: "bytes32" },
        ],
      },
    ],
    outputs: [{ name: "id", type: "uint256" }],
  },
  {
    type: "function",
    name: "release",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "refund",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "revokeAgent",
    stateMutability: "nonpayable",
    inputs: [{ name: "agent", type: "address" }],
    outputs: [],
  },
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
  {
    type: "function",
    name: "escrows",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [
      { name: "id", type: "uint256" },
      { name: "orderId", type: "bytes32" },
      { name: "payer", type: "address" },
      { name: "payee", type: "address" },
      { name: "payeeAgentId", type: "uint256" },
      { name: "amount", type: "uint256" },
      { name: "createdAt", type: "uint256" },
      { name: "sessionExpiry", type: "uint256" },
      { name: "maxPerTx", type: "uint256" },
      { name: "sessionAgent", type: "address" },
      { name: "released", type: "bool" },
      { name: "refunded", type: "bool" },
      { name: "cancelled", type: "bool" },
    ],
  },
  {
    type: "function",
    name: "escrowByOrder",
    stateMutability: "view",
    inputs: [{ name: "orderId", type: "bytes32" }],
    outputs: [{ type: "uint256" }],
  },
  {
    type: "function",
    name: "nextId",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "uint256" }],
  },
  {
    type: "function",
    name: "owner",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "address" }],
  },
  {
    type: "function",
    name: "revokedAgents",
    stateMutability: "view",
    inputs: [{ name: "agent", type: "address" }],
    outputs: [{ type: "bool" }],
  },
  {
    type: "event",
    name: "EscrowCreated",
    inputs: [
      { name: "id", type: "uint256", indexed: true },
      { name: "orderId", type: "bytes32", indexed: true },
      { name: "payer", type: "address", indexed: true },
      { name: "payee", type: "address", indexed: false },
      { name: "payeeAgentId", type: "uint256", indexed: false },
      { name: "amount", type: "uint256", indexed: false },
    ],
  },
  { type: "error", name: "ZeroAddress", inputs: [] },
  { type: "error", name: "ZeroAmount", inputs: [] },
  { type: "error", name: "NotPayer", inputs: [] },
  { type: "error", name: "NotOwner", inputs: [] },
  { type: "error", name: "NotAuthorized", inputs: [] },
  { type: "error", name: "AlreadySettled", inputs: [] },
  { type: "error", name: "SessionExpired", inputs: [] },
  { type: "error", name: "SessionNotExpired", inputs: [] },
  { type: "error", name: "AgentRevokedError", inputs: [] },
  { type: "error", name: "AgentNotRegistered", inputs: [] },
  { type: "error", name: "PayeeWalletMismatch", inputs: [] },
  { type: "error", name: "OverLimit", inputs: [] },
  { type: "error", name: "InvalidExpiry", inputs: [] },
  { type: "error", name: "InvalidOrderId", inputs: [] },
  { type: "error", name: "OrderAlreadyUsed", inputs: [{ name: "orderId", type: "bytes32" }] },
  { type: "error", name: "TokenTransferFailed", inputs: [] },
] as const;

export const tusd8Abi = [
  {
    type: "function",
    name: "balanceOf",
    stateMutability: "view",
    inputs: [{ name: "owner", type: "address" }],
    outputs: [{ type: "uint256" }],
  },
  {
    type: "function",
    name: "decimals",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "uint8" }],
  },
  {
    type: "function",
    name: "name",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "string" }],
  },
  {
    type: "function",
    name: "DOMAIN_SEPARATOR",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "bytes32" }],
  },
] as const;

export const registryAbi = [
  {
    type: "function",
    name: "getAgentWallet",
    stateMutability: "view",
    inputs: [{ name: "agentId", type: "uint256" }],
    outputs: [{ type: "address" }],
  },
  {
    type: "function",
    name: "ownerOf",
    stateMutability: "view",
    inputs: [{ name: "agentId", type: "uint256" }],
    outputs: [{ type: "address" }],
  },
] as const;

/** Plain-language explanations for the escrow's custom errors. */
export const ERROR_HELP: Record<string, string> = {
  OverLimit:
    "Blocked by the spend cap: the payout (the full escrow amount) exceeds the maxPerTx cap the payer signed.",
  SessionExpired:
    "Blocked by the session window: the escrow expired, so only a refund is possible now.",
  SessionNotExpired:
    "Blocked: the session has not expired yet, so the payer cannot refund.",
  AgentRevokedError:
    "Blocked by the kill-switch: this escrow's session agent was revoked by the owner.",
  NotAuthorized:
    "Blocked: only the payer or the delegated session agent can release this escrow.",
  AlreadySettled: "This escrow is already settled (released, refunded or cancelled).",
  PayeeWalletMismatch:
    "Blocked by Confirmation of Payee: the payout address does not match the wallet registered in the ERC-8004 registry for this agent id.",
  AgentNotRegistered:
    "Blocked: the payee agent id is not registered in the ERC-8004 Identity Registry.",
  TokenTransferFailed: "The tUSD8 transfer returned false.",
  NotPayer: "Only the payer can do this.",
  NotOwner: "Only the contract owner can do this.",
  OrderAlreadyUsed: "This order id was already used — order ids are globally unique.",
  InvalidExpiry: "The session expiry must be in the future.",
  InvalidOrderId: "The order id must not be zero.",
  ZeroAmount: "The amount must be greater than zero.",
  ZeroAddress: "A zero address is not allowed here.",
};
