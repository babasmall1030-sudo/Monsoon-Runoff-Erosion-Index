;; title: intensity-oracle
;; version: 1.0.0
;; summary: Manages sub-hourly rainfall rate data inputs and calculates R-factor approximations
;; description: Oracle contract for rainfall intensity data with erosivity calculations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-data (err u101))
(define-constant err-unauthorized-source (err u102))
(define-constant err-station-not-found (err u103))
(define-constant err-reading-exists (err u104))
(define-constant err-invalid-timestamp (err u105))

;; Maximum rainfall intensity in mm/hour (500mm/hr is extreme)
(define-constant max-intensity u500000) ;; Stored as micro-units (u500000 = 500mm/hr)

;; R-factor calculation constants (simplified USLE model)
(define-constant r-factor-base u100)
(define-constant intensity-multiplier u15)

;; Data Variables
(define-data-var next-station-id uint u1)
(define-data-var next-reading-id uint u1)
(define-data-var authorized-sources (list 10 principal) (list))

;; Data Maps

;; Weather station registry
(define-map weather-stations
  { station-id: uint }
  {
    location: (string-ascii 100),
    latitude: int,
    longitude: int,
    elevation: uint,
    active: bool,
    registered-at: uint
  }
)

;; Rainfall intensity readings (sub-hourly)
(define-map rainfall-readings
  { reading-id: uint }
  {
    station-id: uint,
    timestamp: uint,
    intensity: uint, ;; mm/hr in micro-units
    duration: uint, ;; minutes
    total-rainfall: uint, ;; mm in micro-units
    data-source: principal,
    recorded-at: uint
  }
)

;; Station-timestamp index for quick lookups
(define-map station-readings
  { station-id: uint, timestamp: uint }
  { reading-id: uint }
)

;; Calculated R-factors for each reading
(define-map r-factors
  { reading-id: uint }
  {
    r-factor: uint,
    erosivity-class: (string-ascii 20),
    calculated-at: uint
  }
)

;; Read-only Functions

(define-read-only (get-station (station-id uint))
  (map-get? weather-stations { station-id: station-id })
)

(define-read-only (get-reading (reading-id uint))
  (map-get? rainfall-readings { reading-id: reading-id })
)

(define-read-only (get-reading-by-station-time (station-id uint) (timestamp uint))
  (match (map-get? station-readings { station-id: station-id, timestamp: timestamp })
    entry (map-get? rainfall-readings { reading-id: (get reading-id entry) })
    none
  )
)

(define-read-only (get-r-factor (reading-id uint))
  (map-get? r-factors { reading-id: reading-id })
)

(define-read-only (is-authorized-source (source principal))
  (is-some (index-of (var-get authorized-sources) source))
)

(define-read-only (calculate-r-factor-preview (intensity uint) (duration uint))
  (let
    (
      (intensity-factor (/ (* intensity intensity-multiplier) u1000))
      (duration-factor (/ duration u10))
      (raw-r-factor (+ r-factor-base (* intensity-factor duration-factor)))
    )
    (ok raw-r-factor)
  )
)

(define-read-only (get-erosivity-class (r-factor uint))
  (if (<= r-factor u100)
    "low"
    (if (<= r-factor u300)
      "moderate"
      (if (<= r-factor u600)
        "high"
        "severe"
      )
    )
  )
)

;; Private Functions

(define-private (calculate-r-factor (intensity uint) (duration uint))
  (let
    (
      (intensity-factor (/ (* intensity intensity-multiplier) u1000))
      (duration-factor (/ duration u10))
      (raw-r-factor (+ r-factor-base (* intensity-factor duration-factor)))
    )
    raw-r-factor
  )
)

;; Public Functions

(define-public (register-weather-station (location (string-ascii 100)) (latitude int) (longitude int) (elevation uint))
  (let
    (
      (station-id (var-get next-station-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set weather-stations
      { station-id: station-id }
      {
        location: location,
        latitude: latitude,
        longitude: longitude,
        elevation: elevation,
        active: true,
        registered-at: stacks-block-height
      }
    )
    
    (var-set next-station-id (+ station-id u1))
    (ok station-id)
  )
)

(define-public (deactivate-station (station-id uint))
  (let
    (
      (station (unwrap! (get-station station-id) err-station-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set weather-stations
      { station-id: station-id }
      (merge station { active: false })
    )
    (ok true)
  )
)

(define-public (add-authorized-source (source principal))
  (let
    (
      (current-sources (var-get authorized-sources))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (index-of current-sources source)) err-invalid-data)
    
    (var-set authorized-sources (unwrap! (as-max-len? (append current-sources source) u10) err-invalid-data))
    (ok true)
  )
)

(define-public (submit-rainfall-reading 
  (station-id uint) 
  (timestamp uint) 
  (intensity uint) 
  (duration uint)
  (total-rainfall uint))
  (let
    (
      (reading-id (var-get next-reading-id))
      (station (unwrap! (get-station station-id) err-station-not-found))
      (r-factor-value (calculate-r-factor intensity duration))
      (erosivity (get-erosivity-class r-factor-value))
    )
    ;; Validate caller is authorized
    (asserts! (or (is-eq tx-sender contract-owner) (is-authorized-source tx-sender)) err-unauthorized-source)
    
    ;; Validate station is active
    (asserts! (get active station) err-station-not-found)
    
    ;; Validate intensity is reasonable
    (asserts! (<= intensity max-intensity) err-invalid-data)
    
    ;; Validate duration is positive and reasonable (max 60 minutes)
    (asserts! (and (> duration u0) (<= duration u60)) err-invalid-data)
    
    ;; Validate timestamp is not in the future
    (asserts! (<= timestamp stacks-block-height) err-invalid-timestamp)
    
    ;; Check if reading already exists for this station/timestamp
    (asserts! (is-none (map-get? station-readings { station-id: station-id, timestamp: timestamp })) err-reading-exists)
    
    ;; Store rainfall reading
    (map-set rainfall-readings
      { reading-id: reading-id }
      {
        station-id: station-id,
        timestamp: timestamp,
        intensity: intensity,
        duration: duration,
        total-rainfall: total-rainfall,
        data-source: tx-sender,
        recorded-at: stacks-block-height
      }
    )
    
    ;; Create index entry
    (map-set station-readings
      { station-id: station-id, timestamp: timestamp }
      { reading-id: reading-id }
    )
    
    ;; Store calculated R-factor
    (map-set r-factors
      { reading-id: reading-id }
      {
        r-factor: r-factor-value,
        erosivity-class: erosivity,
        calculated-at: stacks-block-height
      }
    )
    
    (var-set next-reading-id (+ reading-id u1))
    (ok reading-id)
  )
)

