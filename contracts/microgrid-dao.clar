;; GridDAO - Blockchain Microgrid DAO Smart Contract
;; Community-managed local power distribution system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-proposal-not-found (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-proposal-expired (err u107))
(define-constant err-proposal-active (err u108))
(define-constant err-insufficient-stake (err u109))
(define-constant err-order-not-found (err u110))
(define-constant err-invalid-price (err u111))
(define-constant err-self-trade (err u112))
(define-constant err-paused (err u113))
(define-constant err-invalid-role (err u114))

;; Minimum stake required to participate in DAO (1000 tokens)
(define-constant min-stake u1000)

;; Proposal voting period (blocks)
(define-constant voting-period u1440)

;; Data Variables
(define-data-var total-members uint u0)
(define-data-var total-energy-produced uint u0)
(define-data-var total-energy-consumed uint u0)
(define-data-var proposal-count uint u0)
(define-data-var order-count uint u0)
(define-data-var grid-revenue uint u0)
(define-data-var contract-paused bool false)

;; Member roles
(define-constant role-producer u1)
(define-constant role-consumer u2)
(define-constant role-both u3)

;; Data Maps

;; Member information
(define-map members
  principal
  {
    role: uint,
    stake: uint,
    energy-balance: uint,
    energy-produced: uint,
    energy-consumed: uint,
    join-block: uint,
    is-active: bool
  }
)

;; Proposals for governance
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposed-at: uint,
    expires-at: uint,
    yes-votes: uint,
    no-votes: uint,
    executed: bool,
    proposal-type: uint
  }
)

;; Vote tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; Energy trading orders
(define-map orders
  uint
  {
    creator: principal,
    order-type: bool,  ;; true = sell, false = buy
    amount: uint,
    price-per-unit: uint,
    filled: uint,
    is-active: bool,
    created-at: uint
  }
)

;; Grid metrics
(define-map grid-stats
  uint  ;; block height
  {
    total-production: uint,
    total-consumption: uint,
    active-members: uint,
    avg-price: uint
  }
)

;; Read-only functions

(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-order (order-id uint))
  (map-get? orders order-id)
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (get-total-energy-produced)
  (ok (var-get total-energy-produced))
)

(define-read-only (get-total-energy-consumed)
  (ok (var-get total-energy-consumed))
)

(define-read-only (get-grid-revenue)
  (ok (var-get grid-revenue))
)

(define-read-only (is-member (account principal))
  (ok (is-some (map-get? members account)))
)

(define-read-only (get-member-energy-balance (member principal))
  (match (map-get? members member)
    member-data (ok (get energy-balance member-data))
    err-not-member
  )
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-count))
)

(define-read-only (get-grid-stats-at-block (height uint))
  (map-get? grid-stats height)
)

;; Private functions

(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (check-paused)
  (not (var-get contract-paused))
)

(define-private (is-valid-member (member principal))
  (match (map-get? members member)
    member-data (get is-active member-data)
    false
  )
)

(define-private (has-minimum-stake (member principal))
  (match (map-get? members member)
    member-data (>= (get stake member-data) min-stake)
    false
  )
)

(define-private (calculate-voting-weight (member principal))
  (match (map-get? members member)
    member-data 
      (let (
        (stake-weight (/ (get stake member-data) u100))
        (production-weight (/ (get energy-produced member-data) u1000))
      )
      (+ stake-weight production-weight)
      )
    u0
  )
)

;; Public functions

;; Register as a member
(define-public (register-member (role uint) (initial-stake uint))
  (let (
    (caller tx-sender)
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-none (map-get? members caller)) err-already-member)
    (asserts! (>= initial-stake min-stake) err-insufficient-stake)
    (asserts! (or (is-eq role role-producer) (or (is-eq role role-consumer) (is-eq role role-both))) err-invalid-role)
    
    (map-set members caller {
      role: role,
      stake: initial-stake,
      energy-balance: u0,
      energy-produced: u0,
      energy-consumed: u0,
      join-block: stacks-block-height,
      is-active: true
    })
    
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

;; Add stake to member account
(define-public (add-stake (amount uint))
  (let (
    (caller tx-sender)
    (member-data (unwrap! (map-get? members caller) err-not-member))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set members caller (merge member-data {
      stake: (+ (get stake member-data) amount)
    }))
    
    (ok true)
  )
)

;; Record energy production
(define-public (record-production (amount uint))
  (let (
    (caller tx-sender)
    (member-data (unwrap! (map-get? members caller) err-not-member))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (or (is-eq (get role member-data) role-producer) (is-eq (get role member-data) role-both)) err-invalid-role)
    
    (map-set members caller (merge member-data {
      energy-balance: (+ (get energy-balance member-data) amount),
      energy-produced: (+ (get energy-produced member-data) amount)
    }))
    
    (var-set total-energy-produced (+ (var-get total-energy-produced) amount))
    (ok true)
  )
)

;; Record energy consumption
(define-public (record-consumption (amount uint))
  (let (
    (caller tx-sender)
    (member-data (unwrap! (map-get? members caller) err-not-member))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get energy-balance member-data) amount) err-insufficient-balance)
    
    (map-set members caller (merge member-data {
      energy-balance: (- (get energy-balance member-data) amount),
      energy-consumed: (+ (get energy-consumed member-data) amount)
    }))
    
    (var-set total-energy-consumed (+ (var-get total-energy-consumed) amount))
    (ok true)
  )
)

;; Transfer energy between members
(define-public (transfer-energy (recipient principal) (amount uint) (price uint))
  (let (
    (caller tx-sender)
    (sender-data (unwrap! (map-get? members caller) err-not-member))
    (recipient-data (unwrap! (map-get? members recipient) err-not-member))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (is-valid-member recipient) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get energy-balance sender-data) amount) err-insufficient-balance)
    (asserts! (not (is-eq caller recipient)) err-self-trade)
    
    ;; Update sender
    (map-set members caller (merge sender-data {
      energy-balance: (- (get energy-balance sender-data) amount)
    }))
    
    ;; Update recipient
    (map-set members recipient (merge recipient-data {
      energy-balance: (+ (get energy-balance recipient-data) amount)
    }))
    
    ;; Add to grid revenue (small fee)
    (var-set grid-revenue (+ (var-get grid-revenue) (/ (* price amount) u100)))
    
    (ok true)
  )
)

;; Create a sell or buy order
(define-public (create-order (is-sell bool) (amount uint) (price-per-unit uint))
  (let (
    (caller tx-sender)
    (member-data (unwrap! (map-get? members caller) err-not-member))
    (new-order-id (+ (var-get order-count) u1))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-unit u0) err-invalid-price)
    
    ;; If sell order, ensure seller has enough energy
    (if is-sell
      (asserts! (>= (get energy-balance member-data) amount) err-insufficient-balance)
      true
    )
    
    (map-set orders new-order-id {
      creator: caller,
      order-type: is-sell,
      amount: amount,
      price-per-unit: price-per-unit,
      filled: u0,
      is-active: true,
      created-at: stacks-block-height
    })
    
    (var-set order-count new-order-id)
    (ok new-order-id)
  )
)

;; Fill an order (buy from sell order or sell to buy order)
(define-public (fill-order (order-id uint) (fill-amount uint))
  (let (
    (caller tx-sender)
    (order-data (unwrap! (map-get? orders order-id) err-order-not-found))
    (seller (if (get order-type order-data) (get creator order-data) caller))
    (buyer (if (get order-type order-data) caller (get creator order-data)))
    (seller-data (unwrap! (map-get? members seller) err-not-member))
    (buyer-data (unwrap! (map-get? members buyer) err-not-member))
    (remaining (- (get amount order-data) (get filled order-data)))
    (actual-fill (if (<= fill-amount remaining) fill-amount remaining))
    (total-price (* actual-fill (get price-per-unit order-data)))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (get is-active order-data) err-order-not-found)
    (asserts! (not (is-eq caller (get creator order-data))) err-self-trade)
    (asserts! (> actual-fill u0) err-invalid-amount)
    (asserts! (>= (get energy-balance seller-data) actual-fill) err-insufficient-balance)
    
    ;; Transfer energy from seller to buyer
    (map-set members seller (merge seller-data {
      energy-balance: (- (get energy-balance seller-data) actual-fill)
    }))
    
    (map-set members buyer (merge buyer-data {
      energy-balance: (+ (get energy-balance buyer-data) actual-fill)
    }))
    
    ;; Update order
    (let (
      (new-filled (+ (get filled order-data) actual-fill))
    )
      (map-set orders order-id (merge order-data {
        filled: new-filled,
        is-active: (< new-filled (get amount order-data))
      }))
    )
    
    ;; Add trading fee to revenue
    (var-set grid-revenue (+ (var-get grid-revenue) (/ total-price u100)))
    
    (ok actual-fill)
  )
)

;; Cancel an order
(define-public (cancel-order (order-id uint))
  (let (
    (caller tx-sender)
    (order-data (unwrap! (map-get? orders order-id) err-order-not-found))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-eq caller (get creator order-data)) err-owner-only)
    (asserts! (get is-active order-data) err-order-not-found)
    
    (map-set orders order-id (merge order-data {
      is-active: false
    }))
    
    (ok true)
  )
)

;; Create a governance proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (proposal-type uint))
  (let (
    (caller tx-sender)
    (new-proposal-id (+ (var-get proposal-count) u1))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (has-minimum-stake caller) err-insufficient-stake)
    
    (map-set proposals new-proposal-id {
      proposer: caller,
      title: title,
      description: description,
      proposed-at: stacks-block-height,
      expires-at: (+ stacks-block-height voting-period),
      yes-votes: u0,
      no-votes: u0,
      executed: false,
      proposal-type: proposal-type
    })
    
    (var-set proposal-count new-proposal-id)
    (ok new-proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-proposal (proposal-id uint) (vote-yes bool))
  (let (
    (caller tx-sender)
    (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
    (voting-weight (calculate-voting-weight caller))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member caller) err-not-member)
    (asserts! (has-minimum-stake caller) err-insufficient-stake)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) err-already-voted)
    (asserts! (< stacks-block-height (get expires-at proposal-data)) err-proposal-expired)
    (asserts! (not (get executed proposal-data)) err-proposal-active)
    
    ;; Record vote
    (map-set votes { proposal-id: proposal-id, voter: caller } {
      vote: vote-yes,
      weight: voting-weight
    })
    
    ;; Update proposal vote counts
    (if vote-yes
      (map-set proposals proposal-id (merge proposal-data {
        yes-votes: (+ (get yes-votes proposal-data) voting-weight)
      }))
      (map-set proposals proposal-id (merge proposal-data {
        no-votes: (+ (get no-votes proposal-data) voting-weight)
      }))
    )
    
    (ok true)
  )
)

;; Execute a proposal (simplified - in real system would trigger actions)
(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
  )
    (asserts! (check-paused) err-paused)
    (asserts! (>= stacks-block-height (get expires-at proposal-data)) err-proposal-active)
    (asserts! (not (get executed proposal-data)) err-proposal-active)
    (asserts! (> (get yes-votes proposal-data) (get no-votes proposal-data)) err-proposal-not-found)
    
    (map-set proposals proposal-id (merge proposal-data {
      executed: true
    }))
    
    (ok true)
  )
)

;; Distribute revenue to members based on production
(define-public (distribute-revenue (member principal) (share uint))
  (let (
    (caller tx-sender)
    (member-data (unwrap! (map-get? members member) err-not-member))
  )
    (asserts! (is-owner) err-owner-only)
    (asserts! (check-paused) err-paused)
    (asserts! (is-valid-member member) err-not-member)
    (asserts! (<= share (var-get grid-revenue)) err-insufficient-balance)
    
    (map-set members member (merge member-data {
      stake: (+ (get stake member-data) share)
    }))
    
    (var-set grid-revenue (- (var-get grid-revenue) share))
    (ok true)
  )
)

;; Admin: Pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Admin: Resume contract
(define-public (resume-contract)
  (begin
    (asserts! (is-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Admin: Update member status
(define-public (update-member-status (member principal) (is-active bool))
  (let (
    (member-data (unwrap! (map-get? members member) err-not-member))
  )
    (asserts! (is-owner) err-owner-only)
    
    (map-set members member (merge member-data {
      is-active: is-active
    }))
    
    (ok true)
  )
)

;; Record grid statistics for monitoring
(define-public (record-grid-stats (avg-price uint))
  (begin
    (asserts! (is-owner) err-owner-only)
    
    (map-set grid-stats stacks-block-height {
      total-production: (var-get total-energy-produced),
      total-consumption: (var-get total-energy-consumed),
      active-members: (var-get total-members),
      avg-price: avg-price
    })
    
    (ok true)
  )
)

