;; MediChain - Secure Healthcare Records Management

;; Errors
(define-constant ERR_PERMISSION_DENIED (err u200))
(define-constant ERR_ADMIN_REQUIRED (err u201))
(define-constant ERR_DUPLICATE_RECORD (err u202))
(define-constant ERR_RECORD_MISSING (err u203))
(define-constant ERR_INVALID_INPUT (err u204))
(define-constant ERR_SERVICE_PAUSED (err u205))
(define-constant ERR_QUOTA_EXCEEDED (err u206))

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ACCESS_FEE u100)
(define-constant MAX_RECORDS_PER_PATIENT u200)

;; State Management
(define-data-var platform-reserve uint u0)
(define-data-var record-index uint u0)
(define-data-var access-log-index uint u0)
(define-data-var service-enabled bool true)

;; Storage Maps
(define-map healthcare-providers principal
    {
        licensed: bool,
        records-created: uint,
        trust-score: uint,
        operational: bool,
        license-date: uint,
        recent-activity: uint,
        revenue-generated: uint
    }
)

(define-map medical-auditors principal
    {
        reviewing: bool,
        review-id: uint,
        specialty-area: (string-ascii 64),
        consultation-fee: uint,
        reviews-completed: uint,
        performance-rating: uint
    }
)

(define-map patient-records uint
    {
        patient-id: principal,
        record-type: (string-ascii 64),
        access-fee: uint,
        data-size: uint,
        accessible: bool,
        audit-flags: uint,
        recorded-at: uint,
        valid-from: uint,
        valid-to: uint,
        notes: (string-ascii 256),
        facility-name: (string-ascii 128),
        encrypted: bool
    }
)

(define-map access-logs uint
    {
        requester: principal,
        fee-paid: uint,
        access-type: (string-ascii 20),
        log-timestamp: uint,
        access-reason: (string-ascii 256),
        authorized-by: (optional principal),
        data-volume: uint,
        verification-hash: (string-ascii 128)
    }
)

;; Validation Helpers
(define-private (verify-ownership)
    (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (validate-fee (amount uint))
    (>= amount ACCESS_FEE)
)

(define-private (validate-size (size uint))
    (and (> size u0) (<= size u50000000))
)

(define-private (validate-text (text (string-ascii 64)))
    (let ((text-len (len text)))
        (and (> text-len u0) (<= text-len u64))
    )
)

(define-private (compute-fee (amount uint))
    (/ (* amount u100) u10000)
)

;; Query Functions
(define-read-only (lookup-provider (addr principal))
    (map-get? healthcare-providers addr)
)

(define-read-only (lookup-auditor (addr principal))
    (map-get? medical-auditors addr)
)

(define-read-only (lookup-record (id uint))
    (map-get? patient-records id)
)

(define-read-only (lookup-access-log (id uint))
    (map-get? access-logs id)
)

(define-read-only (platform-balance)
    (var-get platform-reserve)
)

(define-read-only (service-status)
    (var-get service-enabled)
)

;; Core Functions
(define-public (register-provider)
    (let ((existing (map-get? healthcare-providers tx-sender)))
    (asserts! (var-get service-enabled) ERR_SERVICE_PAUSED)
    (asserts! (is-none existing) ERR_DUPLICATE_RECORD)
    (map-set healthcare-providers tx-sender
        {
            licensed: true,
            records-created: u0,
            trust-score: u100,
            operational: true,
            license-date: block-height,
            recent-activity: block-height,
            revenue-generated: u0
        }
    )
    (ok true))
)

(define-public (register-auditor (specialty (string-ascii 64)))
    (let ((existing (map-get? medical-auditors tx-sender)))
    (asserts! (var-get service-enabled) ERR_SERVICE_PAUSED)
    (asserts! (is-none existing) ERR_DUPLICATE_RECORD)
    (map-set medical-auditors tx-sender
        {
            reviewing: false,
            review-id: u0,
            specialty-area: specialty,
            consultation-fee: u0,
            reviews-completed: u0,
            performance-rating: u300
        }
    )
    (ok true))
)

(define-public (create-patient-record
    (record-type (string-ascii 64))
    (access-fee uint)
    (data-size uint)
    (valid-from uint)
    (valid-to uint)
    (notes (string-ascii 256))
    (facility-name (string-ascii 128))
    (encrypted bool)
)
    (let (
        (provider (unwrap! (map-get? healthcare-providers tx-sender) ERR_RECORD_MISSING))
        (new-id (var-get record-index))
    )
    (asserts! (var-get service-enabled) ERR_SERVICE_PAUSED)
    (asserts! (get licensed provider) ERR_PERMISSION_DENIED)
    (asserts! (get operational provider) ERR_PERMISSION_DENIED)
    (asserts! (< (get records-created provider) MAX_RECORDS_PER_PATIENT) ERR_QUOTA_EXCEEDED)
    (asserts! (validate-fee access-fee) ERR_INVALID_INPUT)
    (asserts! (validate-size data-size) ERR_INVALID_INPUT)
    (asserts! (>= valid-to valid-from) ERR_INVALID_INPUT)
    (asserts! (validate-text record-type) ERR_INVALID_INPUT)
    
    (map-set patient-records new-id
        {
            patient-id: tx-sender,
            record-type: record-type,
            access-fee: access-fee,
            data-size: data-size,
            accessible: true,
            audit-flags: u0,
            recorded-at: block-height,
            valid-from: valid-from,
            valid-to: valid-to,
            notes: notes,
            facility-name: facility-name,
            encrypted: encrypted
        }
    )
    
    (map-set healthcare-providers tx-sender
        (merge provider { 
            records-created: (+ (get records-created provider) u1),
            recent-activity: block-height
        })
    )
    
    (var-set record-index (+ new-id u1))
    (ok new-id))
)

(define-public (toggle-service (status bool))
    (begin
        (asserts! (verify-ownership) ERR_ADMIN_REQUIRED)
        (var-set service-enabled status)
        (ok true)
    )
)