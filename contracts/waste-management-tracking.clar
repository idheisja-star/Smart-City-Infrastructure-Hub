;; Smart City Infrastructure Hub - Waste Management Tracking Contract
;; Smart bin sensors and optimized collection routes with recycling verification

;; Define constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-BIN (err u201))
(define-constant ERR-INVALID-ROUTE (err u202))
(define-constant ERR-BIN-FULL (err u203))
(define-constant ERR-INVALID-WASTE-TYPE (err u204))
(define-constant ERR-COLLECTION-IN-PROGRESS (err u205))

;; Define data variables
(define-data-var total-bins uint u0)
(define-data-var total-routes uint u0)
(define-data-var system-admin principal CONTRACT-OWNER)
(define-data-var recycling-rate uint u0) ;; Percentage as whole number

;; Define data maps
(define-map smart-bins
    { bin-id: uint }
    {
        location: (string-ascii 100),
        bin-type: (string-ascii 20), ;; general, recycling, organic, hazardous
        capacity: uint, ;; Maximum capacity in liters
        current-fill: uint, ;; Current fill level in liters
        fill-percentage: uint, ;; Fill percentage 0-100
        sensor-active: bool,
        last-emptied: uint,
        last-updated: uint,
        temperature: uint, ;; For organic waste monitoring
        maintenance-required: bool,
        collection-priority: uint ;; 1=low, 2=medium, 3=high, 4=urgent
    }
)

(define-map collection-routes
    { route-id: uint }
    {
        name: (string-ascii 50),
        bin-list: (list 100 uint),
        assigned-vehicle: (string-ascii 50),
        estimated-duration: uint, ;; In hours
        last-completed: uint,
        route-efficiency: uint, ;; Efficiency rating 1-10
        fuel-consumption: uint, ;; Estimated fuel usage
        driver-assigned: principal,
        is-active: bool
    }
)

(define-map collection-records
    { bin-id: uint, collection-date: uint }
    {
        waste-collected: uint, ;; Amount in liters
        waste-type: (string-ascii 20),
        recycling-verified: bool,
        contamination-detected: bool,
        collector: principal,
        collection-time: uint, ;; Time taken in minutes
        route-id: uint
    }
)

(define-map authorized-collectors
    { collector: principal }
    { authorized: bool, vehicle-id: (string-ascii 50), specialization: (string-ascii 30) }
)

(define-map recycling-verification
    { verification-id: uint }
    {
        bin-id: uint,
        waste-amount: uint,
        contamination-level: uint, ;; 0-100 percentage
        materials-detected: (list 10 (string-ascii 20)),
        verified-by: principal,
        verification-date: uint,
        reward-eligible: bool
    }
)

(define-map waste-analytics
    { date: uint }
    {
        total-collected: uint,
        recycling-amount: uint,
        organic-amount: uint,
        general-waste: uint,
        routes-completed: uint,
        efficiency-score: uint,
        carbon-footprint: uint
    }
)

;; Define public functions

;; Register new smart bin
(define-public (register-bin (bin-id uint) (location (string-ascii 100)) (bin-type (string-ascii 20)) (capacity uint))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (map-get? smart-bins {bin-id: bin-id})) ERR-INVALID-BIN)
        (asserts! (> capacity u0) ERR-INVALID-BIN)
        (map-set smart-bins
            {bin-id: bin-id}
            {
                location: location,
                bin-type: bin-type,
                capacity: capacity,
                current-fill: u0,
                fill-percentage: u0,
                sensor-active: true,
                last-emptied: stacks-block-height,
                last-updated: stacks-block-height,
                temperature: u20, ;; Default 20C
                maintenance-required: false,
                collection-priority: u1
            }
        )
        (var-set total-bins (+ (var-get total-bins) u1))
        (ok bin-id)
    )
)

;; Update bin sensor data
(define-public (update-bin-status (bin-id uint) (fill-level uint) (temperature uint))
    (let
        (
            (bin (unwrap! (map-get? smart-bins {bin-id: bin-id}) ERR-INVALID-BIN))
            (capacity (get capacity bin))
            (fill-percentage (/ (* fill-level u100) capacity))
            (priority (if (>= fill-percentage u90) u4 
                        (if (>= fill-percentage u75) u3
                          (if (>= fill-percentage u50) u2 u1))))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) 
                     (is-some (map-get? authorized-collectors {collector: tx-sender}))) ERR-NOT-AUTHORIZED)
        (asserts! (<= fill-level capacity) ERR-BIN-FULL)
        
        (map-set smart-bins
            {bin-id: bin-id}
            (merge bin {
                current-fill: fill-level,
                fill-percentage: fill-percentage,
                temperature: temperature,
                last-updated: stacks-block-height,
                collection-priority: priority
            })
        )
        (ok true)
    )
)

;; Create collection route
(define-public (create-route (route-id uint) (name (string-ascii 50)) (bin-list (list 100 uint)) (vehicle (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (map-get? collection-routes {route-id: route-id})) ERR-INVALID-ROUTE)
        (asserts! (> (len bin-list) u0) ERR-INVALID-ROUTE)
        
        (map-set collection-routes
            {route-id: route-id}
            {
                name: name,
                bin-list: bin-list,
                assigned-vehicle: vehicle,
                estimated-duration: u4, ;; 4 hours default
                last-completed: u0,
                route-efficiency: u5, ;; Default efficiency
                fuel-consumption: u50, ;; Default fuel consumption
                driver-assigned: tx-sender,
                is-active: true
            }
        )
        (var-set total-routes (+ (var-get total-routes) u1))
        (ok route-id)
    )
)

;; Record waste collection
(define-public (record-collection 
    (bin-id uint)
    (waste-amount uint)
    (waste-type (string-ascii 20))
    (contamination bool)
    (collection-time uint)
    (route-id uint)
)
    (let
        (
            (bin (unwrap! (map-get? smart-bins {bin-id: bin-id}) ERR-INVALID-BIN))
            (collector-info (map-get? authorized-collectors {collector: tx-sender}))
        )
        (asserts! (is-some collector-info) ERR-NOT-AUTHORIZED)
        (asserts! (> waste-amount u0) ERR-INVALID-WASTE-TYPE)
        
        ;; Record collection
        (map-set collection-records
            {bin-id: bin-id, collection-date: stacks-block-height}
            {
                waste-collected: waste-amount,
                waste-type: waste-type,
                recycling-verified: (not contamination),
                contamination-detected: contamination,
                collector: tx-sender,
                collection-time: collection-time,
                route-id: route-id
            }
        )
        
        ;; Update bin status after collection
        (map-set smart-bins
            {bin-id: bin-id}
            (merge bin {
                current-fill: u0,
                fill-percentage: u0,
                last-emptied: stacks-block-height,
                last-updated: stacks-block-height,
                collection-priority: u1
            })
        )
        (ok true)
    )
)

;; Verify recycling quality
(define-public (verify-recycling 
    (verification-id uint)
    (bin-id uint)
    (waste-amount uint)
    (contamination-level uint)
    (materials (list 10 (string-ascii 20)))
)
    (let
        (
            (collector-info (map-get? authorized-collectors {collector: tx-sender}))
            (reward-eligible (< contamination-level u25)) ;; Less than 25% contamination for rewards
        )
        (asserts! (is-some collector-info) ERR-NOT-AUTHORIZED)
        (asserts! (<= contamination-level u100) ERR-INVALID-WASTE-TYPE)
        
        (map-set recycling-verification
            {verification-id: verification-id}
            {
                bin-id: bin-id,
                waste-amount: waste-amount,
                contamination-level: contamination-level,
                materials-detected: materials,
                verified-by: tx-sender,
                verification-date: stacks-block-height,
                reward-eligible: reward-eligible
            }
        )
        
        ;; Update recycling rate if eligible
        (if reward-eligible
            (var-set recycling-rate (+ (var-get recycling-rate) u1))
            true
        )
        (ok reward-eligible)
    )
)

;; Assign collector to route
(define-public (assign-collector (route-id uint) (collector principal))
    (let
        (
            (route (unwrap! (map-get? collection-routes {route-id: route-id}) ERR-INVALID-ROUTE))
            (collector-info (unwrap! (map-get? authorized-collectors {collector: collector}) ERR-NOT-AUTHORIZED))
        )
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (asserts! (get authorized collector-info) ERR-NOT-AUTHORIZED)
        
        (map-set collection-routes
            {route-id: route-id}
            (merge route {
                driver-assigned: collector
            })
        )
        (ok true)
    )
)

;; Add authorized collector
(define-public (add-collector (collector principal) (vehicle-id (string-ascii 50)) (specialization (string-ascii 30)))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (map-set authorized-collectors
            {collector: collector}
            {authorized: true, vehicle-id: vehicle-id, specialization: specialization}
        )
        (ok true)
    )
)

;; Update route efficiency
(define-public (update-route-efficiency (route-id uint) (efficiency uint) (fuel-used uint))
    (let
        (
            (route (unwrap! (map-get? collection-routes {route-id: route-id}) ERR-INVALID-ROUTE))
            (collector-info (map-get? authorized-collectors {collector: tx-sender}))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-some collector-info)) ERR-NOT-AUTHORIZED)
        (asserts! (<= efficiency u10) ERR-INVALID-ROUTE)
        
        (map-set collection-routes
            {route-id: route-id}
            (merge route {
                route-efficiency: efficiency,
                fuel-consumption: fuel-used,
                last-completed: stacks-block-height
            })
        )
        (ok true)
    )
)

;; Record daily analytics
(define-public (record-daily-analytics 
    (date uint)
    (total-collected uint)
    (recycling-amount uint)
    (organic-amount uint)
    (general-waste uint)
    (routes-completed uint)
)
    (let
        (
            (efficiency-score (if (> total-collected u0) 
                               (/ (* recycling-amount u100) total-collected) u0))
            (carbon-footprint (/ (* routes-completed u50) u10)) ;; Simplified calculation
        )
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        
        (map-set waste-analytics
            {date: date}
            {
                total-collected: total-collected,
                recycling-amount: recycling-amount,
                organic-amount: organic-amount,
                general-waste: general-waste,
                routes-completed: routes-completed,
                efficiency-score: efficiency-score,
                carbon-footprint: carbon-footprint
            }
        )
        (ok true)
    )
)

;; Define read-only functions

;; Get bin details
(define-read-only (get-bin (bin-id uint))
    (map-get? smart-bins {bin-id: bin-id})
)

;; Get collection route
(define-read-only (get-route (route-id uint))
    (map-get? collection-routes {route-id: route-id})
)

;; Get collection record
(define-read-only (get-collection-record (bin-id uint) (date uint))
    (map-get? collection-records {bin-id: bin-id, collection-date: date})
)

;; Get recycling verification
(define-read-only (get-recycling-verification (verification-id uint))
    (map-get? recycling-verification {verification-id: verification-id})
)

;; Get daily analytics
(define-read-only (get-daily-analytics (date uint))
    (map-get? waste-analytics {date: date})
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-bins: (var-get total-bins),
        total-routes: (var-get total-routes),
        recycling-rate: (var-get recycling-rate),
        system-admin: (var-get system-admin)
    }
)

;; Get bins requiring collection (priority >= 3)
(define-read-only (get-high-priority-bins (bin-list (list 100 uint)))
    (filter is-high-priority bin-list)
)

;; Helper function to check high priority
(define-private (is-high-priority (bin-id uint))
    (match (map-get? smart-bins {bin-id: bin-id})
        bin (>= (get collection-priority bin) u3)
        false
    )
)

;; Check if collector is authorized
(define-read-only (is-authorized-collector (collector principal))
    (match (map-get? authorized-collectors {collector: collector})
        entry (get authorized entry)
        false
    )
)

;; title: waste-management-tracking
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

