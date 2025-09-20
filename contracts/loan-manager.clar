;; Pawn Loan Manager Contract
;; NFT Loan Collateral System - Core lending logic and collateral management
;; This contract manages the lifecycle of NFT-backed loans

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-loan-active (err u103))
(define-constant err-loan-expired (err u104))
(define-constant err-insufficient-collateral (err u105))
(define-constant err-payment-failed (err u106))
(define-constant err-liquidation-not-allowed (err u107))
(define-constant err-invalid-loan-terms (err u108))
(define-constant err-nft-not-deposited (err u109))
(define-constant err-loan-not-active (err u110))
(define-constant err-insufficient-payment (err u111))
(define-constant err-grace-period-active (err u112))

;; Loan Status Types
(define-constant status-pending u1)
(define-constant status-active u2)
(define-constant status-repaid u3)
(define-constant status-liquidated u4)
(define-constant status-defaulted u5)
(define-constant status-extended u6)

;; Collateral Types
(define-constant collateral-nft u1)
(define-constant collateral-multi-nft u2)

;; Data Variables
(define-data-var next-loan-id uint u1)
(define-data-var platform-fee-basis-points uint u250) ;; 2.5% platform fee
(define-data-var max-loan-to-value-ratio uint u7500) ;; 75% LTV max
(define-data-var min-loan-amount uint u1000000) ;; 1 STX minimum
(define-data-var max-loan-duration uint u52560000) ;; ~1 year in blocks
(define-data-var grace-period-blocks uint u1440) ;; ~10 days grace period
(define-data-var liquidation-penalty-basis-points uint u500) ;; 5% liquidation penalty

;; Loan Records
(define-map loans
  { loan-id: uint }
  {
    borrower: principal,
    lender: principal,
    nft-contract: principal,
    nft-id: uint,
    loan-amount: uint,
    interest-rate-basis-points: uint,
    loan-duration-blocks: uint,
    collateral-value: uint,
    status: uint,
    created-at: uint,
    funded-at: (optional uint),
    due-date: (optional uint),
    repaid-at: (optional uint),
    liquidated-at: (optional uint),
    total-interest: uint,
    payments-made: uint,
    grace-period-end: (optional uint)
  }
)

;; Loan Payments History
(define-map loan-payments
  { loan-id: uint, payment-id: uint }
  {
    payment-amount: uint,
    interest-portion: uint,
    principal-portion: uint,
    payment-date: uint,
    remaining-balance: uint
  }
)

;; NFT Collateral Escrow
(define-map collateral-escrow
  { loan-id: uint }
  {
    nft-contract: principal,
    nft-id: uint,
    deposited-at: uint,
    appraised-value: uint,
    is-deposited: bool,
    release-authorized: bool
  }
)

;; Borrower Profile
(define-map borrower-profiles
  { borrower: principal }
  {
    total-loans: uint,
    active-loans: uint,
    total-borrowed: uint,
    total-repaid: uint,
    default-count: uint,
    credit-score: uint,
    last-activity: uint
  }
)

;; Lender Profile
(define-map lender-profiles
  { lender: principal }
  {
    total-loans-funded: uint,
    total-amount-lent: uint,
    total-interest-earned: uint,
    active-loans: uint,
    default-losses: uint,
    yield-rate: uint
  }
)

;; Loan Extensions
(define-map loan-extensions
  { loan-id: uint, extension-id: uint }
  {
    extended-duration: uint,
    extension-fee: uint,
    new-due-date: uint,
    extended-at: uint,
    approved-by: principal
  }
)

;; Counter Variables
(define-data-var next-payment-id uint u1)
(define-data-var next-extension-id uint u1)

;; Read-only Functions

;; Get loan details
(define-read-only (get-loan (loan-id uint))
  (map-get? loans { loan-id: loan-id })
)

;; Get loan payment history
(define-read-only (get-loan-payment (loan-id uint) (payment-id uint))
  (map-get? loan-payments { loan-id: loan-id, payment-id: payment-id })
)

;; Get collateral escrow status
(define-read-only (get-collateral-escrow (loan-id uint))
  (map-get? collateral-escrow { loan-id: loan-id })
)

;; Get borrower profile
(define-read-only (get-borrower-profile (borrower principal))
  (map-get? borrower-profiles { borrower: borrower })
)

;; Get lender profile
(define-read-only (get-lender-profile (lender principal))
  (map-get? lender-profiles { lender: lender })
)

;; Get current loan ID
(define-read-only (get-current-loan-id)
  (var-get next-loan-id)
)

;; Calculate total loan cost
(define-read-only (calculate-loan-cost (principal-amount uint) (interest-rate-basis-points uint) (duration-blocks uint))
  (let (
    (interest-amount (/ (* (* principal-amount interest-rate-basis-points) duration-blocks) (* u10000 u52560000)))
    (platform-fee (/ (* principal-amount (var-get platform-fee-basis-points)) u10000))
  )
    {
      principal: principal-amount,
      interest: interest-amount,
      platform-fee: platform-fee,
      total: (+ principal-amount interest-amount platform-fee)
    }
  )
)

;; Check if loan is eligible for liquidation
(define-read-only (is-liquidation-eligible (loan-id uint))
  (match (get-loan loan-id)
    loan-info
      (let (
        (current-block burn-block-height)
        (due-date (unwrap-panic (get due-date loan-info)))
        (grace-end (get grace-period-end loan-info))
      )
        (and
          (is-eq (get status loan-info) status-active)
          (> current-block due-date)
          (match grace-end
            grace-block (> current-block grace-block)
            true
          )
        )
      )
    false
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    next-loan-id: (var-get next-loan-id),
    platform-fee-bps: (var-get platform-fee-basis-points),
    max-ltv-ratio: (var-get max-loan-to-value-ratio),
    min-loan-amount: (var-get min-loan-amount),
    max-loan-duration: (var-get max-loan-duration),
    grace-period: (var-get grace-period-blocks),
    liquidation-penalty-bps: (var-get liquidation-penalty-basis-points)
  }
)

;; Private Functions

;; Calculate interest accrued
(define-private (calculate-interest-accrued (principal uint) (rate-bps uint) (blocks-elapsed uint))
  (/ (* (* principal rate-bps) blocks-elapsed) (* u10000 u52560000))
)

;; Update borrower profile
(define-private (update-borrower-profile (borrower principal) (loan-amount uint) (is-new-loan bool))
  (let (
    (current-profile (default-to 
      {
        total-loans: u0,
        active-loans: u0,
        total-borrowed: u0,
        total-repaid: u0,
        default-count: u0,
        credit-score: u750, ;; Starting credit score
        last-activity: burn-block-height
      }
      (get-borrower-profile borrower)
    ))
  )
    (map-set borrower-profiles
      { borrower: borrower }
      (merge current-profile {
        total-loans: (+ (get total-loans current-profile) (if is-new-loan u1 u0)),
        active-loans: (+ (get active-loans current-profile) (if is-new-loan u1 u0)),
        total-borrowed: (+ (get total-borrowed current-profile) loan-amount),
        last-activity: burn-block-height
      })
    )
  )
)

;; Update lender profile
(define-private (update-lender-profile (lender principal) (loan-amount uint) (is-funding bool))
  (let (
    (current-profile (default-to
      {
        total-loans-funded: u0,
        total-amount-lent: u0,
        total-interest-earned: u0,
        active-loans: u0,
        default-losses: u0,
        yield-rate: u0
      }
      (get-lender-profile lender)
    ))
  )
    (map-set lender-profiles
      { lender: lender }
      (merge current-profile {
        total-loans-funded: (+ (get total-loans-funded current-profile) (if is-funding u1 u0)),
        total-amount-lent: (+ (get total-amount-lent current-profile) loan-amount),
        active-loans: (+ (get active-loans current-profile) (if is-funding u1 u0))
      })
    )
  )
)

;; Validate loan terms
(define-private (validate-loan-terms (loan-amount uint) (duration-blocks uint) (collateral-value uint))
  (let (
    (ltv-ratio (/ (* loan-amount u10000) collateral-value))
  )
    (and
      (>= loan-amount (var-get min-loan-amount))
      (<= duration-blocks (var-get max-loan-duration))
      (<= ltv-ratio (var-get max-loan-to-value-ratio))
      (> collateral-value u0)
    )
  )
)

;; Public Functions

;; Create loan request
(define-public (create-loan-request
    (nft-contract principal)
    (nft-id uint)
    (loan-amount uint)
    (interest-rate-basis-points uint)
    (loan-duration-blocks uint)
    (collateral-value uint)
  )
  (let (
    (loan-id (var-get next-loan-id))
    (borrower tx-sender)
  )
    ;; Validate loan terms
    (asserts! (validate-loan-terms loan-amount loan-duration-blocks collateral-value) err-invalid-loan-terms)
    
    ;; Create loan record
    (map-set loans
      { loan-id: loan-id }
      {
        borrower: borrower,
        lender: contract-owner, ;; Placeholder until funded
        nft-contract: nft-contract,
        nft-id: nft-id,
        loan-amount: loan-amount,
        interest-rate-basis-points: interest-rate-basis-points,
        loan-duration-blocks: loan-duration-blocks,
        collateral-value: collateral-value,
        status: status-pending,
        created-at: burn-block-height,
        funded-at: none,
        due-date: none,
        repaid-at: none,
        liquidated-at: none,
        total-interest: (/ (* (* loan-amount interest-rate-basis-points) loan-duration-blocks) (* u10000 u52560000)),
        payments-made: u0,
        grace-period-end: none
      }
    )
    
    ;; Initialize collateral escrow
    (map-set collateral-escrow
      { loan-id: loan-id }
      {
        nft-contract: nft-contract,
        nft-id: nft-id,
        deposited-at: u0,
        appraised-value: collateral-value,
        is-deposited: false,
        release-authorized: false
      }
    )
    
    ;; Update borrower profile
    (update-borrower-profile borrower loan-amount true)
    
    ;; Increment loan ID
    (var-set next-loan-id (+ loan-id u1))
    
    (ok loan-id)
  )
)

;; Fund loan (lender provides funds)
(define-public (fund-loan (loan-id uint))
  (let (
    (loan-info (unwrap! (get-loan loan-id) err-not-found))
    (lender tx-sender)
    (loan-amount (get loan-amount loan-info))
    (borrower (get borrower loan-info))
    (due-date (+ burn-block-height (get loan-duration-blocks loan-info)))
    (grace-end (+ due-date (var-get grace-period-blocks)))
  )
    ;; Validate loan is pending
    (asserts! (is-eq (get status loan-info) status-pending) err-loan-active)
    
    ;; Check collateral is deposited
    (let (
      (escrow-info (unwrap! (get-collateral-escrow loan-id) err-not-found))
    )
      (asserts! (get is-deposited escrow-info) err-nft-not-deposited)
    )
    
    ;; Transfer loan amount to borrower
    (try! (stx-transfer? loan-amount lender borrower))
    
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan-info {
        lender: lender,
        status: status-active,
        funded-at: (some burn-block-height),
        due-date: (some due-date),
        grace-period-end: (some grace-end)
      })
    )
    
    ;; Update lender profile
    (update-lender-profile lender loan-amount true)
    
    (ok true)
  )
)

;; Deposit NFT collateral
(define-public (deposit-collateral (loan-id uint))
  (let (
    (loan-info (unwrap! (get-loan loan-id) err-not-found))
    (escrow-info (unwrap! (get-collateral-escrow loan-id) err-not-found))
  )
    ;; Validate caller is borrower
    (asserts! (is-eq tx-sender (get borrower loan-info)) err-unauthorized)
    
    ;; Validate loan is pending
    (asserts! (is-eq (get status loan-info) status-pending) err-loan-active)
    
    ;; Update escrow record (NFT transfer would happen in real implementation)
    (map-set collateral-escrow
      { loan-id: loan-id }
      (merge escrow-info {
        deposited-at: burn-block-height,
        is-deposited: true
      })
    )
    
    (ok true)
  )
)

;; Make loan payment
(define-public (make-payment (loan-id uint) (payment-amount uint))
  (let (
    (loan-info (unwrap! (get-loan loan-id) err-not-found))
    (borrower (get borrower loan-info))
    (lender (get lender loan-info))
    (payment-id (var-get next-payment-id))
  )
    ;; Validate loan is active
    (asserts! (is-eq (get status loan-info) status-active) err-loan-not-active)
    
    ;; Validate caller is borrower
    (asserts! (is-eq tx-sender borrower) err-unauthorized)
    
    ;; Validate payment amount
    (asserts! (> payment-amount u0) err-insufficient-payment)
    
    ;; Calculate interest and principal portions
    (let (
      (blocks-since-funding (- burn-block-height (unwrap-panic (get funded-at loan-info))))
      (accrued-interest (calculate-interest-accrued 
        (get loan-amount loan-info)
        (get interest-rate-basis-points loan-info)
        blocks-since-funding
      ))
      (interest-portion (if (<= payment-amount accrued-interest) payment-amount accrued-interest))
      (principal-portion (- payment-amount interest-portion))
      (remaining-balance (- (+ (get loan-amount loan-info) (get total-interest loan-info)) 
                           (+ (get payments-made loan-info) payment-amount)))
    )
      ;; Transfer payment to lender
      (try! (stx-transfer? payment-amount borrower lender))
      
      ;; Record payment
      (map-set loan-payments
        { loan-id: loan-id, payment-id: payment-id }
        {
          payment-amount: payment-amount,
          interest-portion: interest-portion,
          principal-portion: principal-portion,
          payment-date: burn-block-height,
          remaining-balance: remaining-balance
        }
      )
      
      ;; Update loan record
      (map-set loans
        { loan-id: loan-id }
        (merge loan-info {
          payments-made: (+ (get payments-made loan-info) payment-amount),
          status: (if (<= remaining-balance u0) status-repaid status-active),
          repaid-at: (if (<= remaining-balance u0) (some burn-block-height) none)
        })
      )
      
      ;; Increment payment ID
      (var-set next-payment-id (+ payment-id u1))
      
      ;; If loan is fully repaid, authorize collateral release
      (if (<= remaining-balance u0)
        (map-set collateral-escrow
          { loan-id: loan-id }
          (merge (unwrap-panic (get-collateral-escrow loan-id)) {
            release-authorized: true
          })
        )
        true
      )
      
      (ok remaining-balance)
    )
  )
)

;; Release collateral (after loan repayment)
(define-public (release-collateral (loan-id uint))
  (let (
    (loan-info (unwrap! (get-loan loan-id) err-not-found))
    (escrow-info (unwrap! (get-collateral-escrow loan-id) err-not-found))
  )
    ;; Validate loan is repaid
    (asserts! (is-eq (get status loan-info) status-repaid) err-loan-active)
    
    ;; Validate caller is borrower
    (asserts! (is-eq tx-sender (get borrower loan-info)) err-unauthorized)
    
    ;; Validate release is authorized
    (asserts! (get release-authorized escrow-info) err-unauthorized)
    
    ;; Mark collateral as released (NFT transfer would happen in real implementation)
    (map-set collateral-escrow
      { loan-id: loan-id }
      (merge escrow-info {
        is-deposited: false,
        release-authorized: false
      })
    )
    
    (ok true)
  )
)

;; Liquidate loan (when loan is in default)
(define-public (liquidate-loan (loan-id uint))
  (let (
    (loan-info (unwrap! (get-loan loan-id) err-not-found))
    (lender (get lender loan-info))
  )
    ;; Validate caller is lender
    (asserts! (is-eq tx-sender lender) err-unauthorized)
    
    ;; Validate loan is eligible for liquidation
    (asserts! (is-liquidation-eligible loan-id) err-liquidation-not-allowed)
    
    ;; Update loan status
    (map-set loans
      { loan-id: loan-id }
      (merge loan-info {
        status: status-liquidated,
        liquidated-at: (some burn-block-height)
      })
    )
    
    ;; Transfer collateral ownership to lender (simplified)
    (map-set collateral-escrow
      { loan-id: loan-id }
      (merge (unwrap-panic (get-collateral-escrow loan-id)) {
        release-authorized: true,
        is-deposited: false
      })
    )
    
    (ok true)
  )
)

;; Administrative Functions

;; Set platform fee (owner only)
(define-public (set-platform-fee (new-fee-bps uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee-bps u1000) err-invalid-loan-terms) ;; Max 10%
    (var-set platform-fee-basis-points new-fee-bps)
    (ok true)
  )
)

;; Set maximum LTV ratio (owner only)
(define-public (set-max-ltv-ratio (new-ltv-bps uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-ltv-bps u9000) err-invalid-loan-terms) ;; Max 90%
    (var-set max-loan-to-value-ratio new-ltv-bps)
    (ok true)
  )
)

