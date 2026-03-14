# AgendaMesh

**Version:** 1.0.0

AgendaMesh is a Stacks smart contract that drives collaborative conference programming through session-ranking and workshop-prioritization governance. It enables conference organizers and attendees to propose sessions and workshops, vote to rank them with weighted ballots, and govern which sessions are prioritized on the final agenda.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Functions](#contract-functions)
  - [Admin Management](#admin-management)
  - [Conference Management](#conference-management)
  - [Session and Workshop Proposals](#session-and-workshop-proposals)
  - [Voting and Ranking](#voting-and-ranking)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Constants and Limits](#constants-and-limits)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [License](#license)

---

## Overview

AgendaMesh brings on-chain governance to conference agenda planning. Rather than relying on a small committee to decide which talks, workshops, and panels make the cut, AgendaMesh opens the process to all stakeholders. Organizers create conferences, participants propose sessions, and the community votes with weighted ballots to surface the most valued content. After voting closes, organizers finalize rankings to produce a transparent, community-driven agenda.

---

## Features

- **Conference creation and lifecycle management** -- Create conferences, open/close voting periods, and close conferences when complete.
- **Session proposals** -- Any participant can propose talks, workshops, or panels for an active conference.
- **Weighted voting** -- Voters assign a weight between 1 and 10 to each session, enabling nuanced preference signaling.
- **Vote delegation** -- Participants can delegate their voting power to a trusted representative for a specific conference.
- **Session ranking and finalization** -- After voting closes, organizers assign final ranks to sessions based on community input.
- **Role-based access control** -- Contract owner, admins, and conference organizers each have scoped permissions.
- **Per-conference session cap** -- A maximum of 50 sessions per conference prevents ballot bloat.

---

## Architecture

The contract is organized around four core data maps:

| Map | Key | Purpose |
|---|---|---|
| `conferences` | `uint` (conference ID) | Stores conference metadata, status, and voting state |
| `sessions` | `uint` (session ID) | Stores session proposals with vote tallies |
| `votes` | `{ session-id, voter }` | Tracks individual votes to enforce one-vote-per-session |
| `delegates` | `{ conference-id, delegator }` | Maps delegators to their chosen delegate per conference |

Supporting maps include `conference-sessions` for indexing sessions within a conference and `session-rank` for storing finalized rankings.

---

## Contract Functions

### Admin Management

#### `add-admin`

```
(define-public (add-admin (new-admin principal)))
```

| Parameter | Type | Description |
|---|---|---|
| `new-admin` | `principal` | The principal to grant admin privileges |

Grants admin privileges to a new principal. Only callable by existing admins. Returns `(ok true)` on success.

---

#### `remove-admin`

```
(define-public (remove-admin (target principal)))
```

| Parameter | Type | Description |
|---|---|---|
| `target` | `principal` | The principal whose admin privileges will be revoked |

Revokes admin privileges. Only callable by the contract owner (deployer). Returns `(ok true)` on success.

---

### Conference Management

#### `create-conference`

```
(define-public (create-conference (name (string-ascii 80))))
```

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 80` | The name of the conference |

Creates a new conference with the caller as organizer. The conference starts in `STATUS_ACTIVE` with voting closed. Returns `(ok uint)` containing the new conference ID.

---

#### `open-voting`

```
(define-public (open-voting (conf-id uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference ID |

Opens the voting period for a conference. Only callable by the conference organizer or an admin. The conference must be active and voting must not already be open. Returns `(ok true)`.

---

#### `close-voting`

```
(define-public (close-voting (conf-id uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference ID |

Closes the voting period. Only callable by the conference organizer or an admin. Voting must currently be open. Returns `(ok true)`.

---

#### `close-conference`

```
(define-public (close-conference (conf-id uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference ID |

Closes the conference entirely, which also closes voting. Only callable by the conference organizer or an admin. The conference must be active. Returns `(ok true)`.

---

### Session and Workshop Proposals

#### `propose-session`

```
(define-public (propose-session
    (conf-id uint)
    (title (string-ascii 120))
    (session-type uint)
    (description (string-ascii 256))))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference to propose the session for |
| `title` | `string-ascii 120` | Session title (must be non-empty) |
| `session-type` | `uint` | One of: `u1` (Talk), `u2` (Workshop), `u3` (Panel) |
| `description` | `string-ascii 256` | A brief description of the session content |

Proposes a new session for an active conference. Any participant can call this function. The conference must be active and must not have reached the 50-session cap. Returns `(ok uint)` containing the new session ID.

---

#### `cancel-session`

```
(define-public (cancel-session (session-id uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `session-id` | `uint` | The session to cancel |

Cancels a session proposal. Callable by the original proposer, the conference organizer, or an admin. Sets the session status to `STATUS_CLOSED`. Returns `(ok true)`.

---

### Voting and Ranking

#### `vote-for-session`

```
(define-public (vote-for-session (session-id uint) (weight uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `session-id` | `uint` | The session to vote for |
| `weight` | `uint` | Vote weight, between `u1` and `u10` |

Casts a weighted vote for a session. Voting must be open for the parent conference, the session must be active, and the caller must not have already voted on that session. Each vote increments the session's `vote-count` by 1 and its `weighted-score` by the specified weight. Returns `(ok true)`.

---

#### `delegate-vote`

```
(define-public (delegate-vote (conf-id uint) (delegate-to principal)))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference for which to delegate |
| `delegate-to` | `principal` | The principal receiving delegated voting power |

Delegates the caller's voting power to another principal for a specific conference. A principal cannot delegate to themselves. Returns `(ok true)`.

---

#### `revoke-delegation`

```
(define-public (revoke-delegation (conf-id uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `conf-id` | `uint` | The conference for which to revoke delegation |

Revokes a previously established vote delegation. Returns `(ok true)`.

---

#### `set-session-rank`

```
(define-public (set-session-rank (session-id uint) (rank uint)))
```

| Parameter | Type | Description |
|---|---|---|
| `session-id` | `uint` | The session to rank |
| `rank` | `uint` | The final rank (must be greater than `u0`) |

Assigns a final rank to a session after voting has closed. Only callable by the conference organizer or an admin. Sets the session status to `STATUS_FINALIZED`. Returns `(ok true)`.

---

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-conference` | `conf-id: uint` | `(optional { ... })` | Returns full conference details |
| `get-session` | `session-id: uint` | `(optional { ... })` | Returns full session details |
| `get-session-rank` | `session-id: uint` | `(optional uint)` | Returns the finalized rank of a session |
| `get-vote` | `session-id: uint, voter: principal` | `(optional uint)` | Returns the vote weight a voter cast for a session |
| `get-conference-session-id` | `conf-id: uint, index: uint` | `(optional uint)` | Returns the session ID at a given index within a conference |
| `get-delegate` | `conf-id: uint, delegator: principal` | `(optional principal)` | Returns the delegate for a given delegator in a conference |
| `get-conference-count` | none | `uint` | Returns the total number of conferences created |
| `get-session-count` | none | `uint` | Returns the total number of sessions created |
| `is-voting-open` | `conf-id: uint` | `(response bool uint)` | Returns whether voting is currently open for a conference |
| `get-session-score` | `session-id: uint` | `(response { vote-count, weighted-score } uint)` | Returns the vote count and weighted score for a session |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR_NOT_AUTHORIZED` | Caller lacks permission for the requested operation |
| `u101` | `ERR_ALREADY_EXISTS` | The entity already exists |
| `u102` | `ERR_NOT_FOUND` | The requested conference, session, or record was not found |
| `u103` | `ERR_ALREADY_VOTED` | The caller has already voted on this session |
| `u104` | `ERR_CONFERENCE_NOT_ACTIVE` | The conference is not in active status |
| `u105` | `ERR_SESSION_NOT_ACTIVE` | The session is not in active status |
| `u106` | `ERR_INVALID_INPUT` | Invalid input parameter (empty string, out-of-range weight, self-delegation) |
| `u107` | `ERR_VOTING_CLOSED` | Voting is not open for the conference |
| `u108` | `ERR_VOTING_OPEN` | Voting is already open (cannot open again or rank sessions) |
| `u109` | `ERR_MAX_REACHED` | Maximum sessions per conference limit reached |

---

## Constants and Limits

| Constant | Value | Description |
|---|---|---|
| `SESSION_TYPE_TALK` | `u1` | Standard talk/presentation |
| `SESSION_TYPE_WORKSHOP` | `u2` | Hands-on workshop |
| `SESSION_TYPE_PANEL` | `u3` | Panel discussion |
| `STATUS_ACTIVE` | `u1` | Entity is active |
| `STATUS_CLOSED` | `u2` | Entity is closed |
| `STATUS_FINALIZED` | `u3` | Session ranking is finalized |
| `MAX_SESSIONS_PER_CONFERENCE` | `u50` | Maximum sessions allowed per conference |
| `MAX_VOTE_WEIGHT` | `u10` | Maximum weight a voter can assign |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)

### Project Setup

1. Create a new Clarinet project:

```bash
clarinet new agenda-mesh
cd agenda-mesh
```

2. Create the contract file:

```bash
clarinet contract new agenda-mesh
```

3. Replace the contents of `contracts/agenda-mesh.clar` with the AgendaMesh contract source code.

4. Verify the contract syntax:

```bash
clarinet check
```

---

## Testing

1. Write tests in the `tests/` directory. Clarinet supports TypeScript-based tests using the Clarinet SDK:

```bash
# Run all tests
clarinet test
```

2. Use the Clarinet console for interactive testing:

```bash
clarinet console
```

Example console commands:

```clarity
;; Create a conference
(contract-call? .agenda-mesh create-conference "StacksConf 2026")

;; Propose a session
(contract-call? .agenda-mesh propose-session u1 "Intro to Clarity" u1 "A beginner-friendly talk on Clarity smart contracts")

;; Open voting
(contract-call? .agenda-mesh open-voting u1)

;; Vote for a session
(contract-call? .agenda-mesh vote-for-session u1 u7)

;; Check the session score
(contract-call? .agenda-mesh get-session-score u1)
```

---

## Deployment

### Testnet

1. Configure your deployment plan in `settings/Testnet.toml` with your deployer wallet mnemonic and the Stacks testnet node URL.

2. Generate a deployment plan:

```bash
clarinet deployments generate --testnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

### Mainnet

1. Configure `settings/Mainnet.toml` with your mainnet deployer wallet credentials.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Verify the contract on the [Stacks Explorer](https://explorer.stacks.co/).

---

## Usage Examples

### Typical Workflow

1. **Organizer creates a conference** using `create-conference`.
2. **Participants propose sessions** using `propose-session`, specifying type (talk, workshop, or panel).
3. **Organizer opens voting** with `open-voting`.
4. **Attendees cast weighted votes** using `vote-for-session` (weight 1--10).
5. **Organizer closes voting** with `close-voting`.
6. **Organizer finalizes rankings** by calling `set-session-rank` on each session, informed by `get-session-score` results.
7. **Anyone queries final rankings** using `get-session-rank`.

### Delegation Workflow

1. A participant calls `delegate-vote` to assign their voting power to a trusted community member.
2. The delegate votes on the participant's behalf.
3. The participant can call `revoke-delegation` at any time.

---

## License

This project is unlicensed. All rights reserved by the contract deployer unless otherwise specified.