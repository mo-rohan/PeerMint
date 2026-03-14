;; title: PeerMint
;; version: 1.0.0
;; summary: Decentralized academic peer review and journal-acceptance governance
;; description: PeerMint enables on-chain paper submission, reviewer assignment,
;;   structured evaluation scoring, and community-driven acceptance decisions.

;; =====================
;; Constants
;; =====================

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PAPER-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-REVIEWER (err u102))
(define-constant ERR-NOT-REVIEWER (err u103))
(define-constant ERR-ALREADY-REVIEWED (err u104))
(define-constant ERR-INVALID-SCORE (err u105))
(define-constant ERR-PAPER-NOT-UNDER-REVIEW (err u106))
(define-constant ERR-PAPER-ALREADY-FINALIZED (err u107))
(define-constant ERR-NOT-ENOUGH-REVIEWS (err u108))
(define-constant ERR-REVIEWER-NOT-REGISTERED (err u109))
(define-constant ERR-ALREADY-REGISTERED (err u110))
(define-constant ERR-AUTHOR-CANNOT-REVIEW-OWN (err u111))
(define-constant ERR-INVALID-INPUT (err u112))

;; Paper status constants
(define-constant STATUS-SUBMITTED u0)
(define-constant STATUS-UNDER-REVIEW u1)
(define-constant STATUS-ACCEPTED u2)
(define-constant STATUS-REJECTED u3)

;; Governance thresholds
(define-constant MIN-REVIEWS-REQUIRED u3)
(define-constant ACCEPTANCE-THRESHOLD u60) ;; Out of 100 - average score must be >= 60 to accept
(define-constant MAX-SCORE u100)

;; =====================
;; Data Variables
;; =====================

(define-data-var paper-id-nonce uint u0)
(define-data-var total-registered-reviewers uint u0)

;; =====================
;; Data Maps
;; =====================

;; Core paper record
(define-map papers
  uint ;; paper-id
  {
    author: principal,
    title: (string-utf8 256),
    content-hash: (buff 32),  ;; IPFS/Arweave hash of the full paper
    status: uint,
    review-count: uint,
    total-score: uint,
    submitted-at: uint
  }
)

;; Registered reviewers with reputation
(define-map reviewers
  principal
  {
    reputation: uint,
    reviews-completed: uint,
    registered-at: uint
  }
)

;; Track which reviewers are assigned to which papers
(define-map paper-reviewer-assignments
  { paper-id: uint, reviewer: principal }
  bool
)

;; Individual review records
(define-map reviews
  { paper-id: uint, reviewer: principal }
  {
    methodology-score: uint,    ;; 0-100
    novelty-score: uint,        ;; 0-100
    clarity-score: uint,        ;; 0-100
    significance-score: uint,   ;; 0-100
    overall-score: uint,        ;; computed average
    comments-hash: (buff 32),   ;; hash of detailed comments stored off-chain
    reviewed-at: uint
  }
)

;; =====================
;; Private Functions
;; =====================

;; Check if a principal is a registered reviewer
(define-private (is-registered-reviewer (who principal))
  (is-some (map-get? reviewers who))
)

;; Check if caller is contract owner
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

;; Validate a score is within 0-100
(define-private (is-valid-score (score uint))
  (and (>= score u0) (<= score MAX-SCORE))
)

;; Compute the average of four scores
(define-private (compute-average (a uint) (b uint) (c uint) (d uint))
  (/ (+ a b c d) u4)
)

;; =====================
;; Public Functions
;; =====================

;; --- Reviewer Registration ---

;; Register as a peer reviewer
(define-public (register-as-reviewer)
  (begin
    (asserts! (is-none (map-get? reviewers tx-sender)) ERR-ALREADY-REGISTERED)
    (map-set reviewers tx-sender
      {
        reputation: u50,
        reviews-completed: u0,
        registered-at: stacks-block-height
      }
    )
    (var-set total-registered-reviewers (+ (var-get total-registered-reviewers) u1))
    (ok true)
  )
)

;; --- Paper Submission ---

;; Submit a new academic paper for review
(define-public (submit-paper (title (string-utf8 256)) (content-hash (buff 32)))
  (let
    (
      (new-id (+ (var-get paper-id-nonce) u1))
    )
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (map-set papers new-id
      {
        author: tx-sender,
        title: title,
        content-hash: content-hash,
        status: STATUS-SUBMITTED,
        review-count: u0,
        total-score: u0,
        submitted-at: stacks-block-height
      }
    )
    (var-set paper-id-nonce new-id)
    (ok new-id)
  )
)

;; --- Reviewer Assignment ---

;; Contract owner assigns a registered reviewer to a paper
(define-public (assign-reviewer (paper-id uint) (reviewer principal))
  (let
    (
      (paper (unwrap! (map-get? papers paper-id) ERR-PAPER-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-reviewer reviewer) ERR-REVIEWER-NOT-REGISTERED)
    (asserts! (not (is-eq (get author paper) reviewer)) ERR-AUTHOR-CANNOT-REVIEW-OWN)
    (asserts! (or (is-eq (get status paper) STATUS-SUBMITTED)
                  (is-eq (get status paper) STATUS-UNDER-REVIEW))
              ERR-PAPER-ALREADY-FINALIZED)
    (asserts! (is-none (map-get? paper-reviewer-assignments { paper-id: paper-id, reviewer: reviewer }))
              ERR-ALREADY-REVIEWER)

    ;; Assign the reviewer
    (map-set paper-reviewer-assignments { paper-id: paper-id, reviewer: reviewer } true)

    ;; Move paper to under-review if still submitted
    (if (is-eq (get status paper) STATUS-SUBMITTED)
      (map-set papers paper-id (merge paper { status: STATUS-UNDER-REVIEW }))
      true
    )
    (ok true)
  )
)

;; --- Review Submission ---

;; Submit a review for an assigned paper
(define-public (submit-review
    (paper-id uint)
    (methodology-score uint)
    (novelty-score uint)
    (clarity-score uint)
    (significance-score uint)
    (comments-hash (buff 32))
  )
  (let
    (
      (paper (unwrap! (map-get? papers paper-id) ERR-PAPER-NOT-FOUND))
      (reviewer-info (unwrap! (map-get? reviewers tx-sender) ERR-REVIEWER-NOT-REGISTERED))
      (avg-score (compute-average methodology-score novelty-score clarity-score significance-score))
    )
    ;; Validate state
    (asserts! (is-eq (get status paper) STATUS-UNDER-REVIEW) ERR-PAPER-NOT-UNDER-REVIEW)
    (asserts! (is-some (map-get? paper-reviewer-assignments { paper-id: paper-id, reviewer: tx-sender }))
              ERR-NOT-REVIEWER)
    (asserts! (is-none (map-get? reviews { paper-id: paper-id, reviewer: tx-sender }))
              ERR-ALREADY-REVIEWED)

    ;; Validate scores
    (asserts! (is-valid-score methodology-score) ERR-INVALID-SCORE)
    (asserts! (is-valid-score novelty-score) ERR-INVALID-SCORE)
    (asserts! (is-valid-score clarity-score) ERR-INVALID-SCORE)
    (asserts! (is-valid-score significance-score) ERR-INVALID-SCORE)

    ;; Store the review
    (map-set reviews { paper-id: paper-id, reviewer: tx-sender }
      {
        methodology-score: methodology-score,
        novelty-score: novelty-score,
        clarity-score: clarity-score,
        significance-score: significance-score,
        overall-score: avg-score,
        comments-hash: comments-hash,
        reviewed-at: stacks-block-height
      }
    )

    ;; Update paper aggregates
    (map-set papers paper-id
      (merge paper {
        review-count: (+ (get review-count paper) u1),
        total-score: (+ (get total-score paper) avg-score)
      })
    )

    ;; Update reviewer stats
    (map-set reviewers tx-sender
      (merge reviewer-info {
        reviews-completed: (+ (get reviews-completed reviewer-info) u1),
        reputation: (+ (get reputation reviewer-info) u1)
      })
    )

    (ok avg-score)
  )
)

;; --- Governance: Finalize Paper Decision ---

;; Finalize the acceptance or rejection of a paper based on review scores
(define-public (finalize-paper (paper-id uint))
  (let
    (
      (paper (unwrap! (map-get? papers paper-id) ERR-PAPER-NOT-FOUND))
      (review-count (get review-count paper))
      (avg (if (> review-count u0)
              (/ (get total-score paper) review-count)
              u0))
      (new-status (if (>= avg ACCEPTANCE-THRESHOLD) STATUS-ACCEPTED STATUS-REJECTED))
    )
    ;; Only owner or the paper author can trigger finalization
    (asserts! (or (is-contract-owner) (is-eq tx-sender (get author paper))) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status paper) STATUS-UNDER-REVIEW) ERR-PAPER-NOT-UNDER-REVIEW)
    (asserts! (>= review-count MIN-REVIEWS-REQUIRED) ERR-NOT-ENOUGH-REVIEWS)

    ;; Set final status
    (map-set papers paper-id (merge paper { status: new-status }))

    (ok new-status)
  )
)

;; =====================
;; Read-Only Functions
;; =====================

;; Get paper details
(define-read-only (get-paper (paper-id uint))
  (map-get? papers paper-id)
)

;; Get reviewer profile
(define-read-only (get-reviewer (who principal))
  (map-get? reviewers who)
)

;; Get a specific review
(define-read-only (get-review (paper-id uint) (reviewer principal))
  (map-get? reviews { paper-id: paper-id, reviewer: reviewer })
)

;; Check if a reviewer is assigned to a paper
(define-read-only (is-assigned (paper-id uint) (reviewer principal))
  (default-to false (map-get? paper-reviewer-assignments { paper-id: paper-id, reviewer: reviewer }))
)

;; Get the current paper count
(define-read-only (get-paper-count)
  (var-get paper-id-nonce)
)

;; Get the total number of registered reviewers
(define-read-only (get-total-reviewers)
  (var-get total-registered-reviewers)
)

;; Get the computed average score for a paper
(define-read-only (get-paper-average-score (paper-id uint))
  (match (map-get? papers paper-id)
    paper (if (> (get review-count paper) u0)
            (ok (/ (get total-score paper) (get review-count paper)))
            (ok u0))
    ERR-PAPER-NOT-FOUND
  )
)

;; Get the paper status as a human-readable string
(define-read-only (get-paper-status-label (paper-id uint))
  (match (map-get? papers paper-id)
    paper (ok (if (is-eq (get status paper) STATUS-SUBMITTED)
                "submitted"
                (if (is-eq (get status paper) STATUS-UNDER-REVIEW)
                  "under-review"
                  (if (is-eq (get status paper) STATUS-ACCEPTED)
                    "accepted"
                    "rejected"))))
    ERR-PAPER-NOT-FOUND
  )
)
