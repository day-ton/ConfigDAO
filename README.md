# ConfigDAO

Protocol configuration governance for fee adjustments and oracle parameter updates via on-chain proposals.

ConfigDAO is a Clarity smart contract deployed on the Stacks blockchain that provides a fully on-chain governance system for managing protocol parameters. Authorised governance members submit proposals, vote during a defined window, and execute approved changes — all without any off-chain coordination.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Member Management](#member-management)
  - [Governance Configuration](#governance-configuration)
  - [Proposal Submission](#proposal-submission)
  - [Voting](#voting)
  - [Proposal Execution and Defeat](#proposal-execution-and-defeat)
  - [Read-Only Queries](#read-only-queries)
- [Proposal Types](#proposal-types)
- [Error Codes](#error-codes)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **On-chain governance** — all proposals, votes, and parameter changes are recorded directly on the Stacks blockchain with full auditability.
- **Fee parameter governance** — members can propose changes to the protocol fee rate (`fee-bps`), minimum fee (`min-fee`), and maximum fee (`max-fee`).
- **Oracle parameter governance** — members can propose a new oracle contract address and adjust the price staleness threshold.
- **Configurable voting period** — the contract owner can set how many blocks a proposal remains open for voting.
- **Configurable quorum threshold** — a percentage-based quorum ensures a minimum level of participation before any proposal can pass.
- **Simple majority requirement** — proposals must receive more votes for than votes against in addition to meeting quorum.
- **Defeat mechanism** — any caller can formally mark a proposal as defeated after the voting window closes if quorum was not met or the vote failed, keeping contract state clean.
- **Principal-safe oracle proposals** — oracle address proposals store the new principal in a dedicated map, avoiding encoding limitations for principal types.
- **Minimal trust surface** — the contract owner role is limited to member management and governance parameter updates; protocol parameter changes always require a successful member vote.

---

## Technical Specifications

| Property | Value |
|---|---|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Epoch | Latest |
| Contract name | `ConfigDAO` |
| Source file | `ConfigDAO_contract/contracts/ConfigDAO.clar` |
| Default voting period | 1440 blocks (~10 days at 144 blocks/day) |
| Default quorum threshold | 51% of governance members |
| Default fee rate (`fee-bps`) | 30 (0.30%) |
| Default minimum fee | 1 micro-unit |
| Default maximum fee | 10,000 micro-units |
| Default staleness threshold | 144 blocks (~1 day) |

### Governance Parameters

| Parameter | Default | Description |
|---|---|---|
| `voting-period` | 1440 blocks | Number of blocks a proposal is open for voting |
| `quorum-threshold` | 51 | Minimum percentage of members that must vote for (1–100) |

### Protocol Parameters

| Parameter | Default | Description |
|---|---|---|
| `fee-bps` | 30 | Fee rate in basis points (30 = 0.30%) |
| `min-fee` | 1 | Minimum fee in micro-units |
| `max-fee` | 10000 | Maximum fee in micro-units |
| `oracle-address` | Deployer principal | Address of the trusted oracle contract |
| `staleness-threshold` | 144 | Maximum age of oracle price data in blocks |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) v18 or later (for the TypeScript test suite)
- npm or yarn

### Clone and Set Up

```bash
git clone <repository-url>
cd ConfigDAO
cd ConfigDAO_contract
npm install
```

### Verify the Contract

Use Clarinet to check the contract for syntax and type errors:

```bash
clarinet check
```

### Run the Test Suite

```bash
npm test
```

Or directly with Clarinet:

```bash
clarinet test
```

---

## Usage Examples

All examples use the [Clarinet JS SDK](https://docs.hiro.so/stacks/clarinet-js-sdk) within a simulated network. For mainnet or testnet interaction, use [Stacks.js](https://github.com/hirosystems/stacks.js) with the appropriate network configuration.

### Add a Governance Member

Only the contract owner (the deployer) can add members.

```typescript
const { result } = simnet.callPublicFn(
  "ConfigDAO",
  "add-member",
  [Cl.principal("ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM")],
  deployerAddress
);
// result => (ok true)
```

### Submit a Fee Rate Proposal

Any governance member can submit a proposal to change the fee rate. Proposal type `u1` targets `fee-bps`.

```typescript
const { result } = simnet.callPublicFn(
  "ConfigDAO",
  "submit-proposal",
  [
    Cl.uint(1),                          // proposal-type: fee-bps
    Cl.uint(50),                         // new-value: 50 bps (0.50%)
    Cl.stringUtf8("Increase fee to 50 bps to cover protocol costs")
  ],
  memberAddress
);
// result => (ok u1)  — returns the new proposal ID
```

### Submit an Oracle Address Proposal

Oracle address proposals use a dedicated function because Clarity principals cannot be stored as `uint`.

```typescript
const { result } = simnet.callPublicFn(
  "ConfigDAO",
  "submit-oracle-address-proposal",
  [
    Cl.principal("ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG"),
    Cl.stringUtf8("Switch to upgraded oracle contract")
  ],
  memberAddress
);
// result => (ok u2)
```

### Cast a Vote

Members vote on an active proposal by providing the proposal ID and a boolean for support.

```typescript
// Vote in favour
simnet.callPublicFn(
  "ConfigDAO",
  "vote",
  [Cl.uint(1), Cl.bool(true)],
  memberAddress
);

// Vote against
simnet.callPublicFn(
  "ConfigDAO",
  "vote",
  [Cl.uint(1), Cl.bool(false)],
  anotherMemberAddress
);
```

### Execute an Approved Proposal

After the voting window closes, any member can execute a proposal that met quorum and passed.

```typescript
// Advance the chain past the voting period first (in tests)
simnet.mineEmptyBlocks(1441);

const { result } = simnet.callPublicFn(
  "ConfigDAO",
  "execute-proposal",
  [Cl.uint(1)],
  memberAddress
);
// result => (ok true)
```

### Defeat a Failed Proposal

Any caller can mark a proposal as defeated after the voting window closes if it did not pass.

```typescript
const { result } = simnet.callPublicFn(
  "ConfigDAO",
  "defeat-proposal",
  [Cl.uint(1)],
  anyAddress
);
// result => (ok true)
```

### Read Current Protocol Configuration

```typescript
const { result } = simnet.callReadOnlyFn(
  "ConfigDAO",
  "get-protocol-config",
  [],
  anyAddress
);
/*
result => {
  fee-bps: u30,
  min-fee: u1,
  max-fee: u10000,
  oracle-address: ST...,
  staleness-threshold: u144
}
*/
```

---

## Contract Functions

### Member Management

#### `add-member`

Adds a new address to the governance member set. Records the current block height as the member's join timestamp.

| | |
|---|---|
| Access | Contract owner only |
| Parameter | `new-member` (principal) — address to add |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-AUTHORIZED` (100), `ERR-ALREADY-MEMBER` (101) |

#### `remove-member`

Removes an existing governance member and decrements the member count.

| | |
|---|---|
| Access | Contract owner only |
| Parameter | `addr` (principal) — address to remove |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-AUTHORIZED` (100), `ERR-MEMBER-NOT-FOUND` (113) |

---

### Governance Configuration

#### `set-voting-period`

Updates the number of blocks during which members may vote on a new proposal. Applies only to proposals submitted after the change.

| | |
|---|---|
| Access | Contract owner only |
| Parameter | `blocks` (uint) — must be greater than zero |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-AUTHORIZED` (100), `ERR-INVALID-VALUE` (112) |

#### `set-quorum-threshold`

Updates the percentage of members whose affirmative votes are required for a proposal to pass. Valid range is 1–100.

| | |
|---|---|
| Access | Contract owner only |
| Parameter | `pct` (uint) — percentage between 1 and 100 inclusive |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-AUTHORIZED` (100), `ERR-INVALID-VALUE` (112) |

---

### Proposal Submission

#### `submit-proposal`

Creates a new proposal to change a numeric protocol parameter. Returns the new proposal ID.

| | |
|---|---|
| Access | Governance members only |
| Parameters | `proposal-type` (uint) — one of `u1`, `u2`, `u3`, `u5` (see [Proposal Types](#proposal-types)); `new-value` (uint) — must be greater than zero; `description` (string-utf8 256) — human-readable rationale |
| Returns | `(ok uint)` — the assigned proposal ID |
| Errors | `ERR-NOT-MEMBER` (102), `ERR-INVALID-PROPOSAL-TYPE` (103), `ERR-INVALID-VALUE` (112) |

Note: This function cannot be used for oracle address proposals (type `u4`). Use `submit-oracle-address-proposal` instead.

#### `submit-oracle-address-proposal`

Creates a new proposal to replace the oracle contract address. Stores the new principal in a dedicated map.

| | |
|---|---|
| Access | Governance members only |
| Parameters | `new-oracle` (principal) — the proposed oracle address; `description` (string-utf8 256) — human-readable rationale |
| Returns | `(ok uint)` — the assigned proposal ID |
| Errors | `ERR-NOT-MEMBER` (102) |

---

### Voting

#### `vote`

Casts a vote on an active, non-executed, non-defeated proposal within its voting window. Each member may vote once per proposal.

| | |
|---|---|
| Access | Governance members only |
| Parameters | `proposal-id` (uint) — the target proposal; `support` (bool) — `true` to vote for, `false` to vote against |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-MEMBER` (102), `ERR-PROPOSAL-NOT-FOUND` (104), `ERR-PROPOSAL-NOT-ACTIVE` (105), `ERR-ALREADY-VOTED` (106), `ERR-VOTING-ENDED` (107), `ERR-ALREADY-EXECUTED` (111) |

---

### Proposal Execution and Defeat

#### `execute-proposal`

Applies the parameter change encoded in a passed proposal. Can only be called after the voting window has closed, quorum has been met, and affirmative votes outnumber negative votes.

| | |
|---|---|
| Access | Governance members only |
| Parameter | `proposal-id` (uint) — the proposal to execute |
| Returns | `(ok true)` on success |
| Errors | `ERR-NOT-MEMBER` (102), `ERR-PROPOSAL-NOT-FOUND` (104), `ERR-PROPOSAL-NOT-ACTIVE` (105), `ERR-VOTING-STILL-OPEN` (108), `ERR-QUORUM-NOT-MET` (109), `ERR-PROPOSAL-DEFEATED` (110), `ERR-ALREADY-EXECUTED` (111) |

#### `defeat-proposal`

Marks a proposal as permanently defeated when, after the voting window, it has either failed to meet quorum or the votes against are equal to or exceed the votes for. This function is callable by any principal to allow garbage-collection of stale proposals.

| | |
|---|---|
| Access | Anyone |
| Parameter | `proposal-id` (uint) — the proposal to defeat |
| Returns | `(ok true)` on success |
| Errors | `ERR-PROPOSAL-NOT-FOUND` (104), `ERR-PROPOSAL-NOT-ACTIVE` (105), `ERR-VOTING-STILL-OPEN` (108), `ERR-QUORUM-NOT-MET` (109) (returned when the proposal actually passed — i.e., defeat is not warranted) |

---

### Read-Only Queries

#### `get-proposal`

Returns the full data tuple for a proposal, or `none` if the ID does not exist.

```
(get-proposal (proposal-id uint)) => (optional { proposer, proposal-type, new-value, description, created-at, voting-ends-at, votes-for, votes-against, executed, defeated })
```

#### `get-proposal-oracle-address`

Returns the proposed oracle principal for an oracle-address proposal, or `none`.

```
(get-proposal-oracle-address (proposal-id uint)) => (optional principal)
```

#### `get-vote`

Returns `(some true)` if the given voter has cast a vote on the given proposal, or `none` if no vote was recorded.

```
(get-vote (proposal-id uint) (voter principal)) => (optional bool)
```

#### `get-member-joined-at`

Returns the block height at which the member joined, or `none` if the address is not a member.

```
(get-member-joined-at (addr principal)) => (optional uint)
```

#### `get-member-count`

Returns the current number of active governance members.

```
(get-member-count) => uint
```

#### `get-proposal-count`

Returns the total number of proposals ever submitted (monotonically increasing counter).

```
(get-proposal-count) => uint
```

#### `get-voting-period`

Returns the current voting period in blocks.

```
(get-voting-period) => uint
```

#### `get-quorum-threshold`

Returns the current quorum threshold as a percentage (1–100).

```
(get-quorum-threshold) => uint
```

#### `get-fee-bps`

Returns the current fee rate in basis points.

```
(get-fee-bps) => uint
```

#### `get-min-fee`

Returns the current minimum fee in micro-units.

```
(get-min-fee) => uint
```

#### `get-max-fee`

Returns the current maximum fee in micro-units.

```
(get-max-fee) => uint
```

#### `get-oracle-address`

Returns the currently configured oracle contract principal.

```
(get-oracle-address) => principal
```

#### `get-staleness-threshold`

Returns the current price staleness threshold in blocks.

```
(get-staleness-threshold) => uint
```

#### `get-protocol-config`

Returns a snapshot of all five protocol parameters in a single tuple.

```
(get-protocol-config) => { fee-bps, min-fee, max-fee, oracle-address, staleness-threshold }
```

#### `get-governance-config`

Returns a snapshot of the current governance configuration in a single tuple.

```
(get-governance-config) => { member-count, voting-period, quorum-threshold }
```

---

## Proposal Types

| Type ID | Constant | Target Parameter | Value Type |
|---|---|---|---|
| `u1` | `PROPOSAL-TYPE-FEE-BPS` | `fee-bps` | uint (basis points) |
| `u2` | `PROPOSAL-TYPE-MIN-FEE` | `min-fee` | uint (micro-units) |
| `u3` | `PROPOSAL-TYPE-MAX-FEE` | `max-fee` | uint (micro-units) |
| `u4` | `PROPOSAL-TYPE-ORACLE-ADDRESS` | `oracle-address` | principal (via dedicated function) |
| `u5` | `PROPOSAL-TYPE-STALENESS-THRESHOLD` | `staleness-threshold` | uint (blocks) |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| 100 | `ERR-NOT-AUTHORIZED` | Caller is not the contract owner |
| 101 | `ERR-ALREADY-MEMBER` | Address is already a governance member |
| 102 | `ERR-NOT-MEMBER` | Caller is not a governance member |
| 103 | `ERR-INVALID-PROPOSAL-TYPE` | Proposal type is not one of the five valid types, or `u4` was passed to `submit-proposal` |
| 104 | `ERR-PROPOSAL-NOT-FOUND` | No proposal exists with the given ID |
| 105 | `ERR-PROPOSAL-NOT-ACTIVE` | Proposal has already been executed or defeated |
| 106 | `ERR-ALREADY-VOTED` | This member has already voted on the proposal |
| 107 | `ERR-VOTING-ENDED` | The voting window for this proposal has closed |
| 108 | `ERR-VOTING-STILL-OPEN` | The voting window has not yet closed; execution or defeat is premature |
| 109 | `ERR-QUORUM-NOT-MET` | Affirmative votes have not reached the quorum threshold |
| 110 | `ERR-PROPOSAL-DEFEATED` | Votes against are equal to or exceed votes for |
| 111 | `ERR-ALREADY-EXECUTED` | Proposal has already been executed |
| 112 | `ERR-INVALID-VALUE` | A parameter value is out of the accepted range |
| 113 | `ERR-MEMBER-NOT-FOUND` | The address to be removed is not a governance member |

---

## Deployment Guide

### Prerequisites

- Clarinet CLI installed and accessible on your `PATH`
- A funded Stacks account for the deploying wallet

### Step 1 — Configure Wallet Credentials

Edit `ConfigDAO_contract/settings/Mainnet.toml` and add your deployer mnemonic:

```toml
[network]
name = "mainnet"
stacks_node_rpc_address = "https://api.hiro.so"
deployment_fee_rate = 10

[accounts.deployer]
mnemonic = "your twelve or twenty-four word mnemonic phrase here"
```

For testnet, edit `ConfigDAO_contract/settings/Testnet.toml` similarly.

**Never commit wallet mnemonics to version control.**

### Step 2 — Deploy to Testnet

```bash
cd ConfigDAO_contract
clarinet deployments apply --testnet
```

### Step 3 — Deploy to Mainnet

```bash
clarinet deployments apply --mainnet
```

Clarinet will calculate the required STX fee and prompt for confirmation before broadcasting the transaction.

### Step 4 — Post-Deployment Setup

After deployment, the contract owner (deployer) should:

1. Add the initial governance members using `add-member`.
2. Optionally adjust the voting period with `set-voting-period` if the default 1440-block window does not suit the governance cadence.
3. Optionally adjust the quorum threshold with `set-quorum-threshold`.
4. Set the initial oracle address via an oracle address proposal or, before any proposals are active, by relying on the deployer address default and submitting a governance proposal to update it.

### Local Devnet

For local development and integration testing, use the Devnet configuration:

```bash
cd ConfigDAO_contract
clarinet integrate
```

This spins up a local Stacks node, Bitcoin node, and Stacks API using the settings in `ConfigDAO_contract/settings/Devnet.toml`.

---

## Security Notes

### Contract Owner Privileges

The deployer address is permanently recorded as `CONTRACT-OWNER` at deployment time. This role can add and remove governance members and adjust voting period and quorum threshold. It cannot unilaterally change protocol fee or oracle parameters — those changes always require a successful member vote. Custody of the deployer private key should be treated with the same care as any privileged administrative account.

### Immutable Owner

There is no function to transfer contract ownership. Ensure the deployer address is a secure, recoverable account (for example, a hardware wallet or multisig) before deploying to mainnet.

### Single Vote Per Member Per Proposal

The `votes` map uses a composite key of `(proposal-id, voter)` to enforce that each member can only vote once per proposal. This is enforced at the contract level and cannot be bypassed.

### Voting Window Enforcement

Votes are rejected after `voting-ends-at` is passed. Execution and defeat are rejected before `voting-ends-at` is passed. These two guards together prevent race conditions around window boundaries.

### Quorum Calculation

The quorum is calculated as `(member-count * quorum-threshold) / 100` using integer division. When setting a quorum percentage, be aware that Clarity's integer division truncates. For example, with 3 members and a 51% threshold, the required vote count is `(3 * 51) / 100 = 1`. Choose a quorum percentage that yields the intended minimum vote count for your expected member set size.

### Member Count Integrity

Removing a member decrements `member-count`, which affects the quorum calculation for all future proposals. Removing members while proposals are actively being voted on will lower the quorum bar for those proposals. Coordinate member changes carefully around active governance activity.

### Oracle Address Proposals

The new oracle principal is stored in a separate `proposal-principals` map rather than being coerced into a `uint`. The `execute-proposal` function retrieves it via `unwrap!`, returning `ERR-PROPOSAL-NOT-FOUND` if the entry is somehow missing — providing a safe fallback rather than silently writing an incorrect value.

### No Upgrade Mechanism

The contract does not include a proxy or upgrade mechanism. Modifications to governance logic require deploying a new contract and migrating the member set and parameter values manually. This is intentional: it makes the governance rules immutable and auditable once deployed.

### Auditing

Before deploying to mainnet, the contract should be reviewed by an independent Clarity security auditor. Pay particular attention to the quorum calculation, the principal encoding for oracle proposals, and the block-height comparisons used for voting window enforcement.
