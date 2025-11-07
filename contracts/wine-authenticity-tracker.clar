;; Wine Authenticity Tracker Smart Contract
;; Verifies wine authenticity and tracks storage conditions from vineyard to collector

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-bottle-not-found (err u102))
(define-constant err-invalid-vineyard (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-not-current-owner (err u106))
(define-constant err-invalid-conditions (err u107))
(define-constant err-bottle-not-authentic (err u108))

;; Temperature range constants (in Fahrenheit * 10 for precision)
(define-constant min-optimal-temp u450)
(define-constant max-optimal-temp u650)

;; Humidity range constants (percentage * 10)
(define-constant min-optimal-humidity u500)
(define-constant max-optimal-humidity u800)

;; Data Variables
(define-data-var next-bottle-id uint u1)
(define-data-var next-condition-log-id uint u1)
(define-data-var next-transfer-id uint u1)
(define-data-var next-auction-id uint u1)

;; Data Maps

;; Vineyard Registry
(define-map vineyards
    principal
    {
        name: (string-ascii 100),
        region: (string-ascii 100),
        verified: bool,
        registered-at: uint
    }
)

;; Bottle Registry
(define-map bottles
    uint
    {
        vineyard: principal,
        vintage-year: uint,
        varietal: (string-ascii 50),
        bottling-date: uint,
        batch-number: (string-ascii 50),
        bottle-number: uint,
        total-bottles: uint,
        current-owner: principal,
        authentic: bool,
        created-at: uint
    }
)

;; Storage Condition Logs
(define-map storage-conditions
    uint
    {
        bottle-id: uint,
        temperature: uint,
        humidity: uint,
        timestamp: uint,
        location: (string-ascii 100),
        sensor-id: (string-ascii 50),
        within-optimal: bool
    }
)

;; Ownership History
(define-map ownership-transfers
    uint
    {
        bottle-id: uint,
        from-owner: principal,
        to-owner: principal,
        transfer-date: uint,
        transfer-type: (string-ascii 30),
        price: (optional uint),
        notes: (string-utf8 300)
    }
)

;; Auction Records
(define-map auction-sales
    uint
    {
        bottle-id: uint,
        auction-house: (string-ascii 100),
        sale-date: uint,
        hammer-price: uint,
        buyer: principal,
        seller: principal,
        verified: bool
    }
)

;; Bottle Condition Summary
(define-map bottle-condition-summary
    uint
    {
        bottle-id: uint,
        total-logs: uint,
        optimal-conditions-pct: uint,
        last-check: uint,
        storage-score: uint
    }
)

;; Read-only functions

(define-read-only (get-bottle-info (bottle-id uint))
    (map-get? bottles bottle-id)
)

(define-read-only (get-vineyard-info (vineyard principal))
    (map-get? vineyards vineyard)
)

(define-read-only (get-storage-condition (log-id uint))
    (map-get? storage-conditions log-id)
)

(define-read-only (get-ownership-transfer (transfer-id uint))
    (map-get? ownership-transfers transfer-id)
)

(define-read-only (get-auction-record (auction-id uint))
    (map-get? auction-sales auction-id)
)

(define-read-only (get-bottle-condition-summary (bottle-id uint))
    (map-get? bottle-condition-summary bottle-id)
)

(define-read-only (is-vineyard-verified (vineyard principal))
    (match (map-get? vineyards vineyard)
        vineyard-info (get verified vineyard-info)
        false
    )
)

(define-read-only (is-bottle-authentic (bottle-id uint))
    (match (map-get? bottles bottle-id)
        bottle (get authentic bottle)
        false
    )
)

(define-read-only (get-current-owner (bottle-id uint))
    (match (map-get? bottles bottle-id)
        bottle (some (get current-owner bottle))
        none
    )
)

(define-read-only (check-optimal-conditions (temperature uint) (humidity uint))
    (and
        (and (>= temperature min-optimal-temp) (<= temperature max-optimal-temp))
        (and (>= humidity min-optimal-humidity) (<= humidity max-optimal-humidity))
    )
)

;; Private functions

(define-private (is-bottle-owner (bottle-id uint) (caller principal))
    (match (map-get? bottles bottle-id)
        bottle (is-eq (get current-owner bottle) caller)
        false
    )
)

;; Public functions

;; Register a new vineyard
(define-public (register-vineyard
    (name (string-ascii 100))
    (region (string-ascii 100)))
    (let
        ((vineyard tx-sender))
        (asserts! (is-none (map-get? vineyards vineyard)) err-already-exists)
        (ok (map-set vineyards vineyard {
            name: name,
            region: region,
            verified: false,
            registered-at: stacks-block-height
        }))
    )
)

;; Verify vineyard (contract owner only)
(define-public (verify-vineyard (vineyard principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-some (map-get? vineyards vineyard)) err-invalid-vineyard)
        (ok (map-set vineyards vineyard
            (merge (unwrap-panic (map-get? vineyards vineyard))
                { verified: true }
            )
        ))
    )
)

;; Register a new bottle (vineyard only)
(define-public (register-bottle
    (vintage-year uint)
    (varietal (string-ascii 50))
    (bottling-date uint)
    (batch-number (string-ascii 50))
    (bottle-number uint)
    (total-bottles uint))
    (let
        ((bottle-id (var-get next-bottle-id))
         (vineyard tx-sender))
        (asserts! (is-vineyard-verified vineyard) err-invalid-vineyard)
        (asserts! (> vintage-year u1900) err-invalid-data)
        (asserts! (> bottle-number u0) err-invalid-data)
        (asserts! (<= bottle-number total-bottles) err-invalid-data)
        
        (map-set bottles bottle-id {
            vineyard: vineyard,
            vintage-year: vintage-year,
            varietal: varietal,
            bottling-date: bottling-date,
            batch-number: batch-number,
            bottle-number: bottle-number,
            total-bottles: total-bottles,
            current-owner: vineyard,
            authentic: true,
            created-at: stacks-block-height
        })
        
        (map-set bottle-condition-summary bottle-id {
            bottle-id: bottle-id,
            total-logs: u0,
            optimal-conditions-pct: u100,
            last-check: stacks-block-height,
            storage-score: u100
        })
        
        (var-set next-bottle-id (+ bottle-id u1))
        (ok bottle-id)
    )
)

;; Log storage conditions
(define-public (log-storage-condition
    (bottle-id uint)
    (temperature uint)
    (humidity uint)
    (location (string-ascii 100))
    (sensor-id (string-ascii 50)))
    (let
        ((log-id (var-get next-condition-log-id))
         (optimal (check-optimal-conditions temperature humidity)))
        (asserts! (is-some (map-get? bottles bottle-id)) err-bottle-not-found)
        
        (map-set storage-conditions log-id {
            bottle-id: bottle-id,
            temperature: temperature,
            humidity: humidity,
            timestamp: stacks-block-height,
            location: location,
            sensor-id: sensor-id,
            within-optimal: optimal
        })
        
        (var-set next-condition-log-id (+ log-id u1))
        (ok log-id)
    )
)

;; Transfer bottle ownership
(define-public (transfer-ownership
    (bottle-id uint)
    (new-owner principal)
    (transfer-type (string-ascii 30))
    (price (optional uint))
    (notes (string-utf8 300)))
    (let
        ((transfer-id (var-get next-transfer-id))
         (bottle (unwrap! (map-get? bottles bottle-id) err-bottle-not-found)))
        (asserts! (is-bottle-owner bottle-id tx-sender) err-not-current-owner)
        (asserts! (get authentic bottle) err-bottle-not-authentic)
        
        (map-set ownership-transfers transfer-id {
            bottle-id: bottle-id,
            from-owner: tx-sender,
            to-owner: new-owner,
            transfer-date: stacks-block-height,
            transfer-type: transfer-type,
            price: price,
            notes: notes
        })
        
        (map-set bottles bottle-id
            (merge bottle { current-owner: new-owner })
        )
        
        (var-set next-transfer-id (+ transfer-id u1))
        (ok transfer-id)
    )
)

;; Record auction sale
(define-public (record-auction-sale
    (bottle-id uint)
    (auction-house (string-ascii 100))
    (hammer-price uint)
    (buyer principal))
    (let
        ((auction-id (var-get next-auction-id))
         (bottle (unwrap! (map-get? bottles bottle-id) err-bottle-not-found)))
        (asserts! (is-bottle-owner bottle-id tx-sender) err-not-current-owner)
        (asserts! (get authentic bottle) err-bottle-not-authentic)
        
        (map-set auction-sales auction-id {
            bottle-id: bottle-id,
            auction-house: auction-house,
            sale-date: stacks-block-height,
            hammer-price: hammer-price,
            buyer: buyer,
            seller: tx-sender,
            verified: true
        })
        
        (map-set bottles bottle-id
            (merge bottle { current-owner: buyer })
        )
        
        (var-set next-auction-id (+ auction-id u1))
        (ok auction-id)
    )
)

;; Validate bottle authenticity
(define-public (validate-authenticity (bottle-id uint))
    (let
        ((bottle (unwrap! (map-get? bottles bottle-id) err-bottle-not-found)))
        (ok {
            authentic: (get authentic bottle),
            vineyard: (get vineyard bottle),
            vintage-year: (get vintage-year bottle),
            current-owner: (get current-owner bottle),
            verified-vineyard: (is-vineyard-verified (get vineyard bottle))
        })
    )
)

;; Update bottle condition summary
(define-public (update-condition-summary
    (bottle-id uint)
    (total-logs uint)
    (optimal-pct uint)
    (storage-score uint))
    (begin
        (asserts! (is-some (map-get? bottles bottle-id)) err-bottle-not-found)
        (ok (map-set bottle-condition-summary bottle-id {
            bottle-id: bottle-id,
            total-logs: total-logs,
            optimal-conditions-pct: optimal-pct,
            last-check: stacks-block-height,
            storage-score: storage-score
        }))
    )
)

;; Mark bottle as potentially counterfeit (contract owner only)
(define-public (flag-counterfeit (bottle-id uint))
    (let
        ((bottle (unwrap! (map-get? bottles bottle-id) err-bottle-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set bottles bottle-id
            (merge bottle { authentic: false })
        ))
    )
)

;; Reinstate bottle authenticity (contract owner only)
(define-public (reinstate-authenticity (bottle-id uint))
    (let
        ((bottle (unwrap! (map-get? bottles bottle-id) err-bottle-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set bottles bottle-id
            (merge bottle { authentic: true })
        ))
    )
)

