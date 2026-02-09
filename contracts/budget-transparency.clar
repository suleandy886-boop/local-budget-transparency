;; Local Government Budget Transparency Dashboard
;; A smart contract for tracking and managing municipal spending with full public accountability

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-department-not-found (err u102))
(define-constant err-insufficient-budget (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-transaction-not-found (err u105))
(define-constant err-vendor-not-approved (err u106))
(define-constant err-department-exists (err u107))
(define-constant err-fiscal-year-invalid (err u108))
(define-constant err-invalid-category (err u109))

;; Data Variables
(define-data-var transaction-counter uint u0)
(define-data-var department-counter uint u0)
(define-data-var vendor-counter uint u0)
(define-data-var current-fiscal-year uint u2024)

;; Data Maps

;; Department registry with budget allocations
(define-map departments
  { department-id: uint }
  {
    name: (string-ascii 100),
    budget-allocated: uint,
    budget-spent: uint,
    fiscal-year: uint,
    head-official: principal,
    active: bool
  }
)

;; Transaction records for all spending
(define-map transactions
  { transaction-id: uint }
  {
    department-id: uint,
    amount: uint,
    recipient: principal,
    vendor-id: uint,
    category: (string-ascii 50),
    description: (string-ascii 500),
    authorized-by: principal,
    block-height: uint,
    fiscal-year: uint,
    approved: bool
  }
)

;; Vendor registry for approved contractors
(define-map vendors
  { vendor-id: uint }
  {
    name: (string-ascii 100),
    vendor-address: principal,
    registration-number: (string-ascii 50),
    approved: bool,
    total-contracts: uint,
    total-received: uint
  }
)

;; Authorization mapping for officials who can approve spending
(define-map authorized-officials
  { official: principal }
  { authorized: bool, department-id: uint }
)

;; Fiscal year budget summaries
(define-map fiscal-year-summary
  { fiscal-year: uint }
  {
    total-budget: uint,
    total-spent: uint,
    total-transactions: uint,
    departments-count: uint
  }
)

;; Category-based spending tracking
(define-map category-spending
  { fiscal-year: uint, category: (string-ascii 50) }
  { total-spent: uint, transaction-count: uint }
)

;; Public Read Functions

;; Get department details
(define-read-only (get-department (department-id uint))
  (map-get? departments { department-id: department-id })
)

;; Get transaction details
(define-read-only (get-transaction (transaction-id uint))
  (map-get? transactions { transaction-id: transaction-id })
)

;; Get vendor details
(define-read-only (get-vendor (vendor-id uint))
  (map-get? vendors { vendor-id: vendor-id })
)

;; Check if official is authorized
(define-read-only (is-authorized-official (official principal))
  (default-to false
    (get authorized (map-get? authorized-officials { official: official }))
  )
)

;; Get fiscal year summary
(define-read-only (get-fiscal-summary (fiscal-year uint))
  (map-get? fiscal-year-summary { fiscal-year: fiscal-year })
)

;; Get category spending for a fiscal year
(define-read-only (get-category-spending (fiscal-year uint) (category (string-ascii 50)))
  (map-get? category-spending { fiscal-year: fiscal-year, category: category })
)

;; Calculate remaining budget for a department
(define-read-only (get-remaining-budget (department-id uint))
  (match (map-get? departments { department-id: department-id })
    dept (ok (- (get budget-allocated dept) (get budget-spent dept)))
    err-department-not-found
  )
)

;; Get total spending for a department
(define-read-only (get-department-spending (department-id uint))
  (match (map-get? departments { department-id: department-id })
    dept (ok (get budget-spent dept))
    err-department-not-found
  )
)

;; Check budget compliance (returns true if within budget)
(define-read-only (check-budget-compliance (department-id uint))
  (match (map-get? departments { department-id: department-id })
    dept (ok (<= (get budget-spent dept) (get budget-allocated dept)))
    err-department-not-found
  )
)

;; Get current transaction counter
(define-read-only (get-transaction-count)
  (ok (var-get transaction-counter))
)

;; Get current department counter
(define-read-only (get-department-count)
  (ok (var-get department-counter))
)

;; Get current vendor counter
(define-read-only (get-vendor-count)
  (ok (var-get vendor-counter))
)

;; Get current fiscal year
(define-read-only (get-current-fiscal-year)
  (ok (var-get current-fiscal-year))
)

;; Administrative Functions

;; Register a new department
(define-public (register-department
    (name (string-ascii 100))
    (budget-allocated uint)
    (head-official principal)
  )
  (let
    (
      (new-dept-id (+ (var-get department-counter) u1))
      (current-year (var-get current-fiscal-year))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> budget-allocated u0) err-invalid-amount)
    
    (map-set departments
      { department-id: new-dept-id }
      {
        name: name,
        budget-allocated: budget-allocated,
        budget-spent: u0,
        fiscal-year: current-year,
        head-official: head-official,
        active: true
      }
    )
    
    ;; Update fiscal year summary
    (match (map-get? fiscal-year-summary { fiscal-year: current-year })
      summary
        (map-set fiscal-year-summary
          { fiscal-year: current-year }
          {
            total-budget: (+ (get total-budget summary) budget-allocated),
            total-spent: (get total-spent summary),
            total-transactions: (get total-transactions summary),
            departments-count: (+ (get departments-count summary) u1)
          }
        )
      (map-set fiscal-year-summary
        { fiscal-year: current-year }
        {
          total-budget: budget-allocated,
          total-spent: u0,
          total-transactions: u0,
          departments-count: u1
        }
      )
    )
    
    (var-set department-counter new-dept-id)
    (ok new-dept-id)
  )
)

;; Update department budget allocation
(define-public (update-department-budget
    (department-id uint)
    (new-budget uint)
  )
  (let
    (
      (dept (unwrap! (map-get? departments { department-id: department-id }) err-department-not-found))
      (old-budget (get budget-allocated dept))
      (current-year (var-get current-fiscal-year))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-budget u0) err-invalid-amount)
    (asserts! (>= new-budget (get budget-spent dept)) err-insufficient-budget)
    
    (map-set departments
      { department-id: department-id }
      (merge dept { budget-allocated: new-budget })
    )
    
    ;; Update fiscal year summary
    (match (map-get? fiscal-year-summary { fiscal-year: current-year })
      summary
        (begin
          (map-set fiscal-year-summary
            { fiscal-year: current-year }
            {
              total-budget: (+ (- (get total-budget summary) old-budget) new-budget),
              total-spent: (get total-spent summary),
              total-transactions: (get total-transactions summary),
              departments-count: (get departments-count summary)
            }
          )
          true
        )
      false
    )
    
    (ok true)
  )
)

;; Register an approved vendor
(define-public (register-vendor
    (name (string-ascii 100))
    (vendor-address principal)
    (registration-number (string-ascii 50))
  )
  (let
    (
      (new-vendor-id (+ (var-get vendor-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set vendors
      { vendor-id: new-vendor-id }
      {
        name: name,
        vendor-address: vendor-address,
        registration-number: registration-number,
        approved: true,
        total-contracts: u0,
        total-received: u0
      }
    )
    
    (var-set vendor-counter new-vendor-id)
    (ok new-vendor-id)
  )
)

;; Authorize an official to approve spending
(define-public (authorize-official
    (official principal)
    (department-id uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? departments { department-id: department-id })) err-department-not-found)
    
    (map-set authorized-officials
      { official: official }
      { authorized: true, department-id: department-id }
    )
    (ok true)
  )
)

;; Revoke official authorization
(define-public (revoke-official (official principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (match (map-get? authorized-officials { official: official })
      auth-data
        (begin
          (map-set authorized-officials
            { official: official }
            (merge auth-data { authorized: false })
          )
          (ok true)
        )
      err-not-authorized
    )
  )
)

;; Set current fiscal year
(define-public (set-fiscal-year (new-year uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-year u2020) err-fiscal-year-invalid)
    (var-set current-fiscal-year new-year)
    (ok true)
  )
)

;; Core Spending Functions

;; Record a spending transaction
(define-public (record-spending
    (department-id uint)
    (amount uint)
    (recipient principal)
    (vendor-id uint)
    (category (string-ascii 50))
    (description (string-ascii 500))
  )
  (let
    (
      (new-tx-id (+ (var-get transaction-counter) u1))
      (dept (unwrap! (map-get? departments { department-id: department-id }) err-department-not-found))
      (vendor (unwrap! (map-get? vendors { vendor-id: vendor-id }) err-vendor-not-approved))
      (auth-info (unwrap! (map-get? authorized-officials { official: tx-sender }) err-not-authorized))
      (new-spent (+ (get budget-spent dept) amount))
      (current-year (var-get current-fiscal-year))
    )
    ;; Validations
    (asserts! (get authorized auth-info) err-not-authorized)
    (asserts! (is-eq (get department-id auth-info) department-id) err-not-authorized)
    (asserts! (get active dept) err-department-not-found)
    (asserts! (get approved vendor) err-vendor-not-approved)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= new-spent (get budget-allocated dept)) err-insufficient-budget)
    
    ;; Record transaction
    (map-set transactions
      { transaction-id: new-tx-id }
      {
        department-id: department-id,
        amount: amount,
        recipient: recipient,
        vendor-id: vendor-id,
        category: category,
        description: description,
        authorized-by: tx-sender,
        block-height: stacks-block-height,
        fiscal-year: current-year,
        approved: true
      }
    )
    
    ;; Update department spending
    (map-set departments
      { department-id: department-id }
      (merge dept { budget-spent: new-spent })
    )
    
    ;; Update vendor statistics
    (map-set vendors
      { vendor-id: vendor-id }
      {
        name: (get name vendor),
        vendor-address: (get vendor-address vendor),
        registration-number: (get registration-number vendor),
        approved: (get approved vendor),
        total-contracts: (+ (get total-contracts vendor) u1),
        total-received: (+ (get total-received vendor) amount)
      }
    )
    
    ;; Update fiscal year summary
    (match (map-get? fiscal-year-summary { fiscal-year: current-year })
      summary
        (begin
          (map-set fiscal-year-summary
            { fiscal-year: current-year }
            {
              total-budget: (get total-budget summary),
              total-spent: (+ (get total-spent summary) amount),
              total-transactions: (+ (get total-transactions summary) u1),
              departments-count: (get departments-count summary)
            }
          )
          true
        )
      false
    )
    
    ;; Update category spending
    (match (map-get? category-spending { fiscal-year: current-year, category: category })
      cat-data
        (map-set category-spending
          { fiscal-year: current-year, category: category }
          {
            total-spent: (+ (get total-spent cat-data) amount),
            transaction-count: (+ (get transaction-count cat-data) u1)
          }
        )
      (map-set category-spending
        { fiscal-year: current-year, category: category }
        {
          total-spent: amount,
          transaction-count: u1
        }
      )
    )
    
    (var-set transaction-counter new-tx-id)
    (ok new-tx-id)
  )
)

;; Deactivate a department (for fiscal year end or restructuring)
(define-public (deactivate-department (department-id uint))
  (let
    (
      (dept (unwrap! (map-get? departments { department-id: department-id }) err-department-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set departments
      { department-id: department-id }
      (merge dept { active: false })
    )
    (ok true)
  )
)

;; Revoke vendor approval
(define-public (revoke-vendor (vendor-id uint))
  (let
    (
      (vendor (unwrap! (map-get? vendors { vendor-id: vendor-id }) err-vendor-not-approved))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set vendors
      { vendor-id: vendor-id }
      (merge vendor { approved: false })
    )
    (ok true)
  )
)

;; title: budget-transparency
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

