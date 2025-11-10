;; title: erosion-payouts
;; version: 1.0.0
;; summary: Manages parametric insurance policies and automated payout distribution
;; description: Triggers payouts based on intensity-slope exceedance metrics for erosion protection

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-invalid-data (err u301))
(define-constant err-policy-not-found (err u302))
(define-constant err-insufficient-funds (err u303))
(define-constant err-policy-expired (err u304))
(define-constant err-policy-not-active (err u305))
(define-constant err-threshold-not-met (err u306))
(define-constant err-already-claimed (err u307))
(define-constant err-unauthorized (err u308))
(define-constant err-policy-exists (err u309))

;; Payout trigger thresholds
(define-constant threshold-low u200) ;; Low severity event
(define-constant threshold-moderate u400) ;; Moderate severity event
(define-constant threshold-high u600) ;; High severity event
(define-constant threshold-critical u800) ;; Critical severity event

;; Payout multipliers (percentage of coverage)
(define-constant payout-low u25) ;; 25% payout
(define-constant payout-moderate u50) ;; 50% payout
(define-constant payout-high u75) ;; 75% payout
(define-constant payout-critical u100) ;; 100% payout

;; Policy duration constants (in blocks)
(define-constant min-policy-duration u4320) ;; ~1 month
(define-constant max-policy-duration u52560) ;; ~1 year

;; Data Variables
(define-data-var next-policy-id uint u1)
(define-data-var total-policies-issued uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var pool-balance uint u0)
(define-data-var authorized-adjusters (list 10 principal) (list))

;; Data Maps

;; Insurance policies
(define-map insurance-policies
  { policy-id: uint }
  {
    policyholder: principal,
    parcel-id: uint,
    coverage-amount: uint,
    premium-paid: uint,
    start-block: uint,
    end-block: uint,
    active: bool,
    created-at: uint
  }
)

;; Policy trigger conditions
(define-map trigger-conditions
  { policy-id: uint }
  {
    intensity-threshold: uint,
    slope-threshold: uint,
    risk-score-threshold: uint,
    combined-exceedance: uint,
    min-duration: uint
  }
)

;; Claims history
(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    claim-amount: uint,
    trigger-reading-id: uint,
    severity-level: (string-ascii 20),
    exceedance-score: uint,
    claimed-at: uint,
    paid: bool
  }
)

;; Policy claims index
(define-map policy-claims
  { policy-id: uint, claim-id: uint }
  { exists: bool }
)

;; Policyholder index
(define-map holder-policies
  { holder: principal, policy-id: uint }
  { active: bool }
)

;; Claim counter
(define-data-var next-claim-id uint u1)

;; Read-only Functions

(define-read-only (get-policy (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

(define-read-only (get-trigger-conditions (policy-id uint))
  (map-get? trigger-conditions { policy-id: policy-id })
)

(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-pool-balance)
  (ok (var-get pool-balance))
)

(define-read-only (get-total-policies)
  (var-get total-policies-issued)
)

(define-read-only (get-total-claims-paid)
  (var-get total-claims-paid)
)

(define-read-only (is-policy-active (policy-id uint))
  (match (get-policy policy-id)
    policy (and 
      (get active policy)
      (>= stacks-block-height (get start-block policy))
      (<= stacks-block-height (get end-block policy))
    )
    false
  )
)

(define-read-only (calculate-payout-amount (coverage-amount uint) (severity-level (string-ascii 20)))
  (let
    (
      (multiplier 
        (if (is-eq severity-level "critical")
          payout-critical
          (if (is-eq severity-level "high")
            payout-high
            (if (is-eq severity-level "moderate")
              payout-moderate
              payout-low
            )
          )
        )
      )
      (payout (/ (* coverage-amount multiplier) u100))
    )
    (ok payout)
  )
)

(define-read-only (is-authorized-adjuster (adjuster principal))
  (is-some (index-of (var-get authorized-adjusters) adjuster))
)

;; Private Functions

(define-private (determine-severity (exceedance-score uint))
  (if (>= exceedance-score threshold-critical)
    "critical"
    (if (>= exceedance-score threshold-high)
      "high"
      (if (>= exceedance-score threshold-moderate)
        "moderate"
        "low"
      )
    )
  )
)

(define-private (calculate-exceedance-score (intensity uint) (slope uint) (risk-score uint))
  (let
    (
      (intensity-component (/ intensity u10))
      (slope-component (* slope u5))
      (risk-component (* risk-score u3))
      (total-score (+ (+ intensity-component slope-component) risk-component))
    )
    total-score
  )
)

;; Public Functions

(define-public (issue-policy 
  (policyholder principal) 
  (parcel-id uint) 
  (coverage-amount uint) 
  (premium-paid uint)
  (duration uint)
  (intensity-threshold uint)
  (slope-threshold uint)
  (risk-score-threshold uint))
  (let
    (
      (policy-id (var-get next-policy-id))
      (end-block (+ stacks-block-height duration))
    )
    (asserts! (>= duration min-policy-duration) err-invalid-data)
    (asserts! (<= duration max-policy-duration) err-invalid-data)
    (asserts! (> coverage-amount u0) err-invalid-data)
    (asserts! (> premium-paid u0) err-invalid-data)
    
    ;; Store policy
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policyholder: policyholder,
        parcel-id: parcel-id,
        coverage-amount: coverage-amount,
        premium-paid: premium-paid,
        start-block: stacks-block-height,
        end-block: end-block,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    ;; Store trigger conditions
    (map-set trigger-conditions
      { policy-id: policy-id }
      {
        intensity-threshold: intensity-threshold,
        slope-threshold: slope-threshold,
        risk-score-threshold: risk-score-threshold,
        combined-exceedance: (+ (+ intensity-threshold slope-threshold) risk-score-threshold),
        min-duration: u30
      }
    )
    
    ;; Index by holder
    (map-set holder-policies
      { holder: policyholder, policy-id: policy-id }
      { active: true }
    )
    
    ;; Add premium to pool
    (var-set pool-balance (+ (var-get pool-balance) premium-paid))
    (var-set next-policy-id (+ policy-id u1))
    (var-set total-policies-issued (+ (var-get total-policies-issued) u1))
    
    (ok policy-id)
  )
)

(define-public (submit-claim 
  (policy-id uint) 
  (trigger-reading-id uint)
  (intensity uint)
  (slope uint)
  (risk-score uint))
  (let
    (
      (policy (unwrap! (get-policy policy-id) err-policy-not-found))
      (conditions (unwrap! (get-trigger-conditions policy-id) err-policy-not-found))
      (claim-id (var-get next-claim-id))
      (exceedance-score (calculate-exceedance-score intensity slope risk-score))
      (severity (determine-severity exceedance-score))
      (payout (unwrap! (calculate-payout-amount (get coverage-amount policy) severity) err-invalid-data))
    )
    ;; Validate policy is active
    (asserts! (is-policy-active policy-id) err-policy-not-active)
    
    ;; Validate claimant is policyholder
    (asserts! (is-eq tx-sender (get policyholder policy)) err-unauthorized)
    
    ;; Check thresholds are met
    (asserts! (or
      (>= intensity (get intensity-threshold conditions))
      (>= slope (get slope-threshold conditions))
      (>= risk-score (get risk-score-threshold conditions))
    ) err-threshold-not-met)
    
    ;; Validate sufficient pool balance
    (asserts! (>= (var-get pool-balance) payout) err-insufficient-funds)
    
    ;; Store claim
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        claim-amount: payout,
        trigger-reading-id: trigger-reading-id,
        severity-level: severity,
        exceedance-score: exceedance-score,
        claimed-at: stacks-block-height,
        paid: true
      }
    )
    
    ;; Index claim to policy
    (map-set policy-claims
      { policy-id: policy-id, claim-id: claim-id }
      { exists: true }
    )
    
    ;; Deduct from pool and update counters
    (var-set pool-balance (- (var-get pool-balance) payout))
    (var-set total-claims-paid (+ (var-get total-claims-paid) u1))
    (var-set next-claim-id (+ claim-id u1))
    
    (ok { claim-id: claim-id, payout: payout, severity: severity })
  )
)

(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (get-policy policy-id) err-policy-not-found))
    )
    (asserts! (or
      (is-eq tx-sender contract-owner)
      (is-eq tx-sender (get policyholder policy))
    ) err-unauthorized)
    
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { active: false })
    )
    (ok true)
  )
)

(define-public (add-authorized-adjuster (adjuster principal))
  (let
    (
      (current-adjusters (var-get authorized-adjusters))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (index-of current-adjusters adjuster)) err-invalid-data)
    
    (var-set authorized-adjusters (unwrap! (as-max-len? (append current-adjusters adjuster) u10) err-invalid-data))
    (ok true)
  )
)

(define-public (fund-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-data)
    (var-set pool-balance (+ (var-get pool-balance) amount))
    (ok true)
  )
)

(define-public (withdraw-from-pool (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= (var-get pool-balance) amount) err-insufficient-funds)
    
    (var-set pool-balance (- (var-get pool-balance) amount))
    (ok true)
  )
)

