# PeerMint

**Decentralized Academic Peer Review and Journal-Acceptance Governance on Stacks**

PeerMint brings academic peer review on-chain, enabling transparent paper submission, structured reviewer assignment, multi-criteria evaluation scoring, and community-driven acceptance decisions. Built with Clarity on the Stacks blockchain, PeerMint replaces opaque editorial gatekeeping with verifiable, immutable review records.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Constants and Governance Parameters](#constants-and-governance-parameters)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [License](#license)

---

## Overview

Traditional academic peer review suffers from opacity, bias, and lack of accountability. PeerMint addresses these issues by recording every stage of the review lifecycle on-chain:

1. **Authors** submit papers by registering a title and a content hash (pointing to the full manuscript on IPFS or Arweave).
2. **The contract owner** assigns registered reviewers to submitted papers.
3. **Reviewers** evaluate papers across four structured criteria and submit scores on-chain.
4. **Finalization** applies a governance threshold to the aggregate scores, automatically accepting or rejecting the paper.

All review scores, reviewer reputations, and paper statuses are publicly verifiable.

---

## Features

- **On-chain paper submission** with off-chain content referencing via content hashes (IPFS/Arweave).
- **Reviewer registration** with on-chain reputation tracking that increases with each completed review.
- **Structured multi-criteria evaluation** across methodology, novelty, clarity, and significance (each scored 0--100).
- **Automated acceptance governance** based on configurable thresholds (default: average score >= 60 out of 100).
- **Minimum review requirements** ensuring at least 3 independent reviews before finalization.
- **Conflict-of-interest guard** preventing authors from reviewing their own papers.
- **Immutable review records** providing a permanent, auditable trail of every evaluation.

---

## Architecture

### Data Maps

| Map | Key | Description |
|-----|-----|-------------|
| `papers` | `uint` (paper-id) | Core paper record: author, title, content hash, status, review count, total score, submission block height. |
| `reviewers` | `principal` | Reviewer profile: reputation score, number of completed reviews, registration block height. |
| `paper-reviewer-assignments` | `{ paper-id: uint, reviewer: principal }` | Tracks which reviewers are assigned to which papers. |
| `reviews` | `{ paper-id: uint, reviewer: principal }` | Individual review records with per-criteria scores, overall score, and comments hash. |

### Paper Lifecycle

```
SUBMITTED (u0) --> UNDER-REVIEW (u1) --> ACCEPTED (u2)
                                     \-> REJECTED (u3)
```

A paper moves to `UNDER-REVIEW` when its first reviewer is assigned. It moves to `ACCEPTED` or `REJECTED` when finalized, based on whether the average review score meets the acceptance threshold.

---

## Contract Functions

### Public Functions

#### `register-as-reviewer`

```clarity
(define-public (register-as-reviewer))
```

**Purpose:** Register the calling principal as a peer reviewer. Initializes reputation at 50 and review count at 0.

**Parameters:** None.

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-ALREADY-REGISTERED (u110)` -- Caller is already a registered reviewer.

---

#### `submit-paper`

```clarity
(define-public (submit-paper (title (string-utf8 256)) (content-hash (buff 32))))
```

**Purpose:** Submit a new academic paper for review. The full paper content is stored off-chain; only the title and content hash are recorded on-chain.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `title` | `(string-utf8 256)` | The paper title. Must be non-empty. |
| `content-hash` | `(buff 32)` | Hash of the full paper stored on IPFS or Arweave. |

**Returns:** `(ok uint)` -- The newly assigned paper ID.

**Errors:**
- `ERR-INVALID-INPUT (u112)` -- Title is empty.

---

#### `assign-reviewer`

```clarity
(define-public (assign-reviewer (paper-id uint) (reviewer principal)))
```

**Purpose:** Assign a registered reviewer to a submitted or under-review paper. Only callable by the contract owner. Automatically transitions the paper status from `SUBMITTED` to `UNDER-REVIEW` on first assignment.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `paper-id` | `uint` | The ID of the paper to assign a reviewer to. |
| `reviewer` | `principal` | The principal of the registered reviewer to assign. |

**Returns:** `(ok true)` on success.

**Errors:**
- `ERR-NOT-AUTHORIZED (u100)` -- Caller is not the contract owner.
- `ERR-PAPER-NOT-FOUND (u101)` -- No paper exists with the given ID.
- `ERR-REVIEWER-NOT-REGISTERED (u109)` -- The specified reviewer is not registered.
- `ERR-AUTHOR-CANNOT-REVIEW-OWN (u111)` -- The reviewer is the paper's author.
- `ERR-PAPER-ALREADY-FINALIZED (u107)` -- The paper has already been accepted or rejected.
- `ERR-ALREADY-REVIEWER (u102)` -- The reviewer is already assigned to this paper.

---

#### `submit-review`

```clarity
(define-public (submit-review
    (paper-id uint)
    (methodology-score uint)
    (novelty-score uint)
    (clarity-score uint)
    (significance-score uint)
    (comments-hash (buff 32))))
```

**Purpose:** Submit a structured review for an assigned paper. Scores are validated (0--100), averaged, and recorded on-chain. Updates the paper's aggregate score and review count, and increments the reviewer's reputation and completed review count.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `paper-id` | `uint` | The ID of the paper being reviewed. |
| `methodology-score` | `uint` | Score for research methodology (0--100). |
| `novelty-score` | `uint` | Score for originality and novelty (0--100). |
| `clarity-score` | `uint` | Score for writing clarity and presentation (0--100). |
| `significance-score` | `uint` | Score for research significance and impact (0--100). |
| `comments-hash` | `(buff 32)` | Hash of detailed review comments stored off-chain. |

**Returns:** `(ok uint)` -- The computed overall score (average of the four criteria).

**Errors:**
- `ERR-PAPER-NOT-FOUND (u101)` -- No paper exists with the given ID.
- `ERR-REVIEWER-NOT-REGISTERED (u109)` -- Caller is not a registered reviewer.
- `ERR-PAPER-NOT-UNDER-REVIEW (u106)` -- Paper is not in `UNDER-REVIEW` status.
- `ERR-NOT-REVIEWER (u103)` -- Caller is not assigned to this paper.
- `ERR-ALREADY-REVIEWED (u104)` -- Caller has already reviewed this paper.
- `ERR-INVALID-SCORE (u105)` -- One or more scores exceed 100.

---

#### `finalize-paper`

```clarity
(define-public (finalize-paper (paper-id uint)))
```

**Purpose:** Finalize the acceptance or rejection of a paper based on aggregated review scores. The paper is accepted if the average score meets or exceeds the acceptance threshold (60/100); otherwise it is rejected. Requires a minimum of 3 completed reviews.

**Parameters:**

| Name | Type | Description |
|------|------|-------------|
| `paper-id` | `uint` | The ID of the paper to finalize. |

**Returns:** `(ok uint)` -- The final status (`u2` for accepted, `u3` for rejected).

**Errors:**
- `ERR-PAPER-NOT-FOUND (u101)` -- No paper exists with the given ID.
- `ERR-NOT-AUTHORIZED (u100)` -- Caller is neither the contract owner nor the paper author.
- `ERR-PAPER-NOT-UNDER-REVIEW (u106)` -- Paper is not in `UNDER-REVIEW` status.
- `ERR-NOT-ENOUGH-REVIEWS (u108)` -- Fewer than 3 reviews have been submitted.

---

### Read-Only Functions

#### `get-paper`

```clarity
(define-read-only (get-paper (paper-id uint)))
```

Returns the full paper record for the given ID, or `none` if it does not exist.

---

#### `get-reviewer`

```clarity
(define-read-only (get-reviewer (who principal)))
```

Returns the reviewer profile (reputation, reviews completed, registration block) for the given principal, or `none`.

---

#### `get-review`

```clarity
(define-read-only (get-review (paper-id uint) (reviewer principal)))
```

Returns the review record for a specific paper-reviewer pair, or `none`.

---

#### `is-assigned`

```clarity
(define-read-only (is-assigned (paper-id uint) (reviewer principal)))
```

Returns `true` if the given reviewer is assigned to the specified paper, `false` otherwise.

---

#### `get-paper-count`

```clarity
(define-read-only (get-paper-count))
```

Returns the total number of papers submitted to the contract.

---

#### `get-total-reviewers`

```clarity
(define-read-only (get-total-reviewers))
```

Returns the total number of registered reviewers.

---

#### `get-paper-average-score`

```clarity
(define-read-only (get-paper-average-score (paper-id uint)))
```

Returns `(ok uint)` with the current average review score for the paper, or `(ok u0)` if no reviews exist. Returns `ERR-PAPER-NOT-FOUND` if the paper does not exist.

---

#### `get-paper-status-label`

```clarity
(define-read-only (get-paper-status-label (paper-id uint)))
```

Returns a human-readable status string: `"submitted"`, `"under-review"`, `"accepted"`, or `"rejected"`. Returns `ERR-PAPER-NOT-FOUND` if the paper does not exist.

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller lacks permission for the operation. |
| `u101` | `ERR-PAPER-NOT-FOUND` | No paper exists with the specified ID. |
| `u102` | `ERR-ALREADY-REVIEWER` | Reviewer is already assigned to the paper. |
| `u103` | `ERR-NOT-REVIEWER` | Caller is not assigned as a reviewer for the paper. |
| `u104` | `ERR-ALREADY-REVIEWED` | Caller has already submitted a review for this paper. |
| `u105` | `ERR-INVALID-SCORE` | A score value exceeds the maximum of 100. |
| `u106` | `ERR-PAPER-NOT-UNDER-REVIEW` | Paper is not currently in the under-review state. |
| `u107` | `ERR-PAPER-ALREADY-FINALIZED` | Paper has already been accepted or rejected. |
| `u108` | `ERR-NOT-ENOUGH-REVIEWS` | Insufficient reviews to finalize (minimum 3 required). |
| `u109` | `ERR-REVIEWER-NOT-REGISTERED` | The specified principal is not a registered reviewer. |
| `u110` | `ERR-ALREADY-REGISTERED` | The caller is already registered as a reviewer. |
| `u111` | `ERR-AUTHOR-CANNOT-REVIEW-OWN` | Authors cannot be assigned to review their own papers. |
| `u112` | `ERR-INVALID-INPUT` | Input validation failed (e.g., empty title). |

---

## Constants and Governance Parameters

| Constant | Value | Description |
|----------|-------|-------------|
| `MIN-REVIEWS-REQUIRED` | `u3` | Minimum number of reviews before a paper can be finalized. |
| `ACCEPTANCE-THRESHOLD` | `u60` | Minimum average score (out of 100) required for acceptance. |
| `MAX-SCORE` | `u100` | Maximum value for any individual scoring criterion. |
| `STATUS-SUBMITTED` | `u0` | Paper has been submitted but no reviewers assigned. |
| `STATUS-UNDER-REVIEW` | `u1` | At least one reviewer has been assigned. |
| `STATUS-ACCEPTED` | `u2` | Paper has been accepted after finalization. |
| `STATUS-REJECTED` | `u3` | Paper has been rejected after finalization. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)

### Setup

1. **Install Clarinet:**

   ```bash
   brew install clarinet
   ```

   Or download from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

2. **Create a new Clarinet project:**

   ```bash
   clarinet new peermint
   cd peermint
   ```

3. **Add the contract:**

   Place the PeerMint contract source in the `contracts/` directory:

   ```bash
   cp peermint.clar contracts/peermint.clar
   ```

4. **Register the contract in `Clarinet.toml`:**

   Ensure the following entry exists under `[contracts]`:

   ```toml
   [contracts.peermint]
   path = "contracts/peermint.clar"
   clarity_version = 2
   epoch = 2.5
   ```

5. **Validate the contract:**

   ```bash
   clarinet check
   ```

---

## Testing

### Interactive Console

Launch the Clarinet console to interact with the contract locally:

```bash
clarinet console
```

Example session:

```clarity
;; Register as a reviewer
(contract-call? .peermint register-as-reviewer)

;; Submit a paper (as a different principal)
::set_tx_sender ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5
(contract-call? .peermint submit-paper u"On-Chain Peer Review Systems" 0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef)

;; Assign a reviewer (as contract owner)
::set_tx_sender ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
(contract-call? .peermint assign-reviewer u1 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG)

;; Check paper status
(contract-call? .peermint get-paper-status-label u1)
```

### Unit Tests

Write unit tests in the `tests/` directory using Clarinet's testing framework:

```bash
clarinet test
```

---

## Deployment

### Testnet Deployment

1. **Configure your deployment plan:**

   ```bash
   clarinet deployments generate --testnet
   ```

   This generates a deployment plan in `deployments/default.testnet-plan.yaml`.

2. **Review and edit the deployment plan** to set the correct sender address and any deployment parameters.

3. **Deploy to testnet:**

   ```bash
   clarinet deployments apply -p deployments/default.testnet-plan.yaml
   ```

### Mainnet Deployment

1. **Generate a mainnet deployment plan:**

   ```bash
   clarinet deployments generate --mainnet
   ```

2. **Review the deployment plan carefully.** Verify the contract source, sender address, and fee estimates.

3. **Apply the deployment:**

   ```bash
   clarinet deployments apply -p deployments/default.mainnet-plan.yaml
   ```

   You will be prompted to confirm the transaction before it is broadcast.

---

## Usage Examples

### Full Review Workflow

```
1. Reviewer A calls `register-as-reviewer`
2. Reviewer B calls `register-as-reviewer`
3. Reviewer C calls `register-as-reviewer`
4. Author submits a paper via `submit-paper` --> receives paper-id u1
5. Contract owner assigns Reviewer A via `assign-reviewer(u1, ReviewerA)`
   --> Paper status changes to UNDER-REVIEW
6. Contract owner assigns Reviewer B via `assign-reviewer(u1, ReviewerB)`
7. Contract owner assigns Reviewer C via `assign-reviewer(u1, ReviewerC)`
8. Reviewer A calls `submit-review(u1, 70, 80, 65, 75, <comments-hash>)` --> avg 72
9. Reviewer B calls `submit-review(u1, 55, 60, 50, 45, <comments-hash>)` --> avg 52
10. Reviewer C calls `submit-review(u1, 80, 75, 70, 85, <comments-hash>)` --> avg 77
11. Average across reviews: (72 + 52 + 77) / 3 = 67
12. Author or owner calls `finalize-paper(u1)` --> ACCEPTED (67 >= 60)
```

---

## License

This project is open source. See the LICENSE file for details.