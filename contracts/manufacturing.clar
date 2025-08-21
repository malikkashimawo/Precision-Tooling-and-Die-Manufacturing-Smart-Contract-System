;; Manufacturing Process Tracking Contract
;; Manages manufacturing processes and production timelines

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-JOB-NOT-FOUND (err u301))
(define-constant ERR-INVALID-INPUT (err u302))
(define-constant ERR-INVALID-STATUS (err u303))

;; Data Variables
(define-data-var next-job-id uint u1)

;; Data Maps
(define-map manufacturing-jobs
  { job-id: uint }
  {
    tool-design-id: uint,
    manufacturer: principal,
    customer: principal,
    priority: uint,
    status: (string-ascii 20),
    start-date: uint,
    estimated-completion: uint,
    actual-completion: (optional uint),
    total-steps: uint,
    completed-steps: uint,
    current-step: (string-ascii 100),
    resources-allocated: (string-ascii 300),
    notes: (string-ascii 500)
  }
)

(define-map process-steps
  { job-id: uint, step-number: uint }
  {
    step-name: (string-ascii 100),
    description: (string-ascii 300),
    estimated-duration: uint,
    actual-duration: (optional uint),
    operator: (optional principal),
    equipment: (string-ascii 200),
    status: (string-ascii 20),
    started-at: (optional uint),
    completed-at: (optional uint)
  }
)

(define-map resource-allocation
  { resource-id: (string-ascii 50) }
  {
    resource-type: (string-ascii 50),
    capacity: uint,
    allocated: uint,
    available: uint,
    maintenance-due: uint
  }
)

;; Private Functions
(define-private (is-authorized-manufacturer (job-id uint) (user principal))
  (let ((job (map-get? manufacturing-jobs { job-id: job-id })))
    (or
      (is-eq user CONTRACT-OWNER)
      (is-eq user (get manufacturer (unwrap-panic job)))
    )
  )
)

(define-private (calculate-progress (completed-steps uint) (total-steps uint))
  (if (> total-steps u0)
    (/ (* completed-steps u100) total-steps)
    u0
  )
)

;; Public Functions
(define-public (create-manufacturing-job (tool-design-id uint) (customer principal) (priority uint) (estimated-completion uint) (total-steps uint))
  (let ((job-id (var-get next-job-id)))
    (asserts! (and (>= priority u1) (<= priority u5)) ERR-INVALID-INPUT)
    (asserts! (> total-steps u0) ERR-INVALID-INPUT)
    (map-set manufacturing-jobs
      { job-id: job-id }
      {
        tool-design-id: tool-design-id,
        manufacturer: tx-sender,
        customer: customer,
        priority: priority,
        status: "queued",
        start-date: block-height,
        estimated-completion: estimated-completion,
        actual-completion: none,
        total-steps: total-steps,
        completed-steps: u0,
        current-step: "Preparation",
        resources-allocated: "",
        notes: ""
      }
    )
    (var-set next-job-id (+ job-id u1))
    (ok job-id)
  )
)

(define-public (add-process-step (job-id uint) (step-number uint) (step-name (string-ascii 100)) (description (string-ascii 300)) (estimated-duration uint) (equipment (string-ascii 200)))
  (begin
    (asserts! (is-authorized-manufacturer job-id tx-sender) ERR-NOT-AUTHORIZED)
    (map-set process-steps
      { job-id: job-id, step-number: step-number }
      {
        step-name: step-name,
        description: description,
        estimated-duration: estimated-duration,
        actual-duration: none,
        operator: none,
        equipment: equipment,
        status: "pending",
        started-at: none,
        completed-at: none
      }
    )
    (ok true)
  )
)

(define-public (start-process-step (job-id uint) (step-number uint) (operator principal))
  (let ((step (unwrap! (map-get? process-steps { job-id: job-id, step-number: step-number }) ERR-INVALID-INPUT)))
    (asserts! (is-authorized-manufacturer job-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status step) "pending") ERR-INVALID-STATUS)
    (map-set process-steps
      { job-id: job-id, step-number: step-number }
      (merge step {
        operator: (some operator),
        status: "in-progress",
        started-at: (some block-height)
      })
    )
    (ok true)
  )
)

(define-public (complete-process-step (job-id uint) (step-number uint) (actual-duration uint))
  (let ((step (unwrap! (map-get? process-steps { job-id: job-id, step-number: step-number }) ERR-INVALID-INPUT))
        (job (unwrap! (map-get? manufacturing-jobs { job-id: job-id }) ERR-JOB-NOT-FOUND)))
    (asserts! (is-authorized-manufacturer job-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status step) "in-progress") ERR-INVALID-STATUS)
    (map-set process-steps
      { job-id: job-id, step-number: step-number }
      (merge step {
        actual-duration: (some actual-duration),
        status: "completed",
        completed-at: (some block-height)
      })
    )
    (let ((new-completed (+ (get completed-steps job) u1)))
      (map-set manufacturing-jobs
        { job-id: job-id }
        (merge job {
          completed-steps: new-completed,
          status: (if (is-eq new-completed (get total-steps job)) "completed" "in-progress")
        })
      )
    )
    (ok true)
  )
)

(define-public (update-job-status (job-id uint) (status (string-ascii 20)) (notes (string-ascii 500)))
  (let ((job (unwrap! (map-get? manufacturing-jobs { job-id: job-id }) ERR-JOB-NOT-FOUND)))
    (asserts! (is-authorized-manufacturer job-id tx-sender) ERR-NOT-AUTHORIZED)
    (map-set manufacturing-jobs
      { job-id: job-id }
      (merge job {
        status: status,
        notes: notes,
        actual-completion: (if (is-eq status "completed") (some block-height) (get actual-completion job))
      })
    )
    (ok true)
  )
)

(define-public (allocate-resource (resource-id (string-ascii 50)) (resource-type (string-ascii 50)) (capacity uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set resource-allocation
      { resource-id: resource-id }
      {
        resource-type: resource-type,
        capacity: capacity,
        allocated: u0,
        available: capacity,
        maintenance-due: (+ block-height u1000)
      }
    )
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-manufacturing-job (job-id uint))
  (ok (map-get? manufacturing-jobs { job-id: job-id }))
)

(define-read-only (get-process-step (job-id uint) (step-number uint))
  (ok (map-get? process-steps { job-id: job-id, step-number: step-number }))
)

(define-read-only (get-job-progress (job-id uint))
  (let ((job (map-get? manufacturing-jobs { job-id: job-id })))
    (match job
      some-job (ok (calculate-progress (get completed-steps some-job) (get total-steps some-job)))
      (err ERR-JOB-NOT-FOUND)
    )
  )
)

(define-read-only (get-resource-status (resource-id (string-ascii 50)))
  (ok (map-get? resource-allocation { resource-id: resource-id }))
)
