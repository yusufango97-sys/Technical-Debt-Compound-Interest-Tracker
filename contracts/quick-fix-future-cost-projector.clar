;; title: quick-fix-future-cost-projector
;; version: 1.0.0
;; summary: Predicts exact date temporary solution becomes permanent infrastructure
;; description: Calculates compound interest on technical debt to project future costs
;;              and determine optimal refactoring timing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-status (err u105))

;; Default compound interest rate (5% daily = 500 basis points)
(define-constant default-interest-rate u500)

;; Status constants
(define-constant status-active u1)
(define-constant status-refactored u2)
(define-constant status-accepted u3)

;; Data Variables
(define-data-var debt-counter uint u0)
(define-data-var total-debt-value uint u0)

;; Data Maps

;; Main debt tracking map
(define-map quick-fixes
  { debt-id: uint }
  {
    description: (string-ascii 256),
    component: (string-ascii 128),
    owner: principal,
    initial-cost: uint,
    current-cost: uint,
    interest-rate: uint,
    registration-height: uint,
    last-updated-height: uint,
    maintenance-incidents: uint,
    status: uint
  }
)

;; Track maintenance cost updates
(define-map maintenance-history
  { debt-id: uint, incident-id: uint }
  {
    cost: uint,
    description: (string-ascii 256),
    block-height: uint,
    reporter: principal
  }
)

;; Track projections
(define-map cost-projections
  { debt-id: uint }
  {
    projected-total: uint,
    breakeven-blocks: uint,
    refactor-cost-estimate: uint,
    last-projection-height: uint
  }
)

;; Public Functions

;; Register a new quick fix / technical debt item
(define-public (register-quick-fix 
    (description (string-ascii 256))
    (component (string-ascii 128))
    (initial-cost uint)
    (interest-rate uint))
  (let
    (
      (debt-id (+ (var-get debt-counter) u1))
      (current-height stacks-block-height)
    )
    ;; Validation
    (asserts! (> initial-cost u0) err-invalid-input)
    (asserts! (> interest-rate u0) err-invalid-input)
    (asserts! (<= interest-rate u10000) err-invalid-input) ;; Max 100% daily rate
    
    ;; Create debt record
    (map-set quick-fixes
      { debt-id: debt-id }
      {
        description: description,
        component: component,
        owner: tx-sender,
        initial-cost: initial-cost,
        current-cost: initial-cost,
        interest-rate: interest-rate,
        registration-height: current-height,
        last-updated-height: current-height,
        maintenance-incidents: u0,
        status: status-active
      }
    )
    
    ;; Update counter and total debt
    (var-set debt-counter debt-id)
    (var-set total-debt-value (+ (var-get total-debt-value) initial-cost))
    
    (ok debt-id)
  )
)

;; Update maintenance cost for a debt item
(define-public (update-maintenance-cost
    (debt-id uint)
    (cost uint)
    (description (string-ascii 256)))
  (let
    (
      (debt-data (unwrap! (map-get? quick-fixes { debt-id: debt-id }) err-not-found))
      (current-height stacks-block-height)
      (incident-id (+ (get maintenance-incidents debt-data) u1))
      (new-current-cost (+ (get current-cost debt-data) cost))
    )
    ;; Validations
    (asserts! (is-eq (get status debt-data) status-active) err-invalid-status)
    (asserts! (> cost u0) err-invalid-input)
    
    ;; Record maintenance incident
    (map-set maintenance-history
      { debt-id: debt-id, incident-id: incident-id }
      {
        cost: cost,
        description: description,
        block-height: current-height,
        reporter: tx-sender
      }
    )
    
    ;; Update debt record
    (map-set quick-fixes
      { debt-id: debt-id }
      (merge debt-data {
        current-cost: new-current-cost,
        last-updated-height: current-height,
        maintenance-incidents: incident-id
      })
    )
    
    ;; Update total debt value
    (var-set total-debt-value (+ (var-get total-debt-value) cost))
    
    (ok true)
  )
)

;; Calculate total cost with compound interest
(define-public (calculate-total-cost (debt-id uint))
  (let
    (
      (debt-data (unwrap! (map-get? quick-fixes { debt-id: debt-id }) err-not-found))
      (blocks-elapsed (- stacks-block-height (get registration-height debt-data)))
      (interest-accumulated (calculate-compound-interest
        (get initial-cost debt-data)
        (get interest-rate debt-data)
        blocks-elapsed))
      (total-cost (+ (get current-cost debt-data) interest-accumulated))
    )
    (ok total-cost)
  )
)

;; Project breakeven date for refactoring
(define-public (project-breakeven-date
    (debt-id uint)
    (refactor-cost uint))
  (let
    (
      (debt-data (unwrap! (map-get? quick-fixes { debt-id: debt-id }) err-not-found))
      (current-total (unwrap! (calculate-total-cost debt-id) err-invalid-input))
      (blocks-to-breakeven (calculate-blocks-to-breakeven
        current-total
        refactor-cost
        (get interest-rate debt-data)))
    )
    ;; Store projection
    (map-set cost-projections
      { debt-id: debt-id }
      {
        projected-total: current-total,
        breakeven-blocks: blocks-to-breakeven,
        refactor-cost-estimate: refactor-cost,
        last-projection-height: stacks-block-height
      }
    )
    
    (ok blocks-to-breakeven)
  )
)

;; Update debt status
(define-public (update-debt-status
    (debt-id uint)
    (new-status uint))
  (let
    (
      (debt-data (unwrap! (map-get? quick-fixes { debt-id: debt-id }) err-not-found))
    )
    ;; Only owner can update status
    (asserts! (is-eq tx-sender (get owner debt-data)) err-unauthorized)
    
    ;; Validate status
    (asserts! (or
      (is-eq new-status status-active)
      (is-eq new-status status-refactored)
      (is-eq new-status status-accepted)) err-invalid-input)
    
    ;; Update status
    (map-set quick-fixes
      { debt-id: debt-id }
      (merge debt-data { status: new-status })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get debt status and details
(define-read-only (get-debt-status (debt-id uint))
  (map-get? quick-fixes { debt-id: debt-id })
)

;; Get maintenance incident details
(define-read-only (get-maintenance-incident
    (debt-id uint)
    (incident-id uint))
  (map-get? maintenance-history { debt-id: debt-id, incident-id: incident-id })
)

;; Get cost projection
(define-read-only (get-cost-projection (debt-id uint))
  (map-get? cost-projections { debt-id: debt-id })
)

;; Get total number of debt items
(define-read-only (get-debt-counter)
  (ok (var-get debt-counter))
)

;; Get total debt value across all items
(define-read-only (get-total-debt-value)
  (ok (var-get total-debt-value))
)

;; Check if debt is overdue for refactoring
(define-read-only (is-overdue-for-refactor (debt-id uint))
  (match (get-cost-projection debt-id)
    projection
      (let
        (
          (blocks-since-projection (- stacks-block-height (get last-projection-height projection)))
        )
        (ok (>= blocks-since-projection (get breakeven-blocks projection)))
      )
    (ok false)
  )
)

;; Private Functions

;; Calculate compound interest
(define-private (calculate-compound-interest
    (principal uint)
    (rate uint)
    (periods uint))
  (let
    (
      ;; Simple approximation: principal * rate * periods / 10000
      ;; For more accurate compound interest, would need exponential calculation
      (interest (/ (* (* principal rate) periods) u10000))
    )
    interest
  )
)

;; Calculate blocks until breakeven
(define-private (calculate-blocks-to-breakeven
    (current-cost uint)
    (refactor-cost uint)
    (interest-rate uint))
  (if (>= current-cost refactor-cost)
    u0 ;; Already past breakeven
    (let
      (
        (cost-gap (- refactor-cost current-cost))
        ;; Simplified calculation: gap / (current-cost * rate / 10000)
        (daily-increase (/ (* current-cost interest-rate) u10000))
        (blocks-needed (if (> daily-increase u0)
          (/ cost-gap daily-increase)
          u999999)) ;; Large number if no daily increase
      )
      blocks-needed
    )
  )
)
