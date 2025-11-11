;; title: lockout-tagout-manager
;; version: 1.0.0
;; summary: Document isolation procedures, track equipment lockouts, verify authorized personnel, conduct audits, and ensure worker safety
;; description: A comprehensive smart contract for managing industrial lockout/tagout (LOTO) compliance,
;;              including energy isolation procedures, equipment lockout tracking, personnel authorization,
;;              and safety audit management per OSHA 29 CFR 1910.147

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-equipment-locked (err u105))
(define-constant err-not-locked (err u106))
(define-constant err-not-authorized (err u107))

;; Authorization levels
(define-constant auth-level-none u0)
(define-constant auth-level-employee u1)
(define-constant auth-level-supervisor u2)
(define-constant auth-level-manager u3)

;; Lockout status codes
(define-constant status-available u1)
(define-constant status-locked-out u2)
(define-constant status-under-maintenance u3)
(define-constant status-re-energizing u4)

;; Audit status codes
(define-constant audit-pending u1)
(define-constant audit-in-progress u2)
(define-constant audit-completed u3)
(define-constant audit-failed u4)

;; Energy source types
(define-constant energy-electrical u1)
(define-constant energy-mechanical u2)
(define-constant energy-hydraulic u3)
(define-constant energy-pneumatic u4)
(define-constant energy-thermal u5)
(define-constant energy-chemical u6)

;; Data Variables
(define-data-var procedure-nonce uint u0)
(define-data-var equipment-nonce uint u0)
(define-data-var lockout-nonce uint u0)
(define-data-var audit-nonce uint u0)

;; Data Maps

;; Isolation Procedures - Equipment-specific energy isolation instructions
(define-map isolation-procedures
  { procedure-id: uint }
  {
    equipment-type: (string-ascii 128),
    energy-sources: (list 10 uint),
    isolation-steps: (string-ascii 512),
    verification-method: (string-ascii 256),
    required-auth-level: uint,
    created-by: principal,
    created-at: uint,
    updated-at: uint
  }
)

;; Equipment Registry - All equipment requiring LOTO procedures
(define-map equipment-registry
  { equipment-id: uint }
  {
    equipment-name: (string-ascii 128),
    location: (string-ascii 128),
    procedure-id: uint,
    current-status: uint,
    last-lockout-date: uint,
    lockout-count: uint
  }
)

;; Active Lockouts - Currently locked-out equipment
(define-map active-lockouts
  { lockout-id: uint }
  {
    equipment-id: uint,
    locked-by: principal,
    lock-device-id: (string-ascii 64),
    lockout-start: uint,
    planned-duration: uint,
    maintenance-description: (string-ascii 256),
    isolation-verified: bool,
    group-lockout: bool,
    additional-workers: (list 10 principal)
  }
)

;; Personnel Authorizations - Worker training and authorization levels
(define-map personnel-authorizations
  { worker: principal }
  {
    authorization-level: uint,
    training-date: uint,
    certification-expiry: uint,
    authorized-by: principal,
    active: bool
  }
)

;; Audit Records - Periodic LOTO compliance audits
(define-map audit-records
  { audit-id: uint }
  {
    auditor: principal,
    audit-date: uint,
    equipment-audited: (list 20 uint),
    violations-found: uint,
    corrective-actions: (string-ascii 512),
    status: uint,
    next-audit-date: uint
  }
)

;; Violation Tracking - Safety violations and incidents
(define-map violation-records
  { violation-id: uint }
  {
    equipment-id: uint,
    violator: (optional principal),
    violation-type: (string-ascii 128),
    severity: uint,
    reported-by: principal,
    reported-at: uint,
    resolved: bool
  }
)

;; Equipment to Active Lockout mapping
(define-map equipment-lockout-map
  { equipment-id: uint }
  { lockout-id: uint }
)

;; Private Functions

(define-private (is-authorized (worker principal) (required-level uint))
  (let
    (
      (auth (map-get? personnel-authorizations { worker: worker }))
    )
    (match auth
      authorization
        (and
          (get active authorization)
          (>= (get authorization-level authorization) required-level)
          (> (get certification-expiry authorization) stacks-block-height)
        )
      false
    )
  )
)

(define-private (is-equipment-available (equipment-id uint))
  (let
    (
      (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) false))
    )
    (is-eq (get current-status equipment) status-available)
  )
)

(define-private (increment-procedure-nonce)
  (let ((current-nonce (var-get procedure-nonce)))
    (var-set procedure-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-equipment-nonce)
  (let ((current-nonce (var-get equipment-nonce)))
    (var-set equipment-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-lockout-nonce)
  (let ((current-nonce (var-get lockout-nonce)))
    (var-set lockout-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-audit-nonce)
  (let ((current-nonce (var-get audit-nonce)))
    (var-set audit-nonce (+ current-nonce u1))
    current-nonce
  )
)

;; Public Functions

;; Create isolation procedure for equipment type
(define-public (create-isolation-procedure
    (equipment-type (string-ascii 128))
    (energy-sources (list 10 uint))
    (isolation-steps (string-ascii 512))
    (verification-method (string-ascii 256))
    (required-auth-level uint)
  )
  (let
    (
      (procedure-id (increment-procedure-nonce))
    )
    (asserts! (is-authorized tx-sender auth-level-manager) err-unauthorized)
    (map-set isolation-procedures
      { procedure-id: procedure-id }
      {
        equipment-type: equipment-type,
        energy-sources: energy-sources,
        isolation-steps: isolation-steps,
        verification-method: verification-method,
        required-auth-level: required-auth-level,
        created-by: tx-sender,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    (ok procedure-id)
  )
)

;; Register new equipment in the system
(define-public (register-equipment
    (equipment-name (string-ascii 128))
    (location (string-ascii 128))
    (procedure-id uint)
  )
  (let
    (
      (equipment-id (increment-equipment-nonce))
      (procedure (unwrap! (map-get? isolation-procedures { procedure-id: procedure-id }) err-not-found))
    )
    (asserts! (is-authorized tx-sender auth-level-supervisor) err-unauthorized)
    (map-set equipment-registry
      { equipment-id: equipment-id }
      {
        equipment-name: equipment-name,
        location: location,
        procedure-id: procedure-id,
        current-status: status-available,
        last-lockout-date: u0,
        lockout-count: u0
      }
    )
    (ok equipment-id)
  )
)

;; Authorize personnel for LOTO procedures
(define-public (authorize-personnel
    (worker principal)
    (authorization-level uint)
    (training-date uint)
    (certification-expiry uint)
  )
  (begin
    (asserts! (is-authorized tx-sender auth-level-supervisor) err-unauthorized)
    (asserts! (<= authorization-level auth-level-supervisor) err-invalid-input)
    (map-set personnel-authorizations
      { worker: worker }
      {
        authorization-level: authorization-level,
        training-date: training-date,
        certification-expiry: certification-expiry,
        authorized-by: tx-sender,
        active: true
      }
    )
    (ok true)
  )
)

;; Apply lockout to equipment
(define-public (apply-lockout
    (equipment-id uint)
    (lock-device-id (string-ascii 64))
    (planned-duration uint)
    (maintenance-description (string-ascii 256))
    (group-lockout bool)
    (additional-workers (list 10 principal))
  )
  (let
    (
      (lockout-id (increment-lockout-nonce))
      (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) err-not-found))
      (procedure (unwrap! (map-get? isolation-procedures { procedure-id: (get procedure-id equipment) }) err-not-found))
    )
    (asserts! (is-equipment-available equipment-id) err-equipment-locked)
    (asserts! (is-authorized tx-sender (get required-auth-level procedure)) err-not-authorized)
    
    ;; Create lockout record
    (map-set active-lockouts
      { lockout-id: lockout-id }
      {
        equipment-id: equipment-id,
        locked-by: tx-sender,
        lock-device-id: lock-device-id,
        lockout-start: stacks-block-height,
        planned-duration: planned-duration,
        maintenance-description: maintenance-description,
        isolation-verified: false,
        group-lockout: group-lockout,
        additional-workers: additional-workers
      }
    )
    
    ;; Update equipment status
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment {
        current-status: status-locked-out,
        last-lockout-date: stacks-block-height,
        lockout-count: (+ (get lockout-count equipment) u1)
      })
    )
    
    ;; Map equipment to lockout
    (map-set equipment-lockout-map
      { equipment-id: equipment-id }
      { lockout-id: lockout-id }
    )
    
    (ok lockout-id)
  )
)

;; Verify energy isolation
(define-public (verify-isolation (lockout-id uint))
  (let
    (
      (lockout (unwrap! (map-get? active-lockouts { lockout-id: lockout-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get locked-by lockout)) err-unauthorized)
    (map-set active-lockouts
      { lockout-id: lockout-id }
      (merge lockout { isolation-verified: true })
    )
    (ok true)
  )
)

;; Remove lockout and re-energize equipment
(define-public (remove-lockout (lockout-id uint))
  (let
    (
      (lockout (unwrap! (map-get? active-lockouts { lockout-id: lockout-id }) err-not-found))
      (equipment-id (get equipment-id lockout))
      (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get locked-by lockout)) err-unauthorized)
    (asserts! (get isolation-verified lockout) err-invalid-input)
    
    ;; Update equipment status
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment { current-status: status-available })
    )
    
    ;; Remove lockout mapping
    (map-delete equipment-lockout-map { equipment-id: equipment-id })
    (map-delete active-lockouts { lockout-id: lockout-id })
    
    (ok true)
  )
)

;; Conduct LOTO compliance audit
(define-public (conduct-audit
    (equipment-audited (list 20 uint))
    (violations-found uint)
    (corrective-actions (string-ascii 512))
    (next-audit-date uint)
  )
  (let
    (
      (audit-id (increment-audit-nonce))
    )
    (asserts! (is-authorized tx-sender auth-level-supervisor) err-unauthorized)
    (map-set audit-records
      { audit-id: audit-id }
      {
        auditor: tx-sender,
        audit-date: stacks-block-height,
        equipment-audited: equipment-audited,
        violations-found: violations-found,
        corrective-actions: corrective-actions,
        status: audit-completed,
        next-audit-date: next-audit-date
      }
    )
    (ok audit-id)
  )
)

;; Revoke personnel authorization
(define-public (revoke-authorization (worker principal))
  (let
    (
      (auth (unwrap! (map-get? personnel-authorizations { worker: worker }) err-not-found))
    )
    (asserts! (is-authorized tx-sender auth-level-supervisor) err-unauthorized)
    (map-set personnel-authorizations
      { worker: worker }
      (merge auth { active: false })
    )
    (ok true)
  )
)

;; Update equipment status
(define-public (update-equipment-status (equipment-id uint) (new-status uint))
  (let
    (
      (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-authorized tx-sender auth-level-supervisor) err-unauthorized)
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment { current-status: new-status })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get isolation procedure details
(define-read-only (get-isolation-procedure (procedure-id uint))
  (map-get? isolation-procedures { procedure-id: procedure-id })
)

;; Get equipment details
(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment-registry { equipment-id: equipment-id })
)

;; Get active lockout details
(define-read-only (get-lockout (lockout-id uint))
  (map-get? active-lockouts { lockout-id: lockout-id })
)

;; Get personnel authorization details
(define-read-only (get-personnel-auth (worker principal))
  (map-get? personnel-authorizations { worker: worker })
)

;; Get audit record
(define-read-only (get-audit-record (audit-id uint))
  (map-get? audit-records { audit-id: audit-id })
)

;; Check if equipment is available
(define-read-only (check-equipment-availability (equipment-id uint))
  (ok (is-equipment-available equipment-id))
)

;; Check if worker is authorized
(define-read-only (check-authorization (worker principal) (required-level uint))
  (ok (is-authorized worker required-level))
)

;; Get equipment lockout ID
(define-read-only (get-equipment-lockout (equipment-id uint))
  (map-get? equipment-lockout-map { equipment-id: equipment-id })
)

;; Get current nonces
(define-read-only (get-procedure-nonce)
  (ok (var-get procedure-nonce))
)

(define-read-only (get-equipment-nonce)
  (ok (var-get equipment-nonce))
)

(define-read-only (get-lockout-nonce)
  (ok (var-get lockout-nonce))
)

(define-read-only (get-audit-nonce)
  (ok (var-get audit-nonce))
)

