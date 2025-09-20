;; Circle Manager Contract - Manages Micro-Lending Circles
;; This contract handles the creation and management of lending circles
;; including member registration, circle lifecycle, and parameter management

;; Error Constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_CIRCLE_NOT_FOUND (err u101))
(define-constant ERR_CIRCLE_FULL (err u102))
(define-constant ERR_ALREADY_MEMBER (err u103))
(define-constant ERR_NOT_MEMBER (err u104))
(define-constant ERR_CIRCLE_ACTIVE (err u105))
(define-constant ERR_CIRCLE_COMPLETED (err u106))
(define-constant ERR_INVALID_PARAMS (err u107))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u108))
(define-constant ERR_INVALID_CIRCLE_ID (err u109))
(define-constant ERR_CIRCLE_NOT_READY (err u110))

;; Contract Owner
(define-constant CONTRACT_OWNER tx-sender)

;; Circle Status Constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_COMPLETED u2)
(define-constant STATUS_CANCELLED u3)

;; Maximum limits
(define-constant MAX_CIRCLE_MEMBERS u20)
(define-constant MIN_CIRCLE_MEMBERS u3)
(define-constant MAX_CONTRIBUTION_AMOUNT u1000000000000) ;; 1 million STX
(define-constant MIN_CONTRIBUTION_AMOUNT u1000000) ;; 1 STX

;; Data Variables
(define-data-var next-circle-id uint u1)
(define-data-var total-circles uint u0)

;; Circle Data Structure
(define-map circles
  { circle-id: uint }
  {
    organizer: principal,
    max-members: uint,
    contribution-amount: uint,
    cycle-duration: uint,
    registration-fee: uint,
    member-count: uint,
    status: uint,
    created-at: uint,
    next-payout-member: uint
  }
)

;; Circle Members Mapping
(define-map circle-members
  { circle-id: uint, member-id: uint }
  {
    member-address: principal,
    joined-at: uint,
    payout-position: uint,
    has-received-payout: bool,
    total-contributions: uint
  }
)

;; Member to Circle Mapping (for quick lookups)
(define-map member-circles
  { member-address: principal, circle-id: uint }
  { member-id: uint, is-active: bool }
)

;; Circle Statistics
(define-map circle-stats
  { circle-id: uint }
  {
    total-contributions: uint,
    total-payouts: uint,
    active-since: (optional uint),
    completed-at: (optional uint)
  }
)

;; Public Functions

;; Create a new lending circle
(define-public (create-circle (max-members uint) (contribution-amount uint) (cycle-duration uint))
  (let
    (
      (circle-id (var-get next-circle-id))
      (registration-fee (/ contribution-amount u10)) ;; 10% of contribution as registration fee
    )
    (asserts! (and (>= max-members MIN_CIRCLE_MEMBERS) (<= max-members MAX_CIRCLE_MEMBERS)) ERR_INVALID_PARAMS)
    (asserts! (and (>= contribution-amount MIN_CONTRIBUTION_AMOUNT) (<= contribution-amount MAX_CONTRIBUTION_AMOUNT)) ERR_INVALID_PARAMS)
    (asserts! (> cycle-duration u0) ERR_INVALID_PARAMS)
    
    ;; Create circle record
    (map-set circles
      { circle-id: circle-id }
      {
        organizer: tx-sender,
        max-members: max-members,
        contribution-amount: contribution-amount,
        cycle-duration: cycle-duration,
        registration-fee: registration-fee,
        member-count: u0,
        status: STATUS_PENDING,
        created-at: stacks-block-height,
        next-payout-member: u1
      }
    )
    
    ;; Initialize circle statistics
    (map-set circle-stats
      { circle-id: circle-id }
      {
        total-contributions: u0,
        total-payouts: u0,
        active-since: none,
        completed-at: none
      }
    )
    
    ;; Update counters
    (var-set next-circle-id (+ circle-id u1))
    (var-set total-circles (+ (var-get total-circles) u1))
    
    (ok circle-id)
  )
)

;; Register as a member of a circle
(define-public (register-member (circle-id uint))
  (let
    (
      (circle-data (unwrap! (map-get? circles { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
      (current-member-count (get member-count circle-data))
      (registration-fee (get registration-fee circle-data))
      (next-member-id (+ current-member-count u1))
    )
    (asserts! (is-eq (get status circle-data) STATUS_PENDING) ERR_CIRCLE_ACTIVE)
    (asserts! (< current-member-count (get max-members circle-data)) ERR_CIRCLE_FULL)
    (asserts! (is-none (map-get? member-circles { member-address: tx-sender, circle-id: circle-id })) ERR_ALREADY_MEMBER)
    
    ;; Transfer registration fee to contract
    (try! (stx-transfer? registration-fee tx-sender (as-contract tx-sender)))
    
    ;; Add member to circle
    (map-set circle-members
      { circle-id: circle-id, member-id: next-member-id }
      {
        member-address: tx-sender,
        joined-at: stacks-block-height,
        payout-position: next-member-id,
        has-received-payout: false,
        total-contributions: u0
      }
    )
    
    ;; Update member-circles mapping
    (map-set member-circles
      { member-address: tx-sender, circle-id: circle-id }
      { member-id: next-member-id, is-active: true }
    )
    
    ;; Update circle member count
    (map-set circles
      { circle-id: circle-id }
      (merge circle-data { member-count: next-member-id })
    )
    
    ;; Activate circle if full
    (if (is-eq next-member-id (get max-members circle-data))
      (begin
        (map-set circles
          { circle-id: circle-id }
          (merge circle-data { member-count: next-member-id, status: STATUS_ACTIVE })
        )
        (map-set circle-stats
          { circle-id: circle-id }
          (merge 
            (unwrap-panic (map-get? circle-stats { circle-id: circle-id }))
            { active-since: (some stacks-block-height) }
          )
        )
      )
      true
    )
    
    (ok next-member-id)
  )
)

;; Manually activate a circle (organizer only)
(define-public (activate-circle (circle-id uint))
  (let
    (
      (circle-data (unwrap! (map-get? circles { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get organizer circle-data)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status circle-data) STATUS_PENDING) ERR_CIRCLE_ACTIVE)
    (asserts! (>= (get member-count circle-data) MIN_CIRCLE_MEMBERS) ERR_CIRCLE_NOT_READY)
    
    ;; Activate the circle
    (map-set circles
      { circle-id: circle-id }
      (merge circle-data { status: STATUS_ACTIVE })
    )
    
    ;; Update statistics
    (map-set circle-stats
      { circle-id: circle-id }
      (merge 
        (unwrap-panic (map-get? circle-stats { circle-id: circle-id }))
        { active-since: (some stacks-block-height) }
      )
    )
    
    (ok true)
  )
)

;; Complete a circle (called by lending-pool contract)
(define-public (complete-circle (circle-id uint))
  (let
    (
      (circle-data (unwrap! (map-get? circles { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
    )
    (asserts! (is-eq contract-caller (as-contract tx-sender)) ERR_UNAUTHORIZED) ;; Only lending-pool can call this
    (asserts! (is-eq (get status circle-data) STATUS_ACTIVE) ERR_CIRCLE_COMPLETED)
    
    ;; Mark circle as completed
    (map-set circles
      { circle-id: circle-id }
      (merge circle-data { status: STATUS_COMPLETED })
    )
    
    ;; Update statistics
    (map-set circle-stats
      { circle-id: circle-id }
      (merge 
        (unwrap-panic (map-get? circle-stats { circle-id: circle-id }))
        { completed-at: (some stacks-block-height) }
      )
    )
    
    (ok true)
  )
)

;; Emergency pause circle (organizer only)
(define-public (cancel-circle (circle-id uint))
  (let
    (
      (circle-data (unwrap! (map-get? circles { circle-id: circle-id }) ERR_CIRCLE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get organizer circle-data)) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq (get status circle-data) STATUS_COMPLETED)) ERR_CIRCLE_COMPLETED)
    
    ;; Cancel the circle
    (map-set circles
      { circle-id: circle-id }
      (merge circle-data { status: STATUS_CANCELLED })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get circle information
(define-read-only (get-circle (circle-id uint))
  (map-get? circles { circle-id: circle-id })
)

;; Get circle statistics
(define-read-only (get-circle-stats (circle-id uint))
  (map-get? circle-stats { circle-id: circle-id })
)

;; Get member information
(define-read-only (get-member (circle-id uint) (member-id uint))
  (map-get? circle-members { circle-id: circle-id, member-id: member-id })
)

;; Check if user is member of circle
(define-read-only (is-circle-member (member-address principal) (circle-id uint))
  (is-some (map-get? member-circles { member-address: member-address, circle-id: circle-id }))
)

;; Get member ID for a user in a circle
(define-read-only (get-member-id (member-address principal) (circle-id uint))
  (match (map-get? member-circles { member-address: member-address, circle-id: circle-id })
    member-data (some (get member-id member-data))
    none
  )
)

;; Get total circles created
(define-read-only (get-total-circles)
  (var-get total-circles)
)

;; Get next circle ID
(define-read-only (get-next-circle-id)
  (var-get next-circle-id)
)

;; Check if circle is active
(define-read-only (is-circle-active (circle-id uint))
  (match (map-get? circles { circle-id: circle-id })
    circle-data (is-eq (get status circle-data) STATUS_ACTIVE)
    false
  )
)

;; Check if circle is completed
(define-read-only (is-circle-completed (circle-id uint))
  (match (map-get? circles { circle-id: circle-id })
    circle-data (is-eq (get status circle-data) STATUS_COMPLETED)
    false
  )
)

