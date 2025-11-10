;; title: erodibility-model
;; version: 1.0.0
;; summary: Maps terrain characteristics and calculates K-factor for soil erodibility
;; description: Manages parcel registry with slope, land cover, and soil type data for erosion risk assessment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-data (err u201))
(define-constant err-parcel-not-found (err u202))
(define-constant err-parcel-exists (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-coordinates (err u205))

;; K-factor ranges (soil erodibility factor)
;; Values range from 0.02 (least erodible) to 0.69 (most erodible)
;; Stored as micro-units (multiply by 100 for actual K-factor)
(define-constant k-factor-clay u2) ;; 0.02
(define-constant k-factor-clay-loam u25) ;; 0.25
(define-constant k-factor-silt-loam u50) ;; 0.50
(define-constant k-factor-sandy-loam u30) ;; 0.30
(define-constant k-factor-sand u5) ;; 0.05
(define-constant k-factor-peat u20) ;; 0.20

;; Slope multipliers for erosion risk
(define-constant slope-flat u100) ;; 0-3% slope
(define-constant slope-gentle u150) ;; 3-8% slope
(define-constant slope-moderate u250) ;; 8-15% slope
(define-constant slope-steep u400) ;; 15-25% slope
(define-constant slope-very-steep u600) ;; >25% slope

;; Land cover protection factors (higher = more protection)
(define-constant cover-bare u10)
(define-constant cover-sparse u30)
(define-constant cover-moderate u60)
(define-constant cover-dense u90)
(define-constant cover-forest u95)

;; Data Variables
(define-data-var next-parcel-id uint u1)
(define-data-var total-parcels-registered uint u0)
(define-data-var authorized-surveyors (list 10 principal) (list))

;; Data Maps

;; Land parcel registry
(define-map land-parcels
  { parcel-id: uint }
  {
    owner: principal,
    location: (string-ascii 100),
    latitude: int,
    longitude: int,
    area: uint, ;; square meters
    registered-at: uint,
    active: bool
  }
)

;; Terrain characteristics
(define-map terrain-data
  { parcel-id: uint }
  {
    slope-percentage: uint,
    elevation: uint,
    aspect: (string-ascii 20), ;; N, NE, E, SE, S, SW, W, NW
    slope-length: uint, ;; meters
    updated-at: uint
  }
)

;; Soil properties
(define-map soil-properties
  { parcel-id: uint }
  {
    soil-type: (string-ascii 30),
    k-factor: uint,
    organic-matter: uint, ;; percentage
    permeability: (string-ascii 20),
    texture: (string-ascii 30),
    updated-at: uint
  }
)

;; Land cover data
(define-map land-cover
  { parcel-id: uint }
  {
    cover-type: (string-ascii 50),
    cover-percentage: uint,
    protection-factor: uint,
    canopy-density: uint,
    updated-at: uint
  }
)

;; Calculated erosion risk scores
(define-map erosion-risk-scores
  { parcel-id: uint }
  {
    risk-score: uint,
    risk-class: (string-ascii 20),
    k-factor: uint,
    slope-factor: uint,
    cover-factor: uint,
    calculated-at: uint
  }
)

;; Parcel owner index
(define-map owner-parcels
  { owner: principal, parcel-id: uint }
  { active: bool }
)

;; Read-only Functions

(define-read-only (get-parcel (parcel-id uint))
  (map-get? land-parcels { parcel-id: parcel-id })
)

(define-read-only (get-terrain-data (parcel-id uint))
  (map-get? terrain-data { parcel-id: parcel-id })
)

(define-read-only (get-soil-properties (parcel-id uint))
  (map-get? soil-properties { parcel-id: parcel-id })
)

(define-read-only (get-land-cover (parcel-id uint))
  (map-get? land-cover { parcel-id: parcel-id })
)

(define-read-only (get-erosion-risk (parcel-id uint))
  (map-get? erosion-risk-scores { parcel-id: parcel-id })
)

(define-read-only (get-total-parcels)
  (var-get total-parcels-registered)
)

(define-read-only (is-parcel-owner (parcel-id uint) (caller principal))
  (match (get-parcel parcel-id)
    parcel (is-eq (get owner parcel) caller)
    false
  )
)

(define-read-only (is-authorized-surveyor (surveyor principal))
  (is-some (index-of (var-get authorized-surveyors) surveyor))
)

;; Private Functions

(define-private (get-k-factor-by-soil-type (soil-type (string-ascii 30)))
  (if (is-eq soil-type "clay")
    k-factor-clay
    (if (is-eq soil-type "clay-loam")
      k-factor-clay-loam
      (if (is-eq soil-type "silt-loam")
        k-factor-silt-loam
        (if (is-eq soil-type "sandy-loam")
          k-factor-sandy-loam
          (if (is-eq soil-type "sand")
            k-factor-sand
            k-factor-peat
          )
        )
      )
    )
  )
)

(define-private (get-slope-factor (slope-percentage uint))
  (if (<= slope-percentage u3)
    slope-flat
    (if (<= slope-percentage u8)
      slope-gentle
      (if (<= slope-percentage u15)
        slope-moderate
        (if (<= slope-percentage u25)
          slope-steep
          slope-very-steep
        )
      )
    )
  )
)

(define-private (get-cover-protection-factor (cover-type (string-ascii 50)) (cover-percentage uint))
  (let
    (
      (base-factor 
        (if (is-eq cover-type "forest")
          cover-forest
          (if (is-eq cover-type "dense-vegetation")
            cover-dense
            (if (is-eq cover-type "moderate-vegetation")
              cover-moderate
              (if (is-eq cover-type "sparse-vegetation")
                cover-sparse
                cover-bare
              )
            )
          )
        )
      )
      (adjusted-factor (/ (* base-factor cover-percentage) u100))
    )
    adjusted-factor
  )
)

(define-private (calculate-risk-score (k-factor uint) (slope-factor uint) (cover-factor uint))
  (let
    (
      (base-risk (* k-factor slope-factor))
      (protection-adjustment (- u100 (/ cover-factor u10)))
      (final-risk (/ (* base-risk protection-adjustment) u10000))
    )
    final-risk
  )
)

(define-private (get-risk-class (risk-score uint))
  (if (<= risk-score u50)
    "low"
    (if (<= risk-score u150)
      "moderate"
      (if (<= risk-score u300)
        "high"
        "critical"
      )
    )
  )
)

;; Public Functions

(define-public (register-parcel (owner principal) (location (string-ascii 100)) (latitude int) (longitude int) (area uint))
  (let
    (
      (parcel-id (var-get next-parcel-id))
    )
    (asserts! (> area u0) err-invalid-data)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) err-invalid-coordinates)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) err-invalid-coordinates)
    
    (map-set land-parcels
      { parcel-id: parcel-id }
      {
        owner: owner,
        location: location,
        latitude: latitude,
        longitude: longitude,
        area: area,
        registered-at: stacks-block-height,
        active: true
      }
    )
    
    (map-set owner-parcels
      { owner: owner, parcel-id: parcel-id }
      { active: true }
    )
    
    (var-set next-parcel-id (+ parcel-id u1))
    (var-set total-parcels-registered (+ (var-get total-parcels-registered) u1))
    (ok parcel-id)
  )
)

(define-public (update-terrain-data 
  (parcel-id uint) 
  (slope-percentage uint) 
  (elevation uint) 
  (aspect (string-ascii 20)) 
  (slope-length uint))
  (let
    (
      (parcel (unwrap! (get-parcel parcel-id) err-parcel-not-found))
    )
    (asserts! (or 
      (is-eq tx-sender contract-owner) 
      (is-eq tx-sender (get owner parcel))
      (is-authorized-surveyor tx-sender)
    ) err-unauthorized)
    
    (asserts! (<= slope-percentage u100) err-invalid-data)
    (asserts! (> slope-length u0) err-invalid-data)
    
    (map-set terrain-data
      { parcel-id: parcel-id }
      {
        slope-percentage: slope-percentage,
        elevation: elevation,
        aspect: aspect,
        slope-length: slope-length,
        updated-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (update-soil-properties
  (parcel-id uint)
  (soil-type (string-ascii 30))
  (organic-matter uint)
  (permeability (string-ascii 20))
  (texture (string-ascii 30)))
  (let
    (
      (parcel (unwrap! (get-parcel parcel-id) err-parcel-not-found))
      (k-factor (get-k-factor-by-soil-type soil-type))
    )
    (asserts! (or 
      (is-eq tx-sender contract-owner) 
      (is-eq tx-sender (get owner parcel))
      (is-authorized-surveyor tx-sender)
    ) err-unauthorized)
    
    (asserts! (<= organic-matter u100) err-invalid-data)
    
    (map-set soil-properties
      { parcel-id: parcel-id }
      {
        soil-type: soil-type,
        k-factor: k-factor,
        organic-matter: organic-matter,
        permeability: permeability,
        texture: texture,
        updated-at: stacks-block-height
      }
    )
    (ok k-factor)
  )
)

(define-public (update-land-cover
  (parcel-id uint)
  (cover-type (string-ascii 50))
  (cover-percentage uint)
  (canopy-density uint))
  (let
    (
      (parcel (unwrap! (get-parcel parcel-id) err-parcel-not-found))
      (protection-factor (get-cover-protection-factor cover-type cover-percentage))
    )
    (asserts! (or 
      (is-eq tx-sender contract-owner) 
      (is-eq tx-sender (get owner parcel))
      (is-authorized-surveyor tx-sender)
    ) err-unauthorized)
    
    (asserts! (and (<= cover-percentage u100) (<= canopy-density u100)) err-invalid-data)
    
    (map-set land-cover
      { parcel-id: parcel-id }
      {
        cover-type: cover-type,
        cover-percentage: cover-percentage,
        protection-factor: protection-factor,
        canopy-density: canopy-density,
        updated-at: stacks-block-height
      }
    )
    (ok protection-factor)
  )
)

(define-public (calculate-erosion-risk (parcel-id uint))
  (let
    (
      (parcel (unwrap! (get-parcel parcel-id) err-parcel-not-found))
      (terrain (unwrap! (get-terrain-data parcel-id) err-invalid-data))
      (soil (unwrap! (get-soil-properties parcel-id) err-invalid-data))
      (cover (unwrap! (get-land-cover parcel-id) err-invalid-data))
      (slope-factor (get-slope-factor (get slope-percentage terrain)))
      (k-factor (get k-factor soil))
      (cover-factor (get protection-factor cover))
      (risk-score (calculate-risk-score k-factor slope-factor cover-factor))
      (risk-class (get-risk-class risk-score))
    )
    (map-set erosion-risk-scores
      { parcel-id: parcel-id }
      {
        risk-score: risk-score,
        risk-class: risk-class,
        k-factor: k-factor,
        slope-factor: slope-factor,
        cover-factor: cover-factor,
        calculated-at: stacks-block-height
      }
    )
    (ok risk-score)
  )
)

(define-public (add-authorized-surveyor (surveyor principal))
  (let
    (
      (current-surveyors (var-get authorized-surveyors))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (index-of current-surveyors surveyor)) err-invalid-data)
    
    (var-set authorized-surveyors (unwrap! (as-max-len? (append current-surveyors surveyor) u10) err-invalid-data))
    (ok true)
  )
)

(define-public (deactivate-parcel (parcel-id uint))
  (let
    (
      (parcel (unwrap! (get-parcel parcel-id) err-parcel-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get owner parcel))) err-unauthorized)
    
    (map-set land-parcels
      { parcel-id: parcel-id }
      (merge parcel { active: false })
    )
    (ok true)
  )
)

