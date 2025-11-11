;; Prescription Diet Coordinator Smart Contract
;; Manages diet prescriptions, coordinates food ordering, arranges delivery, monitors compliance, and supports nutritional therapy

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-prescription (err u104))
(define-constant err-expired-prescription (err u105))
(define-constant err-insufficient-inventory (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-invalid-amount (err u108))

;; Data Variables
(define-data-var prescription-nonce uint u0)
(define-data-var order-nonce uint u0)
(define-data-var delivery-nonce uint u0)
(define-data-var compliance-threshold uint u80) ;; 80% adherence threshold

;; Data Maps

;; Veterinarians
(define-map veterinarians
  principal
  {
    active: bool,
    license-number: (string-ascii 50),
    registered-at: uint
  }
)

;; Prescriptions
(define-map prescriptions
  uint
  {
    veterinarian: principal,
    patient-id: uint,
    diet-type: (string-ascii 100),
    daily-grams: uint,
    medical-condition: (string-ascii 200),
    issued-at: uint,
    valid-until: uint,
    active: bool,
    renewal-count: uint
  }
)

;; Therapeutic Diet Products
(define-map products
  (string-ascii 100)
  {
    available: bool,
    stock-quantity: uint,
    price-per-kg: uint,
    storage-temp: (string-ascii 50),
    nutritional-info: (string-ascii 200)
  }
)

;; Orders
(define-map orders
  uint
  {
    prescription-id: uint,
    patient-id: uint,
    product: (string-ascii 100),
    quantity-days: uint,
    quantity-grams: uint,
    order-date: uint,
    status: (string-ascii 20),
    delivery-address: (string-ascii 200),
    total-cost: uint
  }
)

;; Deliveries
(define-map deliveries
  uint
  {
    order-id: uint,
    scheduled-date: uint,
    actual-delivery-date: (optional uint),
    status: (string-ascii 20),
    carrier: (string-ascii 50),
    tracking-number: (string-ascii 100),
    exception-notes: (optional (string-ascii 200))
  }
)

;; Compliance Records
(define-map compliance-records
  { patient-id: uint, prescription-id: uint }
  {
    total-feedings: uint,
    expected-feedings: uint,
    total-amount-fed: uint,
    expected-amount: uint,
    last-feeding: uint,
    compliance-score: uint,
    flagged: bool
  }
)

;; Feeding Events
(define-map feeding-events
  { patient-id: uint, event-id: uint }
  {
    prescription-id: uint,
    amount-grams: uint,
    timestamp: uint,
    recorded-by: principal
  }
)

(define-map feeding-event-nonce
  uint
  uint
)

;; Patient Order History
(define-map patient-orders
  { patient-id: uint, order-index: uint }
  uint
)

(define-map patient-order-count
  uint
  uint
)

;; Read-Only Functions

(define-read-only (get-prescription (prescription-id uint))
  (map-get? prescriptions prescription-id)
)

(define-read-only (get-order (order-id uint))
  (map-get? orders order-id)
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries delivery-id)
)

(define-read-only (get-product-info (product-name (string-ascii 100)))
  (map-get? products product-name)
)

(define-read-only (get-compliance-record (patient-id uint) (prescription-id uint))
  (map-get? compliance-records { patient-id: patient-id, prescription-id: prescription-id })
)

(define-read-only (is-veterinarian (address principal))
  (match (map-get? veterinarians address)
    vet (get active vet)
    false
  )
)

(define-read-only (check-prescription-validity (prescription-id uint))
  (match (map-get? prescriptions prescription-id)
    prescription
      (and 
        (get active prescription)
        (>= (get valid-until prescription) block-height)
      )
    false
  )
)

(define-read-only (get-patient-order-count (patient-id uint))
  (default-to u0 (map-get? patient-order-count patient-id))
)

(define-read-only (get-compliance-threshold)
  (var-get compliance-threshold)
)

;; Public Functions

;; Administration Functions

(define-public (register-veterinarian (vet-address principal) (license-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? veterinarians vet-address)) err-already-exists)
    (ok (map-set veterinarians vet-address {
      active: true,
      license-number: license-number,
      registered-at: block-height
    }))
  )
)

(define-public (add-product (product-name (string-ascii 100)) (stock uint) (price uint) (storage-temp (string-ascii 50)) (nutritional-info (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set products product-name {
      available: true,
      stock-quantity: stock,
      price-per-kg: price,
      storage-temp: storage-temp,
      nutritional-info: nutritional-info
    }))
  )
)

(define-public (update-inventory (product-name (string-ascii 100)) (new-stock uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? products product-name)
      product
        (ok (map-set products product-name (merge product { stock-quantity: new-stock })))
      err-not-found
    )
  )
)

(define-public (set-compliance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-threshold u100) err-invalid-amount)
    (ok (var-set compliance-threshold new-threshold))
  )
)

;; Prescription Functions

(define-public (create-prescription 
  (patient-id uint)
  (diet-type (string-ascii 100))
  (daily-grams uint)
  (medical-condition (string-ascii 200))
  (validity-days uint)
)
  (let
    (
      (prescription-id (+ (var-get prescription-nonce) u1))
      (valid-until (+ block-height validity-days))
    )
    (asserts! (is-veterinarian tx-sender) err-unauthorized)
    (asserts! (> daily-grams u0) err-invalid-amount)
    (var-set prescription-nonce prescription-id)
    (map-set prescriptions prescription-id {
      veterinarian: tx-sender,
      patient-id: patient-id,
      diet-type: diet-type,
      daily-grams: daily-grams,
      medical-condition: medical-condition,
      issued-at: block-height,
      valid-until: valid-until,
      active: true,
      renewal-count: u0
    })
    ;; Initialize compliance record
    (map-set compliance-records 
      { patient-id: patient-id, prescription-id: prescription-id }
      {
        total-feedings: u0,
        expected-feedings: u0,
        total-amount-fed: u0,
        expected-amount: u0,
        last-feeding: u0,
        compliance-score: u100,
        flagged: false
      }
    )
    (ok prescription-id)
  )
)

(define-public (renew-prescription (prescription-id uint) (additional-days uint))
  (match (map-get? prescriptions prescription-id)
    prescription
      (begin
        (asserts! (is-eq tx-sender (get veterinarian prescription)) err-unauthorized)
        (ok (map-set prescriptions prescription-id 
          (merge prescription {
            valid-until: (+ (get valid-until prescription) additional-days),
            renewal-count: (+ (get renewal-count prescription) u1)
          })
        ))
      )
    err-not-found
  )
)

(define-public (update-prescription-dosage (prescription-id uint) (new-daily-grams uint))
  (match (map-get? prescriptions prescription-id)
    prescription
      (begin
        (asserts! (is-eq tx-sender (get veterinarian prescription)) err-unauthorized)
        (asserts! (> new-daily-grams u0) err-invalid-amount)
        (ok (map-set prescriptions prescription-id 
          (merge prescription { daily-grams: new-daily-grams })
        ))
      )
    err-not-found
  )
)

;; Order Functions

(define-public (place-order 
  (prescription-id uint)
  (quantity-days uint)
  (delivery-address (string-ascii 200))
)
  (match (map-get? prescriptions prescription-id)
    prescription
      (let
        (
          (order-id (+ (var-get order-nonce) u1))
          (diet-type (get diet-type prescription))
          (daily-grams (get daily-grams prescription))
          (total-grams (* daily-grams quantity-days))
          (patient-id (get patient-id prescription))
        )
        (asserts! (check-prescription-validity prescription-id) err-expired-prescription)
        (match (map-get? products diet-type)
          product
            (begin
              (asserts! (get available product) err-not-found)
              (asserts! (>= (get stock-quantity product) (/ total-grams u1000)) err-insufficient-inventory)
              (var-set order-nonce order-id)
              (map-set orders order-id {
                prescription-id: prescription-id,
                patient-id: patient-id,
                product: diet-type,
                quantity-days: quantity-days,
                quantity-grams: total-grams,
                order-date: block-height,
                status: "pending",
                delivery-address: delivery-address,
                total-cost: (* (/ total-grams u1000) (get price-per-kg product))
              })
              ;; Update patient order history
              (let ((order-count (get-patient-order-count patient-id)))
                (map-set patient-orders { patient-id: patient-id, order-index: order-count } order-id)
                (map-set patient-order-count patient-id (+ order-count u1))
              )
              ;; Deduct from inventory
              (map-set products diet-type 
                (merge product { 
                  stock-quantity: (- (get stock-quantity product) (/ total-grams u1000))
                })
              )
              (ok order-id)
            )
          err-not-found
        )
      )
    err-not-found
  )
)

(define-public (update-order-status (order-id uint) (new-status (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? orders order-id)
      order
        (ok (map-set orders order-id (merge order { status: new-status })))
      err-not-found
    )
  )
)

;; Delivery Functions

(define-public (schedule-delivery 
  (order-id uint)
  (scheduled-date uint)
  (carrier (string-ascii 50))
  (tracking-number (string-ascii 100))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? orders order-id)) err-not-found)
    (let ((delivery-id (+ (var-get delivery-nonce) u1)))
      (var-set delivery-nonce delivery-id)
      (map-set deliveries delivery-id {
        order-id: order-id,
        scheduled-date: scheduled-date,
        actual-delivery-date: none,
        status: "scheduled",
        carrier: carrier,
        tracking-number: tracking-number,
        exception-notes: none
      })
      (ok delivery-id)
    )
  )
)

(define-public (confirm-delivery (delivery-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? deliveries delivery-id)
      delivery
        (begin
          (map-set deliveries delivery-id 
            (merge delivery {
              actual-delivery-date: (some block-height),
              status: "delivered"
            })
          )
          ;; Update order status
          (update-order-status (get order-id delivery) "delivered")
        )
      err-not-found
    )
  )
)

(define-public (handle-delivery-exception (delivery-id uint) (exception-note (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? deliveries delivery-id)
      delivery
        (ok (map-set deliveries delivery-id 
          (merge delivery {
            status: "exception",
            exception-notes: (some exception-note)
          })
        ))
      err-not-found
    )
  )
)

;; Compliance Functions

(define-public (record-feeding 
  (patient-id uint)
  (prescription-id uint)
  (amount-grams uint)
)
  (match (map-get? compliance-records { patient-id: patient-id, prescription-id: prescription-id })
    record
      (let
        (
          (event-id (default-to u0 (map-get? feeding-event-nonce patient-id)))
          (new-event-id (+ event-id u1))
        )
        (map-set feeding-events 
          { patient-id: patient-id, event-id: new-event-id }
          {
            prescription-id: prescription-id,
            amount-grams: amount-grams,
            timestamp: block-height,
            recorded-by: tx-sender
          }
        )
        (map-set feeding-event-nonce patient-id new-event-id)
        (ok (map-set compliance-records 
          { patient-id: patient-id, prescription-id: prescription-id }
          (merge record {
            total-feedings: (+ (get total-feedings record) u1),
            total-amount-fed: (+ (get total-amount-fed record) amount-grams),
            last-feeding: block-height
          })
        ))
      )
    err-not-found
  )
)

(define-public (update-compliance-score (patient-id uint) (prescription-id uint))
  (match (map-get? compliance-records { patient-id: patient-id, prescription-id: prescription-id })
    record
      (match (map-get? prescriptions prescription-id)
        prescription
          (let
            (
              (expected-feedings (get expected-feedings record))
              (actual-feedings (get total-feedings record))
              (score (if (> expected-feedings u0)
                       (/ (* actual-feedings u100) expected-feedings)
                       u100))
            )
            (ok (map-set compliance-records 
              { patient-id: patient-id, prescription-id: prescription-id }
              (merge record { compliance-score: score })
            ))
          )
        err-not-found
      )
    err-not-found
  )
)

(define-public (flag-non-compliance (patient-id uint) (prescription-id uint))
  (match (map-get? compliance-records { patient-id: patient-id, prescription-id: prescription-id })
    record
      (begin
        (asserts! (is-veterinarian tx-sender) err-unauthorized)
        (ok (map-set compliance-records 
          { patient-id: patient-id, prescription-id: prescription-id }
          (merge record { flagged: true })
        ))
      )
    err-not-found
  )
)

