;; Laboratory Equipment Calibration Manager
;; A comprehensive smart contract for managing equipment calibration, certification tracking, and compliance records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-expired (err u105))
(define-constant err-invalid-date (err u106))

;; Equipment status constants
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-retired u3)
(define-constant status-calibration u4)

;; Calibration status constants
(define-constant cal-pending u1)
(define-constant cal-completed u2)
(define-constant cal-failed u3)
(define-constant cal-overdue u4)

;; Data Variables
(define-data-var equipment-nonce uint u0)
(define-data-var calibration-nonce uint u0)
(define-data-var provider-nonce uint u0)
(define-data-var certification-nonce uint u0)

;; Equipment Registry
(define-map equipment
    { equipment-id: uint }
    {
        equipment-type: (string-ascii 100),
        model: (string-ascii 100),
        serial-number: (string-ascii 100),
        location: (string-ascii 200),
        status: uint,
        owner: principal,
        registration-date: uint,
        last-calibration: uint,
        next-calibration-due: uint,
        calibration-interval: uint
    }
)

;; Calibration Records
(define-map calibration-records
    { calibration-id: uint }
    {
        equipment-id: uint,
        calibration-date: uint,
        next-due-date: uint,
        service-provider-id: uint,
        technician: (string-ascii 100),
        status: uint,
        results: (string-ascii 500),
        measurements: (string-ascii 500),
        compliance-status: bool,
        deviation: (string-ascii 200),
        recorded-by: principal
    }
)

;; Service Providers
(define-map service-providers
    { provider-id: uint }
    {
        provider-name: (string-ascii 200),
        credentials: (string-ascii 300),
        service-areas: (string-ascii 300),
        contact: (string-ascii 200),
        rating: uint,
        active: bool,
        registered-by: principal,
        registration-date: uint
    }
)

;; Certifications
(define-map certifications
    { certification-id: uint }
    {
        equipment-id: uint,
        certification-type: (string-ascii 100),
        issue-date: uint,
        expiration-date: uint,
        certifying-authority: (string-ascii 200),
        standards: (string-ascii 300),
        document-reference: (string-ascii 200),
        status: bool
    }
)

;; Equipment ownership and authorization
(define-map equipment-authorizations
    { equipment-id: uint, authorized-user: principal }
    { can-schedule: bool, can-update: bool, can-view: bool }
)

;; Calibration history tracking
(define-map equipment-calibration-history
    { equipment-id: uint, calibration-id: uint }
    { timestamp: uint }
)

;; Provider performance tracking
(define-map provider-service-history
    { provider-id: uint, service-count: uint }
    { total-services: uint, successful-services: uint }
)

;; Read-only functions

;; Get equipment details
(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment { equipment-id: equipment-id })
)

;; Get calibration record
(define-read-only (get-calibration-record (calibration-id uint))
    (map-get? calibration-records { calibration-id: calibration-id })
)

;; Get service provider
(define-read-only (get-service-provider (provider-id uint))
    (map-get? service-providers { provider-id: provider-id })
)

;; Get certification
(define-read-only (get-certification (certification-id uint))
    (map-get? certifications { certification-id: certification-id })
)

;; Check if equipment is due for calibration
(define-read-only (is-calibration-due (equipment-id uint))
    (match (get-equipment equipment-id)
        equipment-data 
            (let ((next-due (get next-calibration-due equipment-data)))
                (ok (<= next-due block-height))
            )
        (err err-not-found)
    )
)

;; Check authorization
(define-read-only (is-authorized (equipment-id uint) (user principal))
    (default-to 
        { can-schedule: false, can-update: false, can-view: false }
        (map-get? equipment-authorizations { equipment-id: equipment-id, authorized-user: user })
    )
)

;; Get equipment count
(define-read-only (get-equipment-count)
    (ok (var-get equipment-nonce))
)

;; Get calibration count
(define-read-only (get-calibration-count)
    (ok (var-get calibration-nonce))
)

;; Public functions

;; Register new equipment
(define-public (register-equipment 
    (equipment-type (string-ascii 100))
    (model (string-ascii 100))
    (serial-number (string-ascii 100))
    (location (string-ascii 200))
    (calibration-interval uint))
    (let
        (
            (new-equipment-id (+ (var-get equipment-nonce) u1))
        )
        (asserts! (> calibration-interval u0) err-invalid-date)
        (map-set equipment
            { equipment-id: new-equipment-id }
            {
                equipment-type: equipment-type,
                model: model,
                serial-number: serial-number,
                location: location,
                status: status-active,
                owner: tx-sender,
                registration-date: block-height,
                last-calibration: u0,
                next-calibration-due: (+ block-height calibration-interval),
                calibration-interval: calibration-interval
            }
        )
        (map-set equipment-authorizations
            { equipment-id: new-equipment-id, authorized-user: tx-sender }
            { can-schedule: true, can-update: true, can-view: true }
        )
        (var-set equipment-nonce new-equipment-id)
        (ok new-equipment-id)
    )
)

;; Update equipment status
(define-public (update-equipment-status (equipment-id uint) (new-status uint))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) err-not-found))
            (auth (is-authorized equipment-id tx-sender))
        )
        (asserts! (or (is-eq (get owner equipment-data) tx-sender) (get can-update auth)) err-unauthorized)
        (asserts! (or (is-eq new-status status-active) 
                     (is-eq new-status status-maintenance)
                     (is-eq new-status status-retired)
                     (is-eq new-status status-calibration)) err-invalid-status)
        (map-set equipment
            { equipment-id: equipment-id }
            (merge equipment-data { status: new-status })
        )
        (ok true)
    )
)

;; Register service provider
(define-public (register-service-provider
    (provider-name (string-ascii 200))
    (credentials (string-ascii 300))
    (service-areas (string-ascii 300))
    (contact (string-ascii 200)))
    (let
        (
            (new-provider-id (+ (var-get provider-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set service-providers
            { provider-id: new-provider-id }
            {
                provider-name: provider-name,
                credentials: credentials,
                service-areas: service-areas,
                contact: contact,
                rating: u0,
                active: true,
                registered-by: tx-sender,
                registration-date: block-height
            }
        )
        (var-set provider-nonce new-provider-id)
        (ok new-provider-id)
    )
)

;; Schedule calibration
(define-public (schedule-calibration
    (equipment-id uint)
    (service-provider-id uint)
    (technician (string-ascii 100))
    (scheduled-date uint))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) err-not-found))
            (provider-data (unwrap! (get-service-provider service-provider-id) err-not-found))
            (auth (is-authorized equipment-id tx-sender))
            (new-calibration-id (+ (var-get calibration-nonce) u1))
        )
        (asserts! (or (is-eq (get owner equipment-data) tx-sender) (get can-schedule auth)) err-unauthorized)
        (asserts! (get active provider-data) err-unauthorized)
        (asserts! (>= scheduled-date block-height) err-invalid-date)
        (map-set calibration-records
            { calibration-id: new-calibration-id }
            {
                equipment-id: equipment-id,
                calibration-date: scheduled-date,
                next-due-date: (+ scheduled-date (get calibration-interval equipment-data)),
                service-provider-id: service-provider-id,
                technician: technician,
                status: cal-pending,
                results: "",
                measurements: "",
                compliance-status: false,
                deviation: "",
                recorded-by: tx-sender
            }
        )
        (map-set equipment-calibration-history
            { equipment-id: equipment-id, calibration-id: new-calibration-id }
            { timestamp: block-height }
        )
        (var-set calibration-nonce new-calibration-id)
        (try! (update-equipment-status equipment-id status-calibration))
        (ok new-calibration-id)
    )
)

;; Submit calibration results
(define-public (submit-calibration-results
    (calibration-id uint)
    (results (string-ascii 500))
    (measurements (string-ascii 500))
    (compliance-status bool)
    (deviation (string-ascii 200)))
    (let
        (
            (calibration-data (unwrap! (get-calibration-record calibration-id) err-not-found))
            (equipment-data (unwrap! (get-equipment (get equipment-id calibration-data)) err-not-found))
            (cal-status (if compliance-status cal-completed cal-failed))
        )
        (asserts! (is-eq (get recorded-by calibration-data) tx-sender) err-unauthorized)
        (map-set calibration-records
            { calibration-id: calibration-id }
            (merge calibration-data {
                status: cal-status,
                results: results,
                measurements: measurements,
                compliance-status: compliance-status,
                deviation: deviation
            })
        )
        (map-set equipment
            { equipment-id: (get equipment-id calibration-data) }
            (merge equipment-data {
                last-calibration: block-height,
                next-calibration-due: (get next-due-date calibration-data),
                status: status-active
            })
        )
        (ok true)
    )
)

;; Add certification
(define-public (add-certification
    (equipment-id uint)
    (certification-type (string-ascii 100))
    (issue-date uint)
    (expiration-date uint)
    (certifying-authority (string-ascii 200))
    (standards (string-ascii 300))
    (document-reference (string-ascii 200)))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) err-not-found))
            (auth (is-authorized equipment-id tx-sender))
            (new-cert-id (+ (var-get certification-nonce) u1))
        )
        (asserts! (or (is-eq (get owner equipment-data) tx-sender) (get can-update auth)) err-unauthorized)
        (asserts! (< issue-date expiration-date) err-invalid-date)
        (map-set certifications
            { certification-id: new-cert-id }
            {
                equipment-id: equipment-id,
                certification-type: certification-type,
                issue-date: issue-date,
                expiration-date: expiration-date,
                certifying-authority: certifying-authority,
                standards: standards,
                document-reference: document-reference,
                status: true
            }
        )
        (var-set certification-nonce new-cert-id)
        (ok new-cert-id)
    )
)

;; Update provider rating
(define-public (update-provider-rating (provider-id uint) (new-rating uint))
    (let
        (
            (provider-data (unwrap! (get-service-provider provider-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-rating u100) err-invalid-status)
        (map-set service-providers
            { provider-id: provider-id }
            (merge provider-data { rating: new-rating })
        )
        (ok true)
    )
)

;; Grant equipment authorization
(define-public (grant-authorization
    (equipment-id uint)
    (user principal)
    (can-schedule bool)
    (can-update bool)
    (can-view bool))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) err-not-found))
        )
        (asserts! (is-eq (get owner equipment-data) tx-sender) err-unauthorized)
        (map-set equipment-authorizations
            { equipment-id: equipment-id, authorized-user: user }
            { can-schedule: can-schedule, can-update: can-update, can-view: can-view }
        )
        (ok true)
    )
)

;; Revoke equipment authorization
(define-public (revoke-authorization (equipment-id uint) (user principal))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) err-not-found))
        )
        (asserts! (is-eq (get owner equipment-data) tx-sender) err-unauthorized)
        (map-delete equipment-authorizations { equipment-id: equipment-id, authorized-user: user })
        (ok true)
    )
)

;; Expire certification
(define-public (expire-certification (certification-id uint))
    (let
        (
            (cert-data (unwrap! (get-certification certification-id) err-not-found))
            (equipment-data (unwrap! (get-equipment (get equipment-id cert-data)) err-not-found))
        )
        (asserts! (is-eq (get owner equipment-data) tx-sender) err-unauthorized)
        (map-set certifications
            { certification-id: certification-id }
            (merge cert-data { status: false })
        )
        (ok true)
    )
)

