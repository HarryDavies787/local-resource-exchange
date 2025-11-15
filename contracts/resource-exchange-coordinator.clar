;; Resource Exchange Coordinator
;; Manages community resource sharing, skill bartering, and non-monetary exchange systems

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-not-available (err u104))
(define-constant err-invalid-value (err u105))
(define-constant err-exchange-closed (err u106))

;; Resource categories
(define-constant category-goods u1)
(define-constant category-services u2)
(define-constant category-skills u3)
(define-constant category-space u4)

;; Exchange status
(define-constant status-open u1)
(define-constant status-accepted u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var resource-count uint u0)
(define-data-var exchange-count uint u0)
(define-data-var user-count uint u0)
(define-data-var total-exchanges-completed uint u0)

;; Data Maps
(define-map users
  principal
  {
    reputation-score: uint,
    resources-offered: uint,
    exchanges-completed: uint,
    exchanges-cancelled: uint,
    joined-at: uint
  }
)

(define-map resources
  uint
  {
    owner: principal,
    title: (string-ascii 100),
    description: (string-ascii 200),
    category: uint,
    value-points: uint,
    is-available: bool,
    listed-at: uint
  }
)

(define-map skills
  { user: principal, skill-id: uint }
  {
    skill-name: (string-ascii 50),
    proficiency-level: uint,
    hours-available: uint,
    verification-count: uint
  }
)

(define-map exchanges
  uint
  {
    proposer: principal,
    responder: principal,
    offered-resource: uint,
    requested-resource: (optional uint),
    requested-skill: (optional (string-ascii 50)),
    status: uint,
    value-exchanged: uint,
    created-at: uint,
    completed-at: (optional uint)
  }
)

(define-map user-resources
  principal
  (list 100 uint)
)

(define-map exchange-ratings
  { exchange-id: uint, rater: principal }
  uint
)

;; Private Functions
(define-private (is-user (user principal))
  (is-some (map-get? users user))
)

(define-private (is-resource-owner (resource-id uint) (user principal))
  (match (map-get? resources resource-id)
    resource (is-eq (get owner resource) user)
    false
  )
)

(define-private (calculate-reputation (completed uint) (cancelled uint))
  (let
    (
      (base-score u100)
      (completion-bonus (* completed u10))
      (cancellation-penalty (* cancelled u5))
    )
    (if (> cancellation-penalty base-score)
      u0
      (+ base-score (- completion-bonus cancellation-penalty))
    )
  )
)

;; Public Functions - User Management
(define-public (register-user)
  (begin
    (asserts! (not (is-user tx-sender)) err-already-exists)
    
    (map-set users tx-sender {
      reputation-score: u100,
      resources-offered: u0,
      exchanges-completed: u0,
      exchanges-cancelled: u0,
      joined-at: stacks-block-height
    })
    
    (map-set user-resources tx-sender (list))
    (var-set user-count (+ (var-get user-count) u1))
    (ok true)
  )
)

;; Public Functions - Resource Management
(define-public (list-resource
    (title (string-ascii 100))
    (description (string-ascii 200))
    (category uint)
    (value-points uint)
  )
  (let
    (
      (user-data (unwrap! (map-get? users tx-sender) err-not-found))
      (new-resource-id (+ (var-get resource-count) u1))
      (current-resources (default-to (list) (map-get? user-resources tx-sender)))
    )
    (asserts! (and (>= category u1) (<= category u4)) err-invalid-value)
    (asserts! (> value-points u0) err-invalid-value)
    
    (map-set resources new-resource-id {
      owner: tx-sender,
      title: title,
      description: description,
      category: category,
      value-points: value-points,
      is-available: true,
      listed-at: stacks-block-height
    })
    
    (map-set user-resources tx-sender 
      (unwrap-panic (as-max-len? (append current-resources new-resource-id) u100))
    )
    
    (map-set users tx-sender (merge user-data {
      resources-offered: (+ (get resources-offered user-data) u1)
    }))
    
    (var-set resource-count new-resource-id)
    (ok new-resource-id)
  )
)

(define-public (update-resource-availability (resource-id uint) (available bool))
  (let
    (
      (resource-data (unwrap! (map-get? resources resource-id) err-not-found))
    )
    (asserts! (is-resource-owner resource-id tx-sender) err-unauthorized)
    
    (map-set resources resource-id (merge resource-data {
      is-available: available
    }))
    
    (ok true)
  )
)

;; Public Functions - Skill Management
(define-public (register-skill
    (skill-id uint)
    (skill-name (string-ascii 50))
    (proficiency-level uint)
    (hours-available uint)
  )
  (begin
    (asserts! (is-user tx-sender) err-not-found)
    (asserts! (and (>= proficiency-level u1) (<= proficiency-level u5)) err-invalid-value)
    
    (map-set skills { user: tx-sender, skill-id: skill-id } {
      skill-name: skill-name,
      proficiency-level: proficiency-level,
      hours-available: hours-available,
      verification-count: u0
    })
    
    (ok true)
  )
)

(define-public (verify-skill (user principal) (skill-id uint))
  (let
    (
      (skill-data (unwrap! (map-get? skills { user: user, skill-id: skill-id }) err-not-found))
    )
    (asserts! (is-user tx-sender) err-not-found)
    
    (map-set skills { user: user, skill-id: skill-id } (merge skill-data {
      verification-count: (+ (get verification-count skill-data) u1)
    }))
    
    (ok true)
  )
)

;; Public Functions - Exchange Management
(define-public (propose-exchange
    (offered-resource uint)
    (requested-resource (optional uint))
    (requested-skill (optional (string-ascii 50)))
  )
  (let
    (
      (resource-data (unwrap! (map-get? resources offered-resource) err-not-found))
      (new-exchange-id (+ (var-get exchange-count) u1))
    )
    (asserts! (is-resource-owner offered-resource tx-sender) err-unauthorized)
    (asserts! (get is-available resource-data) err-not-available)
    
    (map-set exchanges new-exchange-id {
      proposer: tx-sender,
      responder: tx-sender,
      offered-resource: offered-resource,
      requested-resource: requested-resource,
      requested-skill: requested-skill,
      status: status-open,
      value-exchanged: (get value-points resource-data),
      created-at: stacks-block-height,
      completed-at: none
    })
    
    (map-set resources offered-resource (merge resource-data {
      is-available: false
    }))
    
    (var-set exchange-count new-exchange-id)
    (ok new-exchange-id)
  )
)

(define-public (accept-exchange (exchange-id uint))
  (let
    (
      (exchange-data (unwrap! (map-get? exchanges exchange-id) err-not-found))
    )
    (asserts! (is-user tx-sender) err-not-found)
    (asserts! (is-eq (get status exchange-data) status-open) err-exchange-closed)
    (asserts! (not (is-eq (get proposer exchange-data) tx-sender)) err-unauthorized)
    
    (map-set exchanges exchange-id (merge exchange-data {
      responder: tx-sender,
      status: status-accepted
    }))
    
    (ok true)
  )
)

(define-public (complete-exchange (exchange-id uint))
  (let
    (
      (exchange-data (unwrap! (map-get? exchanges exchange-id) err-not-found))
      (proposer-data (unwrap! (map-get? users (get proposer exchange-data)) err-not-found))
      (responder-data (unwrap! (map-get? users (get responder exchange-data)) err-not-found))
    )
    (asserts! (or 
      (is-eq tx-sender (get proposer exchange-data))
      (is-eq tx-sender (get responder exchange-data))
    ) err-unauthorized)
    (asserts! (is-eq (get status exchange-data) status-accepted) err-invalid-value)
    
    (map-set exchanges exchange-id (merge exchange-data {
      status: status-completed,
      completed-at: (some stacks-block-height)
    }))
    
    ;; Update proposer stats
    (map-set users (get proposer exchange-data) (merge proposer-data {
      exchanges-completed: (+ (get exchanges-completed proposer-data) u1),
      reputation-score: (calculate-reputation
        (+ (get exchanges-completed proposer-data) u1)
        (get exchanges-cancelled proposer-data)
      )
    }))
    
    ;; Update responder stats
    (map-set users (get responder exchange-data) (merge responder-data {
      exchanges-completed: (+ (get exchanges-completed responder-data) u1),
      reputation-score: (calculate-reputation
        (+ (get exchanges-completed responder-data) u1)
        (get exchanges-cancelled responder-data)
      )
    }))
    
    (var-set total-exchanges-completed (+ (var-get total-exchanges-completed) u1))
    (ok true)
  )
)

(define-public (rate-exchange (exchange-id uint) (rating uint))
  (let
    (
      (exchange-data (unwrap! (map-get? exchanges exchange-id) err-not-found))
    )
    (asserts! (or
      (is-eq tx-sender (get proposer exchange-data))
      (is-eq tx-sender (get responder exchange-data))
    ) err-unauthorized)
    (asserts! (is-eq (get status exchange-data) status-completed) err-invalid-value)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-value)
    
    (map-set exchange-ratings { exchange-id: exchange-id, rater: tx-sender } rating)
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-user (user principal))
  (map-get? users user)
)

(define-read-only (get-resource (resource-id uint))
  (map-get? resources resource-id)
)

(define-read-only (get-skill (user principal) (skill-id uint))
  (map-get? skills { user: user, skill-id: skill-id })
)

(define-read-only (get-exchange (exchange-id uint))
  (map-get? exchanges exchange-id)
)

(define-read-only (get-user-resources (user principal))
  (default-to (list) (map-get? user-resources user))
)

(define-read-only (get-exchange-rating (exchange-id uint) (rater principal))
  (map-get? exchange-ratings { exchange-id: exchange-id, rater: rater })
)

(define-read-only (get-total-users)
  (var-get user-count)
)

(define-read-only (get-total-resources)
  (var-get resource-count)
)

(define-read-only (get-total-exchanges-completed)
  (var-get total-exchanges-completed)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: resource-exchange-coordinator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

