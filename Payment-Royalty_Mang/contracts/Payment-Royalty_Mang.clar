;; Payment and Royalty Management Smart Contract
;; This contract manages payments and automatic royalty distributions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INVALID-PERCENTAGE (err u103))
(define-constant ERR-UNAUTHORIZED (err u104))
(define-constant ERR-ALREADY-EXISTS (err u105))
(define-constant ERR-INVALID-AMOUNT (err u106))
(define-constant MAX-RECIPIENTS u5)

;; Data Variables
(define-data-var contract-balance uint u0)
(define-data-var total-payments uint u0)
(define-data-var total-royalties-paid uint u0)
(define-data-var payment-id-counter uint u0)
(define-data-var transaction-counter uint u0)

;; Data Maps
(define-map royalty-recipients 
  { recipient: principal }
  { 
    percentage: uint, ;; Percentage in basis points (1% = 100)
    total-earned: uint,
    active: bool
  }
)

(define-map payments 
  { payment-id: uint }
  {
    payer: principal,
    amount: uint,
    recipient: principal,
    royalties-distributed: bool,
    transaction-number: uint
  }
)

(define-map user-balances 
  { user: principal }
  { balance: uint }
)

;; Fixed recipient slots for royalty distribution (max 5 recipients)
(define-map recipient-slot-0 { key: uint } { recipient: (optional principal) })
(define-map recipient-slot-1 { key: uint } { recipient: (optional principal) })
(define-map recipient-slot-2 { key: uint } { recipient: (optional principal) })
(define-map recipient-slot-3 { key: uint } { recipient: (optional principal) })
(define-map recipient-slot-4 { key: uint } { recipient: (optional principal) })

;; Private Functions

;; Calculate royalty amount
(define-private (calculate-royalty (amount uint) (percentage uint))
  (/ (* amount percentage) u10000)
)

;; Public Functions

;; Add royalty recipient (only contract owner) - uses simple sequential assignment
(define-public (add-royalty-recipient (recipient principal) (percentage uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= percentage u10000) ERR-INVALID-PERCENTAGE) ;; Max 100%
    (asserts! (is-none (map-get? royalty-recipients { recipient: recipient })) ERR-ALREADY-EXISTS)
    
    ;; Add recipient to royalty map
    (map-set royalty-recipients 
      { recipient: recipient }
      {
        percentage: percentage,
        total-earned: u0,
        active: true
      }
    )
    
    ;; Try to assign to first available slot
    (if (is-none (get recipient (default-to { recipient: none } (map-get? recipient-slot-0 { key: u0 }))))
      (map-set recipient-slot-0 { key: u0 } { recipient: (some recipient) })
      (if (is-none (get recipient (default-to { recipient: none } (map-get? recipient-slot-1 { key: u0 }))))
        (map-set recipient-slot-1 { key: u0 } { recipient: (some recipient) })
        (if (is-none (get recipient (default-to { recipient: none } (map-get? recipient-slot-2 { key: u0 }))))
          (map-set recipient-slot-2 { key: u0 } { recipient: (some recipient) })
          (if (is-none (get recipient (default-to { recipient: none } (map-get? recipient-slot-3 { key: u0 }))))
            (map-set recipient-slot-3 { key: u0 } { recipient: (some recipient) })
            (map-set recipient-slot-4 { key: u0 } { recipient: (some recipient) })
          )
        )
      )
    )
    
    (ok true)
  )
)

;; Update royalty recipient percentage (only contract owner)
(define-public (update-royalty-percentage (recipient principal) (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= new-percentage u10000) ERR-INVALID-PERCENTAGE)
    
    (let ((recipient-data (unwrap! (map-get? royalty-recipients { recipient: recipient }) ERR-NOT-FOUND)))
      (map-set royalty-recipients 
        { recipient: recipient }
        (merge recipient-data { percentage: new-percentage })
      )
      (ok true)
    )
  )
)

;; Deactivate royalty recipient (only contract owner)
(define-public (deactivate-recipient (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let ((recipient-data (unwrap! (map-get? royalty-recipients { recipient: recipient }) ERR-NOT-FOUND)))
      ;; Deactivate in royalty map
      (map-set royalty-recipients 
        { recipient: recipient }
        (merge recipient-data { active: false })
      )
      
      ;; Remove from slots by checking each slot
      (let (
        (slot0-data (map-get? recipient-slot-0 { key: u0 }))
        (slot1-data (map-get? recipient-slot-1 { key: u0 }))
        (slot2-data (map-get? recipient-slot-2 { key: u0 }))
        (slot3-data (map-get? recipient-slot-3 { key: u0 }))
        (slot4-data (map-get? recipient-slot-4 { key: u0 }))
      )
        ;; Clear slot if it contains the recipient
        (match slot0-data
          some-data (if (is-eq (get recipient some-data) (some recipient))
                      (map-set recipient-slot-0 { key: u0 } { recipient: none })
                      false)
          false
        )
        (match slot1-data
          some-data (if (is-eq (get recipient some-data) (some recipient))
                      (map-set recipient-slot-1 { key: u0 } { recipient: none })
                      false)
          false
        )
        (match slot2-data
          some-data (if (is-eq (get recipient some-data) (some recipient))
                      (map-set recipient-slot-2 { key: u0 } { recipient: none })
                      false)
          false
        )
        (match slot3-data
          some-data (if (is-eq (get recipient some-data) (some recipient))
                      (map-set recipient-slot-3 { key: u0 } { recipient: none })
                      false)
          false
        )
        (match slot4-data
          some-data (if (is-eq (get recipient some-data) (some recipient))
                      (map-set recipient-slot-4 { key: u0 } { recipient: none })
                      false)
          false
        )
      )
      
      (ok true)
    )
  )
)

;; Make payment with automatic royalty distribution
(define-public (make-payment (recipient principal) (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (let (
      (payment-id (var-get payment-id-counter))
      (current-transaction (var-get transaction-counter))
    )
      ;; Increment counters
      (var-set payment-id-counter (+ payment-id u1))
      (var-set transaction-counter (+ current-transaction u1))
      
      ;; Record payment
      (map-set payments 
        { payment-id: payment-id }
        {
          payer: tx-sender,
          amount: amount,
          recipient: recipient,
          royalties-distributed: false,
          transaction-number: current-transaction
        }
      )
      
      ;; Process each slot for royalty distribution manually
      (let (
        (slot0-data (map-get? recipient-slot-0 { key: u0 }))
        (slot1-data (map-get? recipient-slot-1 { key: u0 }))
        (slot2-data (map-get? recipient-slot-2 { key: u0 }))
        (slot3-data (map-get? recipient-slot-3 { key: u0 }))
        (slot4-data (map-get? recipient-slot-4 { key: u0 }))
      )
        ;; Process slot 0
        (match slot0-data
          some-slot0
          (match (get recipient some-slot0)
            some-recipient0
            (let ((recipient-data0 (map-get? royalty-recipients { recipient: some-recipient0 })))
              (match recipient-data0
                some-data0
                (if (get active some-data0)
                  (let (
                    (royalty-amount0 (calculate-royalty amount (get percentage some-data0)))
                    (current-balance0 (default-to u0 (get balance (map-get? user-balances { user: some-recipient0 }))))
                  )
                    (map-set user-balances 
                      { user: some-recipient0 } 
                      { balance: (+ current-balance0 royalty-amount0) }
                    )
                    (map-set royalty-recipients 
                      { recipient: some-recipient0 }
                      (merge some-data0 { total-earned: (+ (get total-earned some-data0) royalty-amount0) })
                    )
                    (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount0))
                  )
                  false
                )
                false
              )
            )
            false
          )
          false
        )
        
        ;; Process slot 1
        (match slot1-data
          some-slot1
          (match (get recipient some-slot1)
            some-recipient1
            (let ((recipient-data1 (map-get? royalty-recipients { recipient: some-recipient1 })))
              (match recipient-data1
                some-data1
                (if (get active some-data1)
                  (let (
                    (royalty-amount1 (calculate-royalty amount (get percentage some-data1)))
                    (current-balance1 (default-to u0 (get balance (map-get? user-balances { user: some-recipient1 }))))
                  )
                    (map-set user-balances 
                      { user: some-recipient1 } 
                      { balance: (+ current-balance1 royalty-amount1) }
                    )
                    (map-set royalty-recipients 
                      { recipient: some-recipient1 }
                      (merge some-data1 { total-earned: (+ (get total-earned some-data1) royalty-amount1) })
                    )
                    (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount1))
                  )
                  false
                )
                false
              )
            )
            false
          )
          false
        )
        
        ;; Process slot 2
        (match slot2-data
          some-slot2
          (match (get recipient some-slot2)
            some-recipient2
            (let ((recipient-data2 (map-get? royalty-recipients { recipient: some-recipient2 })))
              (match recipient-data2
                some-data2
                (if (get active some-data2)
                  (let (
                    (royalty-amount2 (calculate-royalty amount (get percentage some-data2)))
                    (current-balance2 (default-to u0 (get balance (map-get? user-balances { user: some-recipient2 }))))
                  )
                    (map-set user-balances 
                      { user: some-recipient2 } 
                      { balance: (+ current-balance2 royalty-amount2) }
                    )
                    (map-set royalty-recipients 
                      { recipient: some-recipient2 }
                      (merge some-data2 { total-earned: (+ (get total-earned some-data2) royalty-amount2) })
                    )
                    (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount2))
                  )
                  false
                )
                false
              )
            )
            false
          )
          false
        )
        
        ;; Process slot 3
        (match slot3-data
          some-slot3
          (match (get recipient some-slot3)
            some-recipient3
            (let ((recipient-data3 (map-get? royalty-recipients { recipient: some-recipient3 })))
              (match recipient-data3
                some-data3
                (if (get active some-data3)
                  (let (
                    (royalty-amount3 (calculate-royalty amount (get percentage some-data3)))
                    (current-balance3 (default-to u0 (get balance (map-get? user-balances { user: some-recipient3 }))))
                  )
                    (map-set user-balances 
                      { user: some-recipient3 } 
                      { balance: (+ current-balance3 royalty-amount3) }
                    )
                    (map-set royalty-recipients 
                      { recipient: some-recipient3 }
                      (merge some-data3 { total-earned: (+ (get total-earned some-data3) royalty-amount3) })
                    )
                    (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount3))
                  )
                  false
                )
                false
              )
            )
            false
          )
          false
        )
        
        ;; Process slot 4
        (match slot4-data
          some-slot4
          (match (get recipient some-slot4)
            some-recipient4
            (let ((recipient-data4 (map-get? royalty-recipients { recipient: some-recipient4 })))
              (match recipient-data4
                some-data4
                (if (get active some-data4)
                  (let (
                    (royalty-amount4 (calculate-royalty amount (get percentage some-data4)))
                    (current-balance4 (default-to u0 (get balance (map-get? user-balances { user: some-recipient4 }))))
                  )
                    (map-set user-balances 
                      { user: some-recipient4 } 
                      { balance: (+ current-balance4 royalty-amount4) }
                    )
                    (map-set royalty-recipients 
                      { recipient: some-recipient4 }
                      (merge some-data4 { total-earned: (+ (get total-earned some-data4) royalty-amount4) })
                    )
                    (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount4))
                  )
                  false
                )
                false
              )
            )
            false
          )
          false
        )
      )
      
      ;; Calculate net amount for main recipient (simplified to 90% of payment)
      (let (
        (current-balance (default-to u0 (get balance (map-get? user-balances { user: recipient }))))
        (net-amount (/ (* amount u9000) u10000)) ;; 90% of payment
      )
        ;; Update main recipient balance
        (map-set user-balances 
          { user: recipient } 
          { balance: (+ current-balance net-amount) }
        )
      )
      
      ;; Mark payment as having royalties distributed
      (map-set payments 
        { payment-id: payment-id }
        {
          payer: tx-sender,
          amount: amount,
          recipient: recipient,
          royalties-distributed: true,
          transaction-number: current-transaction
        }
      )
      
      ;; Update totals
      (var-set total-payments (+ (var-get total-payments) amount))
      (var-set contract-balance (+ (var-get contract-balance) amount))
      
      (ok payment-id)
    )
  )
)

;; Withdraw balance
(define-public (withdraw (amount uint))
  (let (
    (current-balance (default-to u0 (get balance (map-get? user-balances { user: tx-sender }))))
  )
    (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update user balance
    (map-set user-balances 
      { user: tx-sender } 
      { balance: (- current-balance amount) }
    )
    
    ;; Update contract balance
    (var-set contract-balance (- (var-get contract-balance) amount))
    
    ;; In a real implementation, you would transfer STX here
    ;; (try! (stx-transfer? amount (as-contract tx-sender) tx-sender))
    
    (ok amount)
  )
)

;; Deposit funds to contract
(define-public (deposit (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; In a real implementation, you would receive STX here
    ;; (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (let (
      (current-balance (default-to u0 (get balance (map-get? user-balances { user: tx-sender }))))
    )
      (map-set user-balances 
        { user: tx-sender } 
        { balance: (+ current-balance amount) }
      )
      (var-set contract-balance (+ (var-get contract-balance) amount))
      (ok amount)
    )
  )
)

;; Read-only Functions

;; Get user balance
(define-read-only (get-balance (user principal))
  (default-to u0 (get balance (map-get? user-balances { user: user })))
)

;; Get royalty recipient info
(define-read-only (get-royalty-recipient (recipient principal))
  (map-get? royalty-recipients { recipient: recipient })
)

;; Get payment details
(define-read-only (get-payment (payment-id uint))
  (map-get? payments { payment-id: payment-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-balance: (var-get contract-balance),
    total-payments: (var-get total-payments),
    total-royalties-paid: (var-get total-royalties-paid)
  }
)

;; Get recipient in specific slot
(define-read-only (get-recipient-slot-0)
  (map-get? recipient-slot-0 { key: u0 })
)

(define-read-only (get-recipient-slot-1)
  (map-get? recipient-slot-1 { key: u0 })
)

(define-read-only (get-recipient-slot-2)
  (map-get? recipient-slot-2 { key: u0 })
)

(define-read-only (get-recipient-slot-3)
  (map-get? recipient-slot-3 { key: u0 })
)

(define-read-only (get-recipient-slot-4)
  (map-get? recipient-slot-4 { key: u0 })
)

;; Check if user is contract owner
(define-read-only (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER))