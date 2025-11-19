(define-constant CONTRACT_OWNER tx-sender)
(define-constant MAX_INTEREST_RATE u10000)
(define-constant MIN_INTEREST_RATE u100)
(define-constant OPTIMAL_UTILIZATION u8000)
(define-constant LIQUIDATION_THRESHOLD u8500)
(define-constant COLLATERAL_RATIO u15000)

(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_BALANCE (err u101))
(define-constant ERR_LOAN_NOT_FOUND (err u102))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u103))
(define-constant ERR_LIQUIDATION_NOT_ALLOWED (err u104))
(define-constant ERR_POOL_NOT_FOUND (err u105))
(define-constant ERR_INVALID_AMOUNT (err u106))
(define-constant ERR_FLASH_LOAN_NOT_REPAID (err u107))
(define-constant ERR_FLASH_LOAN_FEE_NOT_PAID (err u108))
(define-constant ERR_PROTOCOL_PAUSED (err u9999))
(define-constant ERR_ALREADY_PAUSED (err u10000))
(define-constant ERR_NOT_PAUSED (err u10001))

(define-data-var total-pools uint u0)
(define-data-var protocol-fee-rate uint u250)
(define-data-var flash-loan-fee-rate uint u50)
(define-data-var active-flash-loans uint u0)
(define-map arbitrage-rewards principal uint)
(define-data-var arbitrage-reward-percentage uint u100)

(define-map pools
  { pool-id: uint }
  {
    asset: principal,
    total-supplied: uint,
    total-borrowed: uint,
    interest-rate: uint,
    last-update: uint,
    reserve-factor: uint
  }
)

(define-map user-supplies
  { user: principal, pool-id: uint }
  { amount: uint, last-update: uint }
)

(define-map user-borrows
  { user: principal, pool-id: uint }
  { amount: uint, last-update: uint }
)

(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    pool-id: uint,
    amount: uint,
    collateral-amount: uint,
    collateral-pool: uint,
    created-at: uint,
    last-update: uint
  }
)

(define-data-var next-loan-id uint u1)
(define-data-var protocol-paused bool false)
(define-data-var pause-timestamp uint u0)
(define-data-var pause-reason (optional (string-utf8 100)) none)

(define-map flash-loan-state
  { user: principal, nonce: uint }
  {
    pool-id: uint,
    amount: uint,
    fee: uint,
    repaid: bool
  }
)

(define-read-only (calculate-interest-rate (pool-id uint))
  (match (map-get? pools { pool-id: pool-id })
    pool-data
    (let
      (
        (utilization-rate (if (> (get total-supplied pool-data) u0)
                            (/ (* (get total-borrowed pool-data) u10000) (get total-supplied pool-data))
                            u0))
      )
      (if (< utilization-rate OPTIMAL_UTILIZATION)
        (+ MIN_INTEREST_RATE (/ (* utilization-rate (- u2000 MIN_INTEREST_RATE)) OPTIMAL_UTILIZATION))
        (+ u2000 (/ (* (- utilization-rate OPTIMAL_UTILIZATION) (- MAX_INTEREST_RATE u2000)) (- u10000 OPTIMAL_UTILIZATION)))
      )
    )
    u0
  )
)

(define-read-only (get-pool (pool-id uint))
  (map-get? pools { pool-id: pool-id })
)

(define-read-only (get-user-supply (user principal) (pool-id uint))
  (map-get? user-supplies { user: user, pool-id: pool-id })
)

(define-read-only (get-user-borrow (user principal) (pool-id uint))
  (map-get? user-borrows { user: user, pool-id: pool-id })
)

(define-read-only (get-loan (loan-id uint))
  (map-get? loans { loan-id: loan-id })
)

(define-read-only (calculate-health-factor (loan-id uint))
  (match (map-get? loans { loan-id: loan-id })
    loan-data
    (let
      (
        (collateral-value (* (get collateral-amount loan-data) u10000))
        (debt-value (* (get amount loan-data) COLLATERAL_RATIO))
      )
      (if (> debt-value u0)
        (/ collateral-value debt-value)
        u10000
      )
    )
    u0
  )
)

(define-public (create-pool (asset principal) (reserve-factor uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (let
      (
        (pool-id (+ (var-get total-pools) u1))
      )
      (map-set pools
        { pool-id: pool-id }
        {
          asset: asset,
          total-supplied: u0,
          total-borrowed: u0,
          interest-rate: MIN_INTEREST_RATE,
          last-update: stacks-block-height,
          reserve-factor: reserve-factor
        }
      )
      (var-set total-pools pool-id)
      (ok pool-id)
    )
  )
)

(define-public (supply (pool-id uint) (amount uint))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR_PROTOCOL_PAUSED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (match (map-get? pools { pool-id: pool-id })
      pool-data
      (let
        (
          (current-supply (default-to { amount: u0, last-update: stacks-block-height } 
                                     (map-get? user-supplies { user: tx-sender, pool-id: pool-id })))
          (new-total-supplied (+ (get total-supplied pool-data) amount))
          (new-user-amount (+ (get amount current-supply) amount))
        )
        (map-set pools
          { pool-id: pool-id }
          (merge pool-data { 
            total-supplied: new-total-supplied,
            interest-rate: (calculate-interest-rate pool-id),
            last-update: stacks-block-height
          })
        )
        (map-set user-supplies
          { user: tx-sender, pool-id: pool-id }
          { amount: new-user-amount, last-update: stacks-block-height }
        )
        (ok true)
      )
      ERR_POOL_NOT_FOUND
    )
  )
)

(define-public (withdraw (pool-id uint) (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (match (map-get? user-supplies { user: tx-sender, pool-id: pool-id })
      user-supply
      (begin
        (asserts! (>= (get amount user-supply) amount) ERR_INSUFFICIENT_BALANCE)
        (match (map-get? pools { pool-id: pool-id })
          pool-data
          (let
            (
              (new-user-amount (- (get amount user-supply) amount))
              (new-total-supplied (- (get total-supplied pool-data) amount))
            )
            (map-set pools
              { pool-id: pool-id }
              (merge pool-data { 
                total-supplied: new-total-supplied,
                interest-rate: (calculate-interest-rate pool-id),
                last-update: stacks-block-height
              })
            )
            (if (> new-user-amount u0)
              (map-set user-supplies
                { user: tx-sender, pool-id: pool-id }
                { amount: new-user-amount, last-update: stacks-block-height }
              )
              (map-delete user-supplies { user: tx-sender, pool-id: pool-id })
            )
            (ok true)
          )
          ERR_POOL_NOT_FOUND
        )
      )
      ERR_INSUFFICIENT_BALANCE
    )
  )
)

(define-public (borrow (pool-id uint) (amount uint) (collateral-pool uint) (collateral-amount uint))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR_PROTOCOL_PAUSED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> collateral-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= (* collateral-amount u10000) (* amount COLLATERAL_RATIO)) ERR_INSUFFICIENT_COLLATERAL)
    (match (map-get? pools { pool-id: pool-id })
      pool-data
      (let
        (
          (available-liquidity (- (get total-supplied pool-data) (get total-borrowed pool-data)))
          (current-borrow (default-to { amount: u0, last-update: stacks-block-height }
                                     (map-get? user-borrows { user: tx-sender, pool-id: pool-id })))
          (new-total-borrowed (+ (get total-borrowed pool-data) amount))
          (new-user-borrow (+ (get amount current-borrow) amount))
          (loan-id (var-get next-loan-id))
        )
        (asserts! (>= available-liquidity amount) ERR_INSUFFICIENT_BALANCE)
        (map-set pools
          { pool-id: pool-id }
          (merge pool-data { 
            total-borrowed: new-total-borrowed,
            interest-rate: (calculate-interest-rate pool-id),
            last-update: stacks-block-height
          })
        )
        (map-set user-borrows
          { user: tx-sender, pool-id: pool-id }
          { amount: new-user-borrow, last-update: stacks-block-height }
        )
        (map-set loans
          { loan-id: loan-id }
          {
            borrower: tx-sender,
            pool-id: pool-id,
            amount: amount,
            collateral-amount: collateral-amount,
            collateral-pool: collateral-pool,
            created-at: stacks-block-height,
            last-update: stacks-block-height
          }
        )
        (var-set next-loan-id (+ loan-id u1))
        (ok loan-id)
      )
      ERR_POOL_NOT_FOUND
    )
  )
)

(define-public (repay (loan-id uint) (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (match (map-get? loans { loan-id: loan-id })
      loan-data
      (begin
        (asserts! (is-eq (get borrower loan-data) tx-sender) ERR_NOT_AUTHORIZED)
        (let
          (
            (repay-amount (if (<= amount (get amount loan-data)) amount (get amount loan-data)))
            (new-loan-amount (- (get amount loan-data) repay-amount))
          )
          (match (map-get? pools { pool-id: (get pool-id loan-data) })
            pool-data
            (let
              (
                (new-total-borrowed (- (get total-borrowed pool-data) repay-amount))
                (current-borrow (unwrap-panic (map-get? user-borrows { user: tx-sender, pool-id: (get pool-id loan-data) })))
                (new-user-borrow (- (get amount current-borrow) repay-amount))
              )
              (map-set pools
                { pool-id: (get pool-id loan-data) }
                (merge pool-data { 
                  total-borrowed: new-total-borrowed,
                  interest-rate: (calculate-interest-rate (get pool-id loan-data)),
                  last-update: stacks-block-height
                })
              )
              (if (> new-user-borrow u0)
                (map-set user-borrows
                  { user: tx-sender, pool-id: (get pool-id loan-data) }
                  { amount: new-user-borrow, last-update: stacks-block-height }
                )
                (map-delete user-borrows { user: tx-sender, pool-id: (get pool-id loan-data) })
              )
              (if (> new-loan-amount u0)
                (map-set loans
                  { loan-id: loan-id }
                  (merge loan-data { 
                    amount: new-loan-amount,
                    last-update: stacks-block-height
                  })
                )
                (map-delete loans { loan-id: loan-id })
              )
              (ok repay-amount)
            )
            ERR_POOL_NOT_FOUND
          )
        )
      )
      ERR_LOAN_NOT_FOUND
    )
  )
)

(define-public (liquidate (loan-id uint))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR_PROTOCOL_PAUSED)
    (match (map-get? loans { loan-id: loan-id })
      loan-data
      (let
        (
          (health-factor (calculate-health-factor loan-id))
        )
        (asserts! (< health-factor LIQUIDATION_THRESHOLD) ERR_LIQUIDATION_NOT_ALLOWED)
        (match (map-get? pools { pool-id: (get pool-id loan-data) })
          pool-data
          (let
            (
              (liquidation-amount (get amount loan-data))
              (collateral-reward (get collateral-amount loan-data))
              (new-total-borrowed (- (get total-borrowed pool-data) liquidation-amount))
              (borrower (get borrower loan-data))
            )
            (match (map-get? user-borrows { user: borrower, pool-id: (get pool-id loan-data) })
              user-borrow
              (let
                (
                  (new-user-borrow (- (get amount user-borrow) liquidation-amount))
                )
                (map-set pools
                  { pool-id: (get pool-id loan-data) }
                  (merge pool-data { 
                    total-borrowed: new-total-borrowed,
                    interest-rate: (calculate-interest-rate (get pool-id loan-data)),
                    last-update: stacks-block-height
                  })
                )
                (if (> new-user-borrow u0)
                  (map-set user-borrows
                    { user: borrower, pool-id: (get pool-id loan-data) }
                    { amount: new-user-borrow, last-update: stacks-block-height }
                  )
                  (map-delete user-borrows { user: borrower, pool-id: (get pool-id loan-data) })
                )
                (map-delete loans { loan-id: loan-id })
                (ok collateral-reward)
              )
              ERR_LOAN_NOT_FOUND
            )
          )
          ERR_POOL_NOT_FOUND
        )
      )
      ERR_LOAN_NOT_FOUND
    )
  )
)

(define-public (update-protocol-fee (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set protocol-fee-rate new-fee-rate)
    (ok true)
  )
)

(define-read-only (get-protocol-fee-rate)
  (var-get protocol-fee-rate)
)

(define-read-only (get-total-pools)
  (var-get total-pools)
)

(define-read-only (calculate-flash-loan-fee (amount uint))
  (/ (* amount (var-get flash-loan-fee-rate)) u10000)
)

(define-read-only (get-flash-loan-fee-rate)
  (var-get flash-loan-fee-rate)
)

(define-public (flash-loan (pool-id uint) (amount uint))
  (begin
    (asserts! (not (var-get protocol-paused)) ERR_PROTOCOL_PAUSED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (match (map-get? pools { pool-id: pool-id })
      pool-data
      (let
        (
          (available-liquidity (- (get total-supplied pool-data) (get total-borrowed pool-data)))
          (flash-fee (calculate-flash-loan-fee amount))
          (nonce stacks-block-height)
        )
        (asserts! (>= available-liquidity amount) ERR_INSUFFICIENT_BALANCE)
        (map-set flash-loan-state
          { user: tx-sender, nonce: nonce }
          {
            pool-id: pool-id,
            amount: amount,
            fee: flash-fee,
            repaid: false
          }
        )
        (var-set active-flash-loans (+ (var-get active-flash-loans) u1))
        (ok { amount: amount, fee: flash-fee, nonce: nonce })
      )
      ERR_POOL_NOT_FOUND
    )
  )
)

(define-public (repay-flash-loan (nonce uint) (amount uint))
  (begin
    (match (map-get? flash-loan-state { user: tx-sender, nonce: nonce })
      flash-state
      (let
        (
          (expected-repayment (+ (get amount flash-state) (get fee flash-state)))
        )
        (asserts! (>= amount expected-repayment) ERR_FLASH_LOAN_FEE_NOT_PAID)
        (asserts! (is-eq (get repaid flash-state) false) ERR_FLASH_LOAN_NOT_REPAID)
        (match (map-get? pools { pool-id: (get pool-id flash-state) })
          pool-data
          (let
            (
              (protocol-fee (/ (* (get fee flash-state) (var-get protocol-fee-rate)) u10000))
              (supplier-fee (- (get fee flash-state) protocol-fee))
              (new-total-supplied (+ (get total-supplied pool-data) supplier-fee))
            )
            (map-set pools
              { pool-id: (get pool-id flash-state) }
              (merge pool-data {
                total-supplied: new-total-supplied,
                last-update: stacks-block-height
              })
            )
            (map-set flash-loan-state
              { user: tx-sender, nonce: nonce }
              (merge flash-state { repaid: true })
            )
            (var-set active-flash-loans (- (var-get active-flash-loans) u1))
            (ok true)
          )
          ERR_POOL_NOT_FOUND
        )
      )
      ERR_FLASH_LOAN_NOT_REPAID
    )
  )
)

(define-public (update-flash-loan-fee (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set flash-loan-fee-rate new-fee-rate)
    (ok true)
  )
)

(define-read-only (get-flash-loan-state (user principal) (nonce uint))
  (map-get? flash-loan-state { user: user, nonce: nonce })
)

(define-read-only (get-active-flash-loans)
  (var-get active-flash-loans)
)

(define-read-only (get-arbitrage-opportunity (pool-a-id uint) (pool-b-id uint))
  (match (map-get? pools { pool-id: pool-a-id })
    pool-a
    (match (map-get? pools { pool-id: pool-b-id })
      pool-b
      (let
        (
          (rate-a (get interest-rate pool-a))
          (rate-b (get interest-rate pool-b))
          (rate-diff (if (> rate-a rate-b) (- rate-a rate-b) (- rate-b rate-a)))
          (higher-rate-pool (if (> rate-a rate-b) pool-a-id pool-b-id))
          (lower-rate-pool (if (> rate-a rate-b) pool-b-id pool-a-id))
        )
        (ok {
          rate-differential: rate-diff,
          higher-rate-pool: higher-rate-pool,
          lower-rate-pool: lower-rate-pool
        })
      )
      (err u105)
    )
    (err u105)
  )
)

(define-public (execute-arbitrage (pool-a-id uint) (pool-b-id uint) (amount uint))
  (begin
    (asserts! (> amount u0) (err u106))
    (match (get-arbitrage-opportunity pool-a-id pool-b-id)
      opportunity
      (let
        (
          (rate-diff (get rate-differential opportunity))
          (current-rewards (default-to u0 (map-get? arbitrage-rewards tx-sender)))
          (profit-amount (/ (* amount rate-diff) u10000))
          (reward-amount (/ (* profit-amount (var-get arbitrage-reward-percentage)) u10000))
          (new-total-rewards (+ current-rewards reward-amount))
        )
        (asserts! (> rate-diff u50) (err u601))
        (map-set arbitrage-rewards tx-sender new-total-rewards)
        (ok {
          profit: profit-amount,
          reward: reward-amount,
          total-rewards: new-total-rewards
        })
      )
      err-val
      (err u602)
    )
  )
)

(define-public (set-arbitrage-reward-percentage (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-percentage u1000) (err u603))
    (var-set arbitrage-reward-percentage new-percentage)
    (ok new-percentage)
  )
)

(define-read-only (get-user-arbitrage-rewards (user principal))
  (ok (default-to u0 (map-get? arbitrage-rewards user)))
)

(define-read-only (get-arbitrage-reward-percentage)
  (var-get arbitrage-reward-percentage)
)

(define-read-only (is-protocol-paused)
  (var-get protocol-paused)
)

(define-read-only (get-pause-details)
  {
    paused: (var-get protocol-paused),
    timestamp: (var-get pause-timestamp),
    reason: (var-get pause-reason)
  }
)

(define-public (emergency-pause (reason (optional (string-utf8 100))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (not (var-get protocol-paused)) ERR_ALREADY_PAUSED)
    (var-set protocol-paused true)
    (var-set pause-timestamp stacks-block-height)
    (var-set pause-reason reason)
    (ok true)
  )
)

(define-public (unpause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (var-get protocol-paused) ERR_NOT_PAUSED)
    (var-set protocol-paused false)
    (var-set pause-reason none)
    (ok true)
  )
)
