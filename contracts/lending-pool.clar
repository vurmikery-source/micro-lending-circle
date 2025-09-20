;; Lending Pool Contract - Manages Contributions and Payouts
;; This contract handles member contributions, pool accumulation,
;; and automated payout distribution for micro-lending circles

;; Error Constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_CIRCLE_NOT_FOUND (err u201))
(define-constant ERR_NOT_MEMBER (err u202))
(define-constant ERR_CIRCLE_INACTIVE (err u203))
(define-constant ERR_INVALID_AMOUNT (err u204))
(define-constant ERR_ALREADY_CONTRIBUTED (err u205))
(define-constant ERR_INSUFFICIENT_FUNDS (err u206))
(define-constant ERR_PAYOUT_NOT_DUE (err u207))
(define-constant ERR_ALREADY_RECEIVED_PAYOUT (err u208))
(define-constant ERR_CIRCLE_COMPLETED (err u209))
(define-constant ERR_INVALID_MEMBER_ID (err u210))
(define-constant ERR_POOL_INSUFFICIENT (err u211))
(define-constant ERR_MEMBER_NOT_ELIGIBLE (err u212))

;; Contract References
(define-constant CIRCLE_MANAGER_CONTRACT .circle-manager)

;; Contribution tracking for current cycle
(define-map cycle-contributions
  { circle-id: uint, cycle-number: uint, member-id: uint }
  {
    amount: uint,
    contributed-at: uint,
    is-paid: bool
  }
)

;; Pool balances for each circle
(define-map circle-pools
  { circle-id: uint }
  {
    current-balance: uint,
    total-accumulated: uint,
    current-cycle: uint,
    last-payout-at: uint,
    payouts-completed: uint
  }
)

;; Payout history tracking
(define-map payout-history
  { circle-id: uint, member-id: uint }
  {
    payout-amount: uint,
    payout-cycle: uint,
    payout-at: uint,
    total-contributed: uint
  }
)

;; Member contribution summary
(define-map member-contributions
  { circle-id: uint, member-id: uint }
  {
    total-contributed: uint,
    cycles-contributed: uint,
    last-contribution-cycle: uint,
    expected-contributions: uint
  }
)

;; Cycle information
(define-map cycle-info
  { circle-id: uint, cycle-number: uint }
  {
    started-at: uint,
    payout-member: uint,
    total-collected: uint,
    is-completed: bool,
    members-contributed: uint
  }
)

;; Public Functions

;; Initialize a circle's pool when it becomes active
(define-public (initialize-pool (circle-id uint))
  (let
    (
      (circle-data (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-circle circle-id) ERR_CIRCLE_NOT_FOUND))
    )
    (asserts! (contract-call? CIRCLE_MANAGER_CONTRACT is-circle-active circle-id) ERR_CIRCLE_INACTIVE)
    
    ;; Initialize pool data
    (map-set circle-pools
      { circle-id: circle-id }
      {
        current-balance: u0,
        total-accumulated: u0,
        current-cycle: u1,
        last-payout-at: u0,
        payouts-completed: u0
      }
    )
    
    ;; Initialize first cycle
    (map-set cycle-info
      { circle-id: circle-id, cycle-number: u1 }
      {
        started-at: stacks-block-height,
        payout-member: u1,
        total-collected: u0,
        is-completed: false,
        members-contributed: u0
      }
    )
    
    (ok true)
  )
)

;; Make a contribution to the pool
(define-public (contribute (circle-id uint) (amount uint))
  (let
    (
      (circle-data (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-circle circle-id) ERR_CIRCLE_NOT_FOUND))
      (member-id (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-member-id tx-sender circle-id) ERR_NOT_MEMBER))
      (pool-data (unwrap! (map-get? circle-pools { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
      (current-cycle (get current-cycle pool-data))
      (expected-amount (get contribution-amount circle-data))
    )
    (asserts! (contract-call? CIRCLE_MANAGER_CONTRACT is-circle-active circle-id) ERR_CIRCLE_INACTIVE)
    (asserts! (is-eq amount expected-amount) ERR_INVALID_AMOUNT)
    
    ;; Check if already contributed this cycle
    (asserts! (is-none (map-get? cycle-contributions { circle-id: circle-id, cycle-number: current-cycle, member-id: member-id })) ERR_ALREADY_CONTRIBUTED)
    
    ;; Transfer contribution to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Record contribution
    (map-set cycle-contributions
      { circle-id: circle-id, cycle-number: current-cycle, member-id: member-id }
      {
        amount: amount,
        contributed-at: stacks-block-height,
        is-paid: true
      }
    )
    
    ;; Update member contribution summary
    (let
      (
        (member-summary (default-to
          { total-contributed: u0, cycles-contributed: u0, last-contribution-cycle: u0, expected-contributions: u0 }
          (map-get? member-contributions { circle-id: circle-id, member-id: member-id })
        ))
      )
      (map-set member-contributions
        { circle-id: circle-id, member-id: member-id }
        {
          total-contributed: (+ (get total-contributed member-summary) amount),
          cycles-contributed: (+ (get cycles-contributed member-summary) u1),
          last-contribution-cycle: current-cycle,
          expected-contributions: (get expected-contributions member-summary)
        }
      )
    )
    
    ;; Update pool balance
    (map-set circle-pools
      { circle-id: circle-id }
      {
        current-balance: (+ (get current-balance pool-data) amount),
        total-accumulated: (+ (get total-accumulated pool-data) amount),
        current-cycle: current-cycle,
        last-payout-at: (get last-payout-at pool-data),
        payouts-completed: (get payouts-completed pool-data)
      }
    )
    
    ;; Update cycle info
    (let
      (
        (cycle-data (unwrap-panic (map-get? cycle-info { circle-id: circle-id, cycle-number: current-cycle })))
      )
      (map-set cycle-info
        { circle-id: circle-id, cycle-number: current-cycle }
        {
          started-at: (get started-at cycle-data),
          payout-member: (get payout-member cycle-data),
          total-collected: (+ (get total-collected cycle-data) amount),
          is-completed: (get is-completed cycle-data),
          members-contributed: (+ (get members-contributed cycle-data) u1)
        }
      )
    )
    
    ;; Check if all members contributed and trigger payout
    (let
      (
        (updated-cycle-data (unwrap-panic (map-get? cycle-info { circle-id: circle-id, cycle-number: current-cycle })))
        (member-count (get member-count circle-data))
      )
      (if (is-eq (get members-contributed updated-cycle-data) member-count)
        (try! (process-payout circle-id current-cycle))
        true
      )
    )
    
    (ok true)
  )
)

;; Process payout for the current cycle
(define-private (process-payout (circle-id uint) (cycle-number uint))
  (let
    (
      (circle-data (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-circle circle-id) ERR_CIRCLE_NOT_FOUND))
      (pool-data (unwrap! (map-get? circle-pools { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
      (cycle-data (unwrap! (map-get? cycle-info { circle-id: circle-id, cycle-number: cycle-number }) ERR_CIRCLE_NOT_FOUND))
      (payout-member-id (get payout-member cycle-data))
      (member-data (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-member circle-id payout-member-id) ERR_MEMBER_NOT_ELIGIBLE))
      (payout-amount (get total-collected cycle-data))
      (recipient-address (get member-address member-data))
    )
    (asserts! (> payout-amount u0) ERR_POOL_INSUFFICIENT)
    (asserts! (not (get has-received-payout member-data)) ERR_ALREADY_RECEIVED_PAYOUT)
    
    ;; Transfer payout to member
    (try! (as-contract (stx-transfer? payout-amount tx-sender recipient-address)))
    
    ;; Record payout
    (map-set payout-history
      { circle-id: circle-id, member-id: payout-member-id }
      {
        payout-amount: payout-amount,
        payout-cycle: cycle-number,
        payout-at: stacks-block-height,
        total-contributed: (get total-contributed 
          (default-to 
            { total-contributed: u0, cycles-contributed: u0, last-contribution-cycle: u0, expected-contributions: u0 }
            (map-get? member-contributions { circle-id: circle-id, member-id: payout-member-id })
          )
        )
      }
    )
    
    ;; Mark cycle as completed
    (map-set cycle-info
      { circle-id: circle-id, cycle-number: cycle-number }
      (merge cycle-data { is-completed: true })
    )
    
    ;; Update pool data
    (let
      (
        (new-payouts-completed (+ (get payouts-completed pool-data) u1))
        (member-count (get member-count circle-data))
      )
      (map-set circle-pools
        { circle-id: circle-id }
        {
          current-balance: (- (get current-balance pool-data) payout-amount),
          total-accumulated: (get total-accumulated pool-data),
          current-cycle: (if (< new-payouts-completed member-count) (+ cycle-number u1) cycle-number),
          last-payout-at: stacks-block-height,
          payouts-completed: new-payouts-completed
        }
      )
      
      ;; Check if circle is completed
      (if (is-eq new-payouts-completed member-count)
        (try! (contract-call? CIRCLE_MANAGER_CONTRACT complete-circle circle-id))
        ;; Start next cycle if not completed
        (if (< new-payouts-completed member-count)
          (map-set cycle-info
            { circle-id: circle-id, cycle-number: (+ cycle-number u1) }
            {
              started-at: stacks-block-height,
              payout-member: (+ payout-member-id u1),
              total-collected: u0,
              is-completed: false,
              members-contributed: u0
            }
          )
          true
        )
      )
    )
    
    (ok true)
  )
)

;; Emergency withdrawal for cancelled circles
(define-public (emergency-withdraw (circle-id uint))
  (let
    (
      (circle-data (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-circle circle-id) ERR_CIRCLE_NOT_FOUND))
      (member-id (unwrap! (contract-call? CIRCLE_MANAGER_CONTRACT get-member-id tx-sender circle-id) ERR_NOT_MEMBER))
      (member-summary (unwrap! (map-get? member-contributions { circle-id: circle-id, member-id: member-id }) ERR_NOT_MEMBER))
    )
    ;; Only allow if circle is cancelled
    (asserts! (is-eq (get status circle-data) u3) ERR_UNAUTHORIZED) ;; STATUS_CANCELLED = u3
    
    (let
      (
        (withdrawal-amount (get total-contributed member-summary))
      )
      (asserts! (> withdrawal-amount u0) ERR_INSUFFICIENT_FUNDS)
      
      ;; Transfer back contributed funds
      (try! (as-contract (stx-transfer? withdrawal-amount tx-sender tx-sender)))
      
      ;; Clear member contributions
      (map-delete member-contributions { circle-id: circle-id, member-id: member-id })
      
      (ok withdrawal-amount)
    )
  )
)

;; Read-only functions

;; Get pool information
(define-read-only (get-pool-info (circle-id uint))
  (map-get? circle-pools { circle-id: circle-id })
)

;; Get member contribution summary
(define-read-only (get-member-contributions (circle-id uint) (member-id uint))
  (map-get? member-contributions { circle-id: circle-id, member-id: member-id })
)

;; Get payout history for a member
(define-read-only (get-payout-history (circle-id uint) (member-id uint))
  (map-get? payout-history { circle-id: circle-id, member-id: member-id })
)

;; Get cycle information
(define-read-only (get-cycle-info (circle-id uint) (cycle-number uint))
  (map-get? cycle-info { circle-id: circle-id, cycle-number: cycle-number })
)

;; Get cycle contribution for a member
(define-read-only (get-cycle-contribution (circle-id uint) (cycle-number uint) (member-id uint))
  (map-get? cycle-contributions { circle-id: circle-id, cycle-number: cycle-number, member-id: member-id })
)

;; Check if member has contributed in current cycle
(define-read-only (has-contributed-this-cycle (circle-id uint) (member-id uint))
  (let
    (
      (pool-data (map-get? circle-pools { circle-id: circle-id }))
    )
    (match pool-data
      pool-info
        (is-some (map-get? cycle-contributions 
          { circle-id: circle-id, cycle-number: (get current-cycle pool-info), member-id: member-id }))
      false
    )
  )
)

;; Get current cycle for a circle
(define-read-only (get-current-cycle (circle-id uint))
  (match (map-get? circle-pools { circle-id: circle-id })
    pool-data (some (get current-cycle pool-data))
    none
  )
)

;; Get member contribution percentage for a circle
(define-read-only (get-member-contribution-percentage (circle-id uint) (member-id uint))
  (let
    (
      (pool-data (map-get? circle-pools { circle-id: circle-id }))
      (member-data (map-get? member-contributions { circle-id: circle-id, member-id: member-id }))
    )
    (match pool-data
      pool-info
        (match member-data
          member-info
            (if (> (get total-accumulated pool-info) u0)
              (/ (* (get total-contributed member-info) u100) (get total-accumulated pool-info))
              u0
            )
          u0
        )
      u0
    )
  )
)

