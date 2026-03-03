;; title: refactor-procrastination-optimizer
;; version: 1.0.0
;; summary: Determines optimal delay until rewrite is cheaper than maintenance
;; description: Models maintenance cost growth curves and calculates optimal refactoring
;;              timing while tracking procrastination penalties

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-strategy (err u205))

;; Growth trajectory types
(define-constant trajectory-linear u1)
(define-constant trajectory-exponential u2)
(define-constant trajectory-logarithmic u3)

;; Strategy types
(define-constant strategy-immediate u1)
(define-constant strategy-delayed u2)
(define-constant strategy-incremental u3)
(define-constant strategy-big-bang u4)

;; Refactor status
(define-constant status-pending u1)
(define-constant status-planned u2)
(define-constant status-in-progress u3)
(define-constant status-completed u4)
(define-constant status-cancelled u5)

;; Data Variables
(define-data-var candidate-counter uint u0)
(define-data-var total-procrastination-cost uint u0)
(define-data-var optimal-window-multiplier uint u150) ;; 1.5x = 150%

;; Data Maps

;; Track refactor candidates
(define-map refactor-candidates
  { candidate-id: uint }
  {
    component: (string-ascii 128),
    description: (string-ascii 256),
    owner: principal,
    current-maintenance-cost: uint,
    trajectory-type: uint,
    growth-rate: uint,
    registration-height: uint,
    last-updated-height: uint,
    status: uint
  }
)

;; Track maintenance trajectory data
(define-map maintenance-trajectories
  { candidate-id: uint }
  {
    base-cost: uint,
    daily-growth-rate: uint,
    acceleration-factor: uint,
    trajectory-type: uint,
    data-points: uint,
    last-calculated-height: uint
  }
)

;; Track rewrite cost estimates
(define-map rewrite-estimates
  { candidate-id: uint }
  {
    estimated-effort: uint,
    team-capacity: uint,
    risk-factor: uint,
    estimated-blocks: uint,
    estimated-at-height: uint
  }
)

;; Track refactoring strategies
(define-map refactor-strategies
  { candidate-id: uint, strategy-id: uint }
  {
    strategy-type: uint,
    description: (string-ascii 256),
    estimated-cost: uint,
    estimated-duration: uint,
    risk-score: uint,
    benefit-score: uint,
    proposed-by: principal,
    proposed-at-height: uint
  }
)

;; Track optimal timing calculations
(define-map optimal-timing
  { candidate-id: uint }
  {
    optimal-start-block: uint,
    breakeven-block: uint,
    max-delay-block: uint,
    procrastination-penalty: uint,
    confidence-score: uint,
    calculated-at-height: uint
  }
)

;; Public Functions

;; Register a component that needs refactoring
(define-public (register-refactor-candidate
    (component (string-ascii 128))
    (description (string-ascii 256))
    (current-maintenance-cost uint)
    (trajectory-type uint))
  (let
    (
      (candidate-id (+ (var-get candidate-counter) u1))
      (current-height stacks-block-height)
    )
    ;; Validations
    (asserts! (> current-maintenance-cost u0) err-invalid-input)
    (asserts! (or
      (is-eq trajectory-type trajectory-linear)
      (is-eq trajectory-type trajectory-exponential)
      (is-eq trajectory-type trajectory-logarithmic)) err-invalid-input)
    
    ;; Create candidate record
    (map-set refactor-candidates
      { candidate-id: candidate-id }
      {
        component: component,
        description: description,
        owner: tx-sender,
        current-maintenance-cost: current-maintenance-cost,
        trajectory-type: trajectory-type,
        growth-rate: u0,
        registration-height: current-height,
        last-updated-height: current-height,
        status: status-pending
      }
    )
    
    ;; Update counter
    (var-set candidate-counter candidate-id)
    
    (ok candidate-id)
  )
)

;; Set maintenance cost trajectory for a candidate
(define-public (set-maintenance-trajectory
    (candidate-id uint)
    (base-cost uint)
    (daily-growth-rate uint)
    (acceleration-factor uint))
  (let
    (
      (candidate (unwrap! (map-get? refactor-candidates { candidate-id: candidate-id }) err-not-found))
      (current-height stacks-block-height)
    )
    ;; Validation
    (asserts! (is-eq tx-sender (get owner candidate)) err-unauthorized)
    (asserts! (> base-cost u0) err-invalid-input)
    (asserts! (> daily-growth-rate u0) err-invalid-input)
    
    ;; Set trajectory
    (map-set maintenance-trajectories
      { candidate-id: candidate-id }
      {
        base-cost: base-cost,
        daily-growth-rate: daily-growth-rate,
        acceleration-factor: acceleration-factor,
        trajectory-type: (get trajectory-type candidate),
        data-points: u1,
        last-calculated-height: current-height
      }
    )
    
    ;; Update candidate
    (map-set refactor-candidates
      { candidate-id: candidate-id }
      (merge candidate { growth-rate: daily-growth-rate })
    )
    
    (ok true)
  )
)

;; Calculate rewrite cost estimate
(define-public (calculate-rewrite-cost
    (candidate-id uint)
    (estimated-effort uint)
    (team-capacity uint)
    (risk-factor uint))
  (let
    (
      (candidate (unwrap! (map-get? refactor-candidates { candidate-id: candidate-id }) err-not-found))
      (estimated-blocks (/ estimated-effort team-capacity))
      (current-height stacks-block-height)
    )
    ;; Validations
    (asserts! (is-eq tx-sender (get owner candidate)) err-unauthorized)
    (asserts! (> estimated-effort u0) err-invalid-input)
    (asserts! (> team-capacity u0) err-invalid-input)
    (asserts! (<= risk-factor u100) err-invalid-input) ;; Risk factor 0-100
    
    ;; Store estimate
    (map-set rewrite-estimates
      { candidate-id: candidate-id }
      {
        estimated-effort: estimated-effort,
        team-capacity: team-capacity,
        risk-factor: risk-factor,
        estimated-blocks: estimated-blocks,
        estimated-at-height: current-height
      }
    )
    
    (ok estimated-blocks)
  )
)

;; Find optimal refactoring timing
(define-public (find-optimal-timing (candidate-id uint))
  (let
    (
      (candidate (unwrap! (map-get? refactor-candidates { candidate-id: candidate-id }) err-not-found))
      (trajectory (unwrap! (map-get? maintenance-trajectories { candidate-id: candidate-id }) err-not-found))
      (estimate (unwrap! (map-get? rewrite-estimates { candidate-id: candidate-id }) err-not-found))
      (current-height stacks-block-height)
      (projected-maintenance-cost (project-future-maintenance
        (get base-cost trajectory)
        (get daily-growth-rate trajectory)
        (get acceleration-factor trajectory)
        (get estimated-blocks estimate)))
      (rewrite-cost (get estimated-effort estimate))
      (optimal-blocks (calculate-optimal-delay
        (get current-maintenance-cost candidate)
        projected-maintenance-cost
        rewrite-cost
        (get daily-growth-rate trajectory)))
    )
    ;; Calculate timing data
    (map-set optimal-timing
      { candidate-id: candidate-id }
      {
        optimal-start-block: (+ current-height optimal-blocks),
        breakeven-block: (+ current-height (* optimal-blocks u2)),
        max-delay-block: (+ current-height (* optimal-blocks u3)),
        procrastination-penalty: u0,
        confidence-score: (- u100 (get risk-factor estimate)),
        calculated-at-height: current-height
      }
    )
    
    (ok optimal-blocks)
  )
)

;; Register a refactoring strategy
(define-public (register-strategy
    (candidate-id uint)
    (strategy-id uint)
    (strategy-type uint)
    (description (string-ascii 256))
    (estimated-cost uint)
    (estimated-duration uint)
    (risk-score uint)
    (benefit-score uint))
  (let
    (
      (candidate (unwrap! (map-get? refactor-candidates { candidate-id: candidate-id }) err-not-found))
      (current-height stacks-block-height)
    )
    ;; Validations
    (asserts! (or
      (is-eq strategy-type strategy-immediate)
      (is-eq strategy-type strategy-delayed)
      (is-eq strategy-type strategy-incremental)
      (is-eq strategy-type strategy-big-bang)) err-invalid-strategy)
    (asserts! (> estimated-cost u0) err-invalid-input)
    (asserts! (> estimated-duration u0) err-invalid-input)
    (asserts! (<= risk-score u100) err-invalid-input)
    (asserts! (<= benefit-score u100) err-invalid-input)
    
    ;; Register strategy
    (map-set refactor-strategies
      { candidate-id: candidate-id, strategy-id: strategy-id }
      {
        strategy-type: strategy-type,
        description: description,
        estimated-cost: estimated-cost,
        estimated-duration: estimated-duration,
        risk-score: risk-score,
        benefit-score: benefit-score,
        proposed-by: tx-sender,
        proposed-at-height: current-height
      }
    )
    
    (ok true)
  )
)

;; Calculate procrastination cost
(define-public (calculate-procrastination-cost
    (candidate-id uint)
    (blocks-delayed uint))
  (let
    (
      (timing (unwrap! (map-get? optimal-timing { candidate-id: candidate-id }) err-not-found))
      (trajectory (unwrap! (map-get? maintenance-trajectories { candidate-id: candidate-id }) err-not-found))
      (penalty (if (> blocks-delayed (- (get max-delay-block timing) (get calculated-at-height timing)))
        ;; Excessive delay - high penalty
        (/ (* (get base-cost trajectory) blocks-delayed) u10)
        ;; Within tolerance - moderate penalty
        (/ (* (get base-cost trajectory) blocks-delayed) u100)))
    )
    ;; Update total procrastination cost
    (var-set total-procrastination-cost (+ (var-get total-procrastination-cost) penalty))
    
    ;; Update timing record
    (map-set optimal-timing
      { candidate-id: candidate-id }
      (merge timing { procrastination-penalty: penalty })
    )
    
    (ok penalty)
  )
)

;; Read-Only Functions

;; Get candidate details
(define-read-only (get-candidate (candidate-id uint))
  (map-get? refactor-candidates { candidate-id: candidate-id })
)

;; Get maintenance trajectory
(define-read-only (get-trajectory (candidate-id uint))
  (map-get? maintenance-trajectories { candidate-id: candidate-id })
)

;; Get rewrite estimate
(define-read-only (get-estimate (candidate-id uint))
  (map-get? rewrite-estimates { candidate-id: candidate-id })
)

;; Get optimal timing
(define-read-only (get-optimal-timing (candidate-id uint))
  (map-get? optimal-timing { candidate-id: candidate-id })
)

;; Get strategy details
(define-read-only (get-strategy
    (candidate-id uint)
    (strategy-id uint))
  (map-get? refactor-strategies { candidate-id: candidate-id, strategy-id: strategy-id })
)

;; Get total candidates
(define-read-only (get-candidate-counter)
  (ok (var-get candidate-counter))
)

;; Get total procrastination cost
(define-read-only (get-procrastination-cost)
  (ok (var-get total-procrastination-cost))
)

;; Compare two strategies
(define-read-only (compare-strategies
    (candidate-id uint)
    (strategy-id-1 uint)
    (strategy-id-2 uint))
  (let
    (
      (strategy-1 (map-get? refactor-strategies { candidate-id: candidate-id, strategy-id: strategy-id-1 }))
      (strategy-2 (map-get? refactor-strategies { candidate-id: candidate-id, strategy-id: strategy-id-2 }))
    )
    (match strategy-1
      s1 (match strategy-2
        s2 (ok {
          strategy-1-score: (- (get benefit-score s1) (get risk-score s1)),
          strategy-2-score: (- (get benefit-score s2) (get risk-score s2)),
          cost-difference: (if (> (get estimated-cost s1) (get estimated-cost s2))
            (- (get estimated-cost s1) (get estimated-cost s2))
            (- (get estimated-cost s2) (get estimated-cost s1)))
        })
        err-not-found)
      err-not-found)
  )
)

;; Private Functions

;; Project future maintenance cost
(define-private (project-future-maintenance
    (base-cost uint)
    (growth-rate uint)
    (acceleration uint)
    (periods uint))
  (let
    (
      ;; Linear projection with acceleration
      (linear-growth (/ (* (* base-cost growth-rate) periods) u10000))
      (acceleration-effect (/ (* linear-growth acceleration) u100))
      (total-projected (+ base-cost (+ linear-growth acceleration-effect)))
    )
    total-projected
  )
)

;; Calculate optimal delay in blocks
(define-private (calculate-optimal-delay
    (current-cost uint)
    (projected-maintenance uint)
    (rewrite-cost uint)
    (growth-rate uint))
  (let
    (
      (cost-difference (if (> projected-maintenance rewrite-cost)
        (- projected-maintenance rewrite-cost)
        u0))
      (daily-savings (/ (* current-cost growth-rate) u10000))
      (optimal-blocks (if (> daily-savings u0)
        (/ cost-difference daily-savings)
        u0))
    )
    optimal-blocks
  )
)
