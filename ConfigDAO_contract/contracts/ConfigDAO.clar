;; title: ConfigDAO
;; version: 1.0.0
;; summary: Protocol configuration governance for fee adjustments and oracle parameter updates via on-chain proposals
;; description:
;;   ConfigDAO enables authorised governance members to submit, vote on, and execute on-chain
;;   proposals that modify protocol fee parameters (fee-bps, min-fee, max-fee) and oracle
;;   parameters (oracle address, price-staleness-threshold).  A simple majority of voting
;;   members must approve a proposal within its voting window before it can be executed.

;; -----------------------------------------------------------------------
;; constants
;; -----------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-MEMBER        (err u101))
(define-constant ERR-NOT-MEMBER            (err u102))
(define-constant ERR-INVALID-PROPOSAL-TYPE (err u103))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u104))
(define-constant ERR-PROPOSAL-NOT-ACTIVE   (err u105))
(define-constant ERR-ALREADY-VOTED         (err u106))
(define-constant ERR-VOTING-ENDED          (err u107))
(define-constant ERR-VOTING-STILL-OPEN     (err u108))
(define-constant ERR-QUORUM-NOT-MET        (err u109))
(define-constant ERR-PROPOSAL-DEFEATED     (err u110))
(define-constant ERR-ALREADY-EXECUTED      (err u111))
(define-constant ERR-INVALID-VALUE         (err u112))
(define-constant ERR-MEMBER-NOT-FOUND      (err u113))

;; Proposal types
(define-constant PROPOSAL-TYPE-FEE-BPS               u1)
(define-constant PROPOSAL-TYPE-MIN-FEE               u2)
(define-constant PROPOSAL-TYPE-MAX-FEE               u3)
(define-constant PROPOSAL-TYPE-ORACLE-ADDRESS         u4)
(define-constant PROPOSAL-TYPE-STALENESS-THRESHOLD    u5)

;; Governance configuration defaults
(define-constant DEFAULT-VOTING-PERIOD     u1440)   ;; ~10 days in blocks (144 blocks/day)
(define-constant DEFAULT-QUORUM-THRESHOLD  u51)     ;; 51 % of members must vote

;; Protocol parameter defaults
(define-constant DEFAULT-FEE-BPS           u30)     ;; 0.30 %
(define-constant DEFAULT-MIN-FEE           u1)      ;; 1 micro-unit
(define-constant DEFAULT-MAX-FEE           u10000)  ;; 10 000 micro-units
(define-constant DEFAULT-STALENESS-THRESHOLD u144)  ;; ~1 day in blocks

;; -----------------------------------------------------------------------
;; data vars
;; -----------------------------------------------------------------------

;; Governance
(define-data-var proposal-counter    uint u0)
(define-data-var member-count        uint u0)
(define-data-var voting-period       uint DEFAULT-VOTING-PERIOD)
(define-data-var quorum-threshold    uint DEFAULT-QUORUM-THRESHOLD)   ;; percentage 1-100

;; Protocol fee parameters
(define-data-var fee-bps             uint DEFAULT-FEE-BPS)
(define-data-var min-fee             uint DEFAULT-MIN-FEE)
(define-data-var max-fee             uint DEFAULT-MAX-FEE)

;; Oracle parameters
(define-data-var oracle-address      principal CONTRACT-OWNER)
(define-data-var staleness-threshold uint DEFAULT-STALENESS-THRESHOLD)

;; -----------------------------------------------------------------------
;; data maps
;; -----------------------------------------------------------------------

;; Governance members  (principal -> joined-at-block)
(define-map members principal uint)

;; Proposals
(define-map proposals
  uint                            ;; proposal-id
  {
    proposer:       principal,
    proposal-type:  uint,
    ;; For numeric parameter proposals the new value is stored here.
    ;; For oracle-address proposals the value encodes the principal as
    ;; a hash - the actual principal is stored separately in proposal-principals.
    new-value:      uint,
    description:    (string-utf8 256),
    created-at:     uint,
    voting-ends-at: uint,
    votes-for:      uint,
    votes-against:  uint,
    executed:       bool,
    defeated:       bool
  }
)

;; Separate map to hold the new principal value for oracle-address proposals
(define-map proposal-principals uint principal)

;; Vote records  (proposal-id, voter) -> voted?
(define-map votes { proposal-id: uint, voter: principal } bool)

;; -----------------------------------------------------------------------
;; private helpers
;; -----------------------------------------------------------------------

(define-private (is-member (addr principal))
  (is-some (map-get? members addr))
)

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-valid-proposal-type (ptype uint))
  (or
    (is-eq ptype PROPOSAL-TYPE-FEE-BPS)
    (is-eq ptype PROPOSAL-TYPE-MIN-FEE)
    (is-eq ptype PROPOSAL-TYPE-MAX-FEE)
    (is-eq ptype PROPOSAL-TYPE-ORACLE-ADDRESS)
    (is-eq ptype PROPOSAL-TYPE-STALENESS-THRESHOLD)
  )
)

;; Returns the majority-vote percentage needed given current quorum-threshold
(define-private (majority-votes-needed (total-members uint))
  (/ (* total-members (var-get quorum-threshold)) u100)
)

;; -----------------------------------------------------------------------
;; member management  (owner only)
;; -----------------------------------------------------------------------

(define-public (add-member (new-member principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-member new-member)) ERR-ALREADY-MEMBER)
    (map-set members new-member stacks-block-height)
    (var-set member-count (+ (var-get member-count) u1))
    (ok true)
  )
)

(define-public (remove-member (addr principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-member addr) ERR-MEMBER-NOT-FOUND)
    (map-delete members addr)
    (var-set member-count (- (var-get member-count) u1))
    (ok true)
  )
)

;; -----------------------------------------------------------------------
;; governance parameter updates  (owner only)
;; -----------------------------------------------------------------------

(define-public (set-voting-period (blocks uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-VALUE)
    (var-set voting-period blocks)
    (ok true)
  )
)

(define-public (set-quorum-threshold (pct uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (> pct u0) (<= pct u100)) ERR-INVALID-VALUE)
    (var-set quorum-threshold pct)
    (ok true)
  )
)

;; -----------------------------------------------------------------------
;; proposal submission
;; -----------------------------------------------------------------------

;; Submit a numeric-value proposal (fee-bps, min-fee, max-fee, staleness-threshold)
(define-public (submit-proposal
    (proposal-type  uint)
    (new-value      uint)
    (description    (string-utf8 256)))
  (let ((pid (+ (var-get proposal-counter) u1)))
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-valid-proposal-type proposal-type) ERR-INVALID-PROPOSAL-TYPE)
    (asserts! (not (is-eq proposal-type PROPOSAL-TYPE-ORACLE-ADDRESS)) ERR-INVALID-PROPOSAL-TYPE)
    (asserts! (> new-value u0) ERR-INVALID-VALUE)
    (map-set proposals pid {
      proposer:       tx-sender,
      proposal-type:  proposal-type,
      new-value:      new-value,
      description:    description,
      created-at:     stacks-block-height,
      voting-ends-at: (+ stacks-block-height (var-get voting-period)),
      votes-for:      u0,
      votes-against:  u0,
      executed:       false,
      defeated:       false
    })
    (var-set proposal-counter pid)
    (ok pid)
  )
)

;; Submit an oracle-address proposal (principal value stored separately)
(define-public (submit-oracle-address-proposal
    (new-oracle     principal)
    (description    (string-utf8 256)))
  (let ((pid (+ (var-get proposal-counter) u1)))
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (map-set proposals pid {
      proposer:       tx-sender,
      proposal-type:  PROPOSAL-TYPE-ORACLE-ADDRESS,
      new-value:      u0,
      description:    description,
      created-at:     stacks-block-height,
      voting-ends-at: (+ stacks-block-height (var-get voting-period)),
      votes-for:      u0,
      votes-against:  u0,
      executed:       false,
      defeated:       false
    })
    (map-set proposal-principals pid new-oracle)
    (var-set proposal-counter pid)
    (ok pid)
  )
)

;; -----------------------------------------------------------------------
;; voting
;; -----------------------------------------------------------------------

(define-public (vote (proposal-id uint) (support bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (vote-key { proposal-id: proposal-id, voter: tx-sender })
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (not (get executed proposal)) ERR-ALREADY-EXECUTED)
    (asserts! (not (get defeated proposal)) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (<= stacks-block-height (get voting-ends-at proposal)) ERR-VOTING-ENDED)
    (asserts! (is-none (map-get? votes vote-key)) ERR-ALREADY-VOTED)
    (map-set votes vote-key true)
    (if support
      (map-set proposals proposal-id
        (merge proposal { votes-for: (+ (get votes-for proposal) u1) }))
      (map-set proposals proposal-id
        (merge proposal { votes-against: (+ (get votes-against proposal) u1) }))
    )
    (ok true)
  )
)

;; -----------------------------------------------------------------------
;; proposal execution
;; -----------------------------------------------------------------------

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (needed   (majority-votes-needed (var-get member-count)))
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (not (get executed proposal)) ERR-ALREADY-EXECUTED)
    (asserts! (not (get defeated proposal)) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (> stacks-block-height (get voting-ends-at proposal)) ERR-VOTING-STILL-OPEN)
    (asserts! (>= (get votes-for proposal) needed) ERR-QUORUM-NOT-MET)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR-PROPOSAL-DEFEATED)

    ;; Apply the parameter change
    (let ((ptype (get proposal-type proposal))
          (val   (get new-value proposal)))
      (if (is-eq ptype PROPOSAL-TYPE-FEE-BPS)
        (var-set fee-bps val)
        (if (is-eq ptype PROPOSAL-TYPE-MIN-FEE)
          (var-set min-fee val)
          (if (is-eq ptype PROPOSAL-TYPE-MAX-FEE)
            (var-set max-fee val)
            (if (is-eq ptype PROPOSAL-TYPE-STALENESS-THRESHOLD)
              (var-set staleness-threshold val)
              ;; PROPOSAL-TYPE-ORACLE-ADDRESS
              (var-set oracle-address
                (unwrap! (map-get? proposal-principals proposal-id) ERR-PROPOSAL-NOT-FOUND))
            )
          )
        )
      )
    )

    ;; Mark executed
    (map-set proposals proposal-id (merge proposal { executed: true }))
    (ok true)
  )
)

;; -----------------------------------------------------------------------
;; proposal defeat  (callable by anyone after voting window, if quorum not met)
;; -----------------------------------------------------------------------

(define-public (defeat-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (needed   (majority-votes-needed (var-get member-count)))
  )
    (asserts! (not (get executed proposal)) ERR-ALREADY-EXECUTED)
    (asserts! (not (get defeated proposal)) ERR-PROPOSAL-NOT-ACTIVE)
    (asserts! (> stacks-block-height (get voting-ends-at proposal)) ERR-VOTING-STILL-OPEN)
    (asserts!
      (or
        (< (get votes-for proposal) needed)
        (<= (get votes-for proposal) (get votes-against proposal))
      )
      ERR-QUORUM-NOT-MET
    )
    (map-set proposals proposal-id (merge proposal { defeated: true }))
    (ok true)
  )
)

;; -----------------------------------------------------------------------
;; read-only functions
;; -----------------------------------------------------------------------

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-oracle-address (proposal-id uint))
  (map-get? proposal-principals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member-joined-at (addr principal))
  (map-get? members addr)
)

(define-read-only (get-member-count)
  (var-get member-count)
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-voting-period)
  (var-get voting-period)
)

(define-read-only (get-quorum-threshold)
  (var-get quorum-threshold)
)

;; Protocol parameter getters
(define-read-only (get-fee-bps)
  (var-get fee-bps)
)

(define-read-only (get-min-fee)
  (var-get min-fee)
)

(define-read-only (get-max-fee)
  (var-get max-fee)
)

(define-read-only (get-oracle-address)
  (var-get oracle-address)
)

(define-read-only (get-staleness-threshold)
  (var-get staleness-threshold)
)

;; Convenience: full protocol config snapshot
(define-read-only (get-protocol-config)
  {
    fee-bps:             (var-get fee-bps),
    min-fee:             (var-get min-fee),
    max-fee:             (var-get max-fee),
    oracle-address:      (var-get oracle-address),
    staleness-threshold: (var-get staleness-threshold)
  }
)

;; Convenience: full governance config snapshot
(define-read-only (get-governance-config)
  {
    member-count:     (var-get member-count),
    voting-period:    (var-get voting-period),
    quorum-threshold: (var-get quorum-threshold)
  }
)
