;; Pawn Appraisal Oracle Contract
;; NFT Loan Collateral System - NFT valuation and price feed management
;; This contract manages NFT appraisals and price feeds for lending decisions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-price (err u203))
(define-constant err-stale-price (err u204))
(define-constant err-oracle-not-active (err u205))
(define-constant err-insufficient-oracles (err u206))
(define-constant err-price-deviation-too-high (err u207))
(define-constant err-collection-not-supported (err u208))
(define-constant err-invalid-appraisal-request (err u209))

;; Oracle Status Types
(define-constant oracle-active u1)
(define-constant oracle-inactive u2)
(define-constant oracle-suspended u3)

;; Appraisal Methods
(define-constant method-floor-price u1)
(define-constant method-recent-sales u2)
(define-constant method-trait-analysis u3)
(define-constant method-ml-prediction u4)
(define-constant method-composite u5)

;; Data Variables
(define-data-var next-oracle-id uint u1)
(define-data-var next-appraisal-id uint u1)
(define-data-var min-oracle-count uint u3)
(define-data-var max-price-staleness uint u8640) ;; ~60 days in blocks
(define-data-var max-price-deviation-bps uint u2000) ;; 20% max deviation
(define-data-var oracle-reward-amount uint u100000) ;; 0.1 STX reward per update

;; Oracle Operators Registry
(define-map oracle-operators
  { oracle-id: uint }
  {
    operator-address: principal,
    name: (string-ascii 100),
    reputation-score: uint,
    total-updates: uint,
    accurate-updates: uint,
    last-update: uint,
    status: uint,
    stake-amount: uint,
    rewards-earned: uint,
    specialization: (string-ascii 50)
  }
)

;; NFT Collection Registry
(define-map nft-collections
  { collection-contract: principal }
  {
    collection-name: (string-ascii 100),
    floor-price: uint,
    total-volume: uint,
    total-sales: uint,
    average-price: uint,
    last-price-update: uint,
    volatility-score: uint,
    is-supported: bool,
    verification-level: uint
  }
)

;; NFT Price History
(define-map nft-price-history
  { collection-contract: principal, nft-id: uint, timestamp: uint }
  {
    sale-price: uint,
    appraisal-price: uint,
    method-used: uint,
    oracle-id: uint,
    confidence-score: uint,
    market-conditions: uint
  }
)

;; NFT Appraisal Requests
(define-map appraisal-requests
  { appraisal-id: uint }
  {
    requester: principal,
    nft-contract: principal,
    nft-id: uint,
    requested-at: uint,
    purpose: (string-ascii 50),
    urgency-level: uint,
    completed-at: (optional uint),
    final-appraisal: (optional uint),
    method-used: (optional uint),
    confidence-score: (optional uint)
  }
)

;; Oracle Price Submissions
(define-map price-submissions
  { appraisal-id: uint, oracle-id: uint }
  {
    submitted-price: uint,
    confidence-level: uint,
    methodology: uint,
    supporting-data: (string-ascii 500),
    submitted-at: uint,
    is-outlier: bool,
    weight: uint
  }
)

;; NFT Trait Analysis
(define-map nft-traits
  { collection-contract: principal, nft-id: uint }
  {
    rarity-score: uint,
    trait-count: uint,
    unique-traits: uint,
    trait-rarity-multiplier: uint,
    last-analyzed: uint,
    analysis-version: uint
  }
)

;; Market Conditions Tracking
(define-map market-conditions
  { timestamp: uint }
  {
    overall-sentiment: uint,
    trading-volume: uint,
    price-volatility: uint,
    liquidity-score: uint,
    macro-factors: uint
  }
)

;; Read-only Functions

;; Get oracle operator details
(define-read-only (get-oracle-operator (oracle-id uint))
  (map-get? oracle-operators { oracle-id: oracle-id })
)

;; Get NFT collection info
(define-read-only (get-nft-collection (collection-contract principal))
  (map-get? nft-collections { collection-contract: collection-contract })
)

;; Get NFT price history
(define-read-only (get-nft-price-history (collection-contract principal) (nft-id uint) (timestamp uint))
  (map-get? nft-price-history { collection-contract: collection-contract, nft-id: nft-id, timestamp: timestamp })
)

;; Get appraisal request
(define-read-only (get-appraisal-request (appraisal-id uint))
  (map-get? appraisal-requests { appraisal-id: appraisal-id })
)

;; Get price submission
(define-read-only (get-price-submission (appraisal-id uint) (oracle-id uint))
  (map-get? price-submissions { appraisal-id: appraisal-id, oracle-id: oracle-id })
)

;; Get NFT trait analysis
(define-read-only (get-nft-traits (collection-contract principal) (nft-id uint))
  (map-get? nft-traits { collection-contract: collection-contract, nft-id: nft-id })
)

;; Get current market conditions
(define-read-only (get-market-conditions (timestamp uint))
  (map-get? market-conditions { timestamp: timestamp })
)

;; Get oracle statistics
(define-read-only (get-oracle-stats)
  {
    next-oracle-id: (var-get next-oracle-id),
    next-appraisal-id: (var-get next-appraisal-id),
    min-oracle-count: (var-get min-oracle-count),
    max-staleness: (var-get max-price-staleness),
    max-deviation-bps: (var-get max-price-deviation-bps),
    oracle-reward: (var-get oracle-reward-amount)
  }
)

;; Calculate weighted average price from oracle submissions
(define-read-only (calculate-weighted-price (appraisal-id uint))
  ;; Simplified calculation - would aggregate all oracle submissions in real implementation
  (let (
    (request-info (unwrap-panic (get-appraisal-request appraisal-id)))
  )
    (match (get final-appraisal request-info)
      final-price (some final-price)
      none
    )
  )
)

;; Check if collection is supported
(define-read-only (is-collection-supported (collection-contract principal))
  (match (get-nft-collection collection-contract)
    collection-info (get is-supported collection-info)
    false
  )
)

;; Get current floor price for collection
(define-read-only (get-collection-floor-price (collection-contract principal))
  (match (get-nft-collection collection-contract)
    collection-info
      (if (> (- burn-block-height (get last-price-update collection-info)) (var-get max-price-staleness))
        none ;; Price too stale
        (some (get floor-price collection-info))
      )
    none
  )
)

;; Private Functions

;; Calculate oracle accuracy score
(define-private (calculate-oracle-accuracy (oracle-id uint))
  (match (get-oracle-operator oracle-id)
    oracle-info
      (let (
        (total (get total-updates oracle-info))
        (accurate (get accurate-updates oracle-info))
      )
        (if (> total u0)
          (/ (* accurate u10000) total) ;; Return percentage in basis points
          u0
        )
      )
    u0
  )
)

;; Validate price submission
(define-private (validate-price-submission (price uint) (collection-contract principal))
  (let (
    (collection-info (get-nft-collection collection-contract))
  )
    (match collection-info
      info
        (let (
          (floor-price (get floor-price info))
          (avg-price (get average-price info))
          (max-deviation (/ (* avg-price (var-get max-price-deviation-bps)) u10000))
        )
          (and
            (> price u0)
            (>= price (/ floor-price u10)) ;; At least 10% of floor
            (<= price (+ avg-price max-deviation)) ;; Within deviation limit
          )
        )
      true ;; Allow if collection not tracked yet
    )
  )
)

;; Update oracle reputation
(define-private (update-oracle-reputation (oracle-id uint) (was-accurate bool))
  (match (get-oracle-operator oracle-id)
    oracle-info
      (let (
        (new-total (+ (get total-updates oracle-info) u1))
        (new-accurate (+ (get accurate-updates oracle-info) (if was-accurate u1 u0)))
        (new-score (/ (* new-accurate u10000) new-total))
      )
        (map-set oracle-operators
          { oracle-id: oracle-id }
          (merge oracle-info {
            total-updates: new-total,
            accurate-updates: new-accurate,
            reputation-score: new-score,
            last-update: burn-block-height
          })
        )
      )
    false
  )
)

;; Public Functions

;; Register as oracle operator
(define-public (register-oracle-operator
    (name (string-ascii 100))
    (specialization (string-ascii 50))
    (stake-amount uint)
  )
  (let (
    (oracle-id (var-get next-oracle-id))
    (operator tx-sender)
  )
    ;; Require minimum stake
    (asserts! (>= stake-amount u1000000) err-invalid-price) ;; 1 STX minimum
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount operator (as-contract tx-sender)))
    
    ;; Register oracle
    (map-set oracle-operators
      { oracle-id: oracle-id }
      {
        operator-address: operator,
        name: name,
        reputation-score: u7500, ;; Starting score 75%
        total-updates: u0,
        accurate-updates: u0,
        last-update: burn-block-height,
        status: oracle-active,
        stake-amount: stake-amount,
        rewards-earned: u0,
        specialization: specialization
      }
    )
    
    ;; Increment oracle ID
    (var-set next-oracle-id (+ oracle-id u1))
    
    (ok oracle-id)
  )
)

;; Add supported NFT collection
(define-public (add-nft-collection
    (collection-contract principal)
    (collection-name (string-ascii 100))
    (initial-floor-price uint)
    (verification-level uint)
  )
  (begin
    ;; Only owner can add collections initially
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Validate parameters
    (asserts! (> initial-floor-price u0) err-invalid-price)
    
    ;; Add collection
    (map-set nft-collections
      { collection-contract: collection-contract }
      {
        collection-name: collection-name,
        floor-price: initial-floor-price,
        total-volume: u0,
        total-sales: u0,
        average-price: initial-floor-price,
        last-price-update: burn-block-height,
        volatility-score: u500, ;; 5% initial volatility
        is-supported: true,
        verification-level: verification-level
      }
    )
    
    (ok true)
  )
)

;; Request NFT appraisal
(define-public (request-appraisal
    (nft-contract principal)
    (nft-id uint)
    (purpose (string-ascii 50))
    (urgency-level uint)
  )
  (let (
    (appraisal-id (var-get next-appraisal-id))
    (requester tx-sender)
  )
    ;; Validate collection is supported
    (asserts! (is-collection-supported nft-contract) err-collection-not-supported)
    
    ;; Create appraisal request
    (map-set appraisal-requests
      { appraisal-id: appraisal-id }
      {
        requester: requester,
        nft-contract: nft-contract,
        nft-id: nft-id,
        requested-at: burn-block-height,
        purpose: purpose,
        urgency-level: urgency-level,
        completed-at: none,
        final-appraisal: none,
        method-used: none,
        confidence-score: none
      }
    )
    
    ;; Increment appraisal ID
    (var-set next-appraisal-id (+ appraisal-id u1))
    
    (ok appraisal-id)
  )
)

;; Submit price by oracle
(define-public (submit-price
    (appraisal-id uint)
    (oracle-id uint)
    (submitted-price uint)
    (confidence-level uint)
    (methodology uint)
    (supporting-data (string-ascii 500))
  )
  (let (
    (request-info (unwrap! (get-appraisal-request appraisal-id) err-not-found))
    (oracle-info (unwrap! (get-oracle-operator oracle-id) err-not-found))
  )
    ;; Validate oracle is caller and active
    (asserts! (is-eq tx-sender (get operator-address oracle-info)) err-unauthorized)
    (asserts! (is-eq (get status oracle-info) oracle-active) err-oracle-not-active)
    
    ;; Validate price
    (asserts! (validate-price-submission submitted-price (get nft-contract request-info)) err-invalid-price)
    
    ;; Submit price
    (map-set price-submissions
      { appraisal-id: appraisal-id, oracle-id: oracle-id }
      {
        submitted-price: submitted-price,
        confidence-level: confidence-level,
        methodology: methodology,
        supporting-data: supporting-data,
        submitted-at: burn-block-height,
        is-outlier: false,
        weight: (get reputation-score oracle-info)
      }
    )
    
    ;; Reward oracle for submission
    (try! (as-contract (stx-transfer? (var-get oracle-reward-amount) tx-sender (get operator-address oracle-info))))
    
    ;; Update oracle stats
    (map-set oracle-operators
      { oracle-id: oracle-id }
      (merge oracle-info {
        last-update: burn-block-height,
        rewards-earned: (+ (get rewards-earned oracle-info) (var-get oracle-reward-amount))
      })
    )
    
    (ok true)
  )
)

;; Finalize appraisal (aggregate oracle submissions)
(define-public (finalize-appraisal (appraisal-id uint) (final-price uint) (method-used uint))
  (let (
    (request-info (unwrap! (get-appraisal-request appraisal-id) err-not-found))
  )
    ;; Only owner can finalize for now (would be automated in production)
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Update appraisal request
    (map-set appraisal-requests
      { appraisal-id: appraisal-id }
      (merge request-info {
        completed-at: (some burn-block-height),
        final-appraisal: (some final-price),
        method-used: (some method-used),
        confidence-score: (some u8500) ;; 85% confidence
      })
    )
    
    ;; Record price in history
    (map-set nft-price-history
      { collection-contract: (get nft-contract request-info), nft-id: (get nft-id request-info), timestamp: burn-block-height }
      {
        sale-price: u0,
        appraisal-price: final-price,
        method-used: method-used,
        oracle-id: u1, ;; Simplified
        confidence-score: u8500,
        market-conditions: u5000 ;; Neutral market
      }
    )
    
    (ok final-price)
  )
)

;; Update collection floor price
(define-public (update-collection-floor-price (collection-contract principal) (new-floor-price uint))
  (let (
    (collection-info (unwrap! (get-nft-collection collection-contract) err-not-found))
  )
    ;; Only owner or authorized oracle can update
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Validate price
    (asserts! (> new-floor-price u0) err-invalid-price)
    
    ;; Update collection info
    (map-set nft-collections
      { collection-contract: collection-contract }
      (merge collection-info {
        floor-price: new-floor-price,
        last-price-update: burn-block-height
      })
    )
    
    (ok true)
  )
)

;; Administrative Functions

;; Set oracle reward amount (owner only)
(define-public (set-oracle-reward (new-reward uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-reward-amount new-reward)
    (ok true)
  )
)

;; Suspend oracle operator (owner only)
(define-public (suspend-oracle (oracle-id uint))
  (let (
    (oracle-info (unwrap! (get-oracle-operator oracle-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set oracle-operators
      { oracle-id: oracle-id }
      (merge oracle-info {
        status: oracle-suspended
      })
    )
    
    (ok true)
  )
)

