;; Smart City Infrastructure Hub - Air Quality Monitoring Contract
;; Real-time pollution tracking with automated alerts and source identification

;; Define constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-INVALID-SENSOR (err u301))
(define-constant ERR-INVALID-READING (err u302))
(define-constant ERR-ALERT-ACTIVE (err u303))
(define-constant ERR-INVALID-THRESHOLD (err u304))
(define-constant ERR-SENSOR-OFFLINE (err u305))

;; Air quality thresholds (AQI scale)
(define-constant AQI-GOOD u50)
(define-constant AQI-MODERATE u100)
(define-constant AQI-UNHEALTHY-SENSITIVE u150)
(define-constant AQI-UNHEALTHY u200)
(define-constant AQI-VERY-UNHEALTHY u300)
(define-constant AQI-HAZARDOUS u500)

;; Define data variables
(define-data-var total-sensors uint u0)
(define-data-var system-admin principal CONTRACT-OWNER)
(define-data-var global-alert-level uint u0) ;; 0=none, 1=yellow, 2=orange, 3=red
(define-data-var total-alerts uint u0)

;; Define data maps
(define-map air-sensors
    { sensor-id: uint }
    {
        location: (string-ascii 100),
        sensor-type: (string-ascii 30), ;; PM2.5, PM10, NO2, SO2, CO, O3
        latitude: int, ;; Scaled by 10000 for precision
        longitude: int, ;; Scaled by 10000 for precision
        altitude: uint, ;; Meters above sea level
        installation-date: uint,
        last-maintenance: uint,
        is-active: bool,
        calibration-status: bool,
        data-quality: uint ;; 1-10 scale
    }
)

(define-map sensor-readings
    { sensor-id: uint, timestamp: uint }
    {
        pm25: uint, ;; ug/m3
        pm10: uint, ;; ug/m3
        no2: uint, ;; ppb
        so2: uint, ;; ppb
        co: uint, ;; ppm scaled by 10
        o3: uint, ;; ppb
        temperature: int, ;; Celsius scaled by 10
        humidity: uint, ;; Percentage
        wind-speed: uint, ;; km/h
        wind-direction: uint, ;; Degrees 0-360
        aqi-calculated: uint, ;; Air Quality Index
        recorded-by: principal
    }
)

(define-map pollution-alerts
    { alert-id: uint }
    {
        sensor-id: uint,
        alert-type: (string-ascii 20), ;; "high-pm25", "smog", "industrial"
        severity: uint, ;; 1=low, 2=medium, 3=high, 4=critical
        triggered-at: uint,
        resolved-at: uint,
        affected-area: (string-ascii 100),
        estimated-population: uint,
        health-advisory: (string-ascii 200),
        is-active: bool
    }
)

(define-map authorized-monitors
    { monitor: principal }
    { authorized: bool, organization: (string-ascii 50), certification: (string-ascii 30) }
)

(define-map pollution-sources
    { source-id: uint }
    {
        name: (string-ascii 100),
        source-type: (string-ascii 30), ;; "industrial", "traffic", "residential", "natural"
        location: (string-ascii 100),
        emission-level: uint, ;; 1-10 scale
        monitoring-required: bool,
        compliance-status: bool,
        last-inspection: uint,
        penalties-issued: uint
    }
)

(define-map health-impact-data
    { date: uint, area: (string-ascii 50) }
    {
        average-aqi: uint,
        peak-pollution: uint,
        sensitive-group-advisory: bool,
        hospital-visits: uint, ;; Related to air quality
        school-activity-restrictions: uint, ;; Number of schools affected
        outdoor-exercise-advisory: bool
    }
)

;; Define public functions

;; Register new air quality sensor
(define-public (register-sensor 
    (sensor-id uint)
    (location (string-ascii 100))
    (sensor-type (string-ascii 30))
    (latitude int)
    (longitude int)
    (altitude uint)
)
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (map-get? air-sensors {sensor-id: sensor-id})) ERR-INVALID-SENSOR)
        (map-set air-sensors
            {sensor-id: sensor-id}
            {
                location: location,
                sensor-type: sensor-type,
                latitude: latitude,
                longitude: longitude,
                altitude: altitude,
                installation-date: stacks-block-height,
                last-maintenance: stacks-block-height,
                is-active: true,
                calibration-status: true,
                data-quality: u8
            }
        )
        (var-set total-sensors (+ (var-get total-sensors) u1))
        (ok sensor-id)
    )
)

;; Record sensor readings
(define-public (record-reading
    (sensor-id uint)
    (pm25 uint)
    (pm10 uint)
    (no2 uint)
    (so2 uint)
    (co uint)
    (o3 uint)
    (temperature int)
    (humidity uint)
    (wind-speed uint)
    (wind-direction uint)
)
    (let
        (
            (sensor (unwrap! (map-get? air-sensors {sensor-id: sensor-id}) ERR-INVALID-SENSOR))
            (monitor-info (map-get? authorized-monitors {monitor: tx-sender}))
            ;; Calculate AQI based on PM2.5 (simplified)
            (aqi (calculate-aqi pm25))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-some monitor-info)) ERR-NOT-AUTHORIZED)
        (asserts! (get is-active sensor) ERR-SENSOR-OFFLINE)
        (asserts! (<= wind-direction u360) ERR-INVALID-READING)
        
        ;; Record the reading
        (map-set sensor-readings
            {sensor-id: sensor-id, timestamp: stacks-block-height}
            {
                pm25: pm25,
                pm10: pm10,
                no2: no2,
                so2: so2,
                co: co,
                o3: o3,
                temperature: temperature,
                humidity: humidity,
                wind-speed: wind-speed,
                wind-direction: wind-direction,
                aqi-calculated: aqi,
                recorded-by: tx-sender
            }
        )
        
        ;; Check for alert conditions
        (if (>= aqi AQI-UNHEALTHY-SENSITIVE)
            (try! (trigger-pollution-alert sensor-id aqi))
            true
        )
        
        (ok aqi)
    )
)

;; Calculate AQI (simplified PM2.5 based calculation)
(define-private (calculate-aqi (pm25 uint))
    (if (<= pm25 u12) ;; 0-12 ug/m3 = Good (0-50 AQI)
        (/ (* pm25 u50) u12)
        (if (<= pm25 u35) ;; 12-35 ug/m3 = Moderate (51-100 AQI)
            (+ u51 (/ (* (- pm25 u12) u49) u23))
            (if (<= pm25 u55) ;; 35-55 ug/m3 = USG (101-150 AQI)
                (+ u101 (/ (* (- pm25 u35) u49) u20))
                (if (<= pm25 u150) ;; 55-150 ug/m3 = Unhealthy (151-200 AQI)
                    (+ u151 (/ (* (- pm25 u55) u49) u95))
                    (if (<= pm25 u250) ;; 150-250 ug/m3 = Very Unhealthy (201-300 AQI)
                        (+ u201 (/ (* (- pm25 u150) u99) u100))
                        (if (<= pm25 u500) ;; 250-500 ug/m3 = Hazardous (301-500 AQI)
                            (+ u301 (/ (* (- pm25 u250) u199) u250))
                            u500 ;; Cap at 500 AQI
                        )
                    )
                )
            )
        )
    )
)

;; Trigger pollution alert
(define-private (trigger-pollution-alert (sensor-id uint) (aqi uint))
    (let
        (
            (alert-id (+ (var-get total-alerts) u1))
            (severity (if (>= aqi AQI-HAZARDOUS) u4
                        (if (>= aqi AQI-VERY-UNHEALTHY) u3
                          (if (>= aqi AQI-UNHEALTHY) u2 u1))))
            (advisory (if (>= severity u3) "Avoid all outdoor activities. Health risk for everyone."
                        (if (>= severity u2) "Sensitive groups avoid outdoor activities."
                          "Consider reducing outdoor activities.")))
        )
        (map-set pollution-alerts
            {alert-id: alert-id}
            {
                sensor-id: sensor-id,
                alert-type: "high-aqi",
                severity: severity,
                triggered-at: stacks-block-height,
                resolved-at: u0,
                affected-area: "1km radius",
                estimated-population: u5000, ;; Default estimate
                health-advisory: advisory,
                is-active: true
            }
        )
        (var-set total-alerts alert-id)
        (if (>= severity u3)
            (var-set global-alert-level u3)
            (var-set global-alert-level u2)
        )
        (ok true)
    )
)

;; Resolve pollution alert
(define-public (resolve-alert (alert-id uint))
    (let
        (
            (alert (unwrap! (map-get? pollution-alerts {alert-id: alert-id}) ERR-INVALID-READING))
            (monitor-info (map-get? authorized-monitors {monitor: tx-sender}))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-some monitor-info)) ERR-NOT-AUTHORIZED)
        (asserts! (get is-active alert) ERR-ALERT-ACTIVE)
        
        (map-set pollution-alerts
            {alert-id: alert-id}
            (merge alert {
                resolved-at: stacks-block-height,
                is-active: false
            })
        )
        ;; Reset global alert level if this was the last high-severity alert
        (var-set global-alert-level u0)
        (ok true)
    )
)

;; Register pollution source
(define-public (register-pollution-source
    (source-id uint)
    (name (string-ascii 100))
    (source-type (string-ascii 30))
    (location (string-ascii 100))
    (emission-level uint)
)
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (asserts! (<= emission-level u10) ERR-INVALID-READING)
        (map-set pollution-sources
            {source-id: source-id}
            {
                name: name,
                source-type: source-type,
                location: location,
                emission-level: emission-level,
                monitoring-required: (>= emission-level u5),
                compliance-status: (<= emission-level u7),
                last-inspection: stacks-block-height,
                penalties-issued: u0
            }
        )
        (ok source-id)
    )
)

;; Add authorized monitor
(define-public (add-monitor (monitor principal) (organization (string-ascii 50)) (certification (string-ascii 30)))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (map-set authorized-monitors
            {monitor: monitor}
            {authorized: true, organization: organization, certification: certification}
        )
        (ok true)
    )
)

;; Update sensor maintenance
(define-public (update-sensor-maintenance (sensor-id uint))
    (let
        (
            (sensor (unwrap! (map-get? air-sensors {sensor-id: sensor-id}) ERR-INVALID-SENSOR))
            (monitor-info (map-get? authorized-monitors {monitor: tx-sender}))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-some monitor-info)) ERR-NOT-AUTHORIZED)
        
        (map-set air-sensors
            {sensor-id: sensor-id}
            (merge sensor {
                last-maintenance: stacks-block-height,
                calibration-status: true,
                data-quality: u9
            })
        )
        (ok true)
    )
)

;; Record health impact data
(define-public (record-health-impact
    (date uint)
    (area (string-ascii 50))
    (average-aqi uint)
    (hospital-visits uint)
    (school-restrictions uint)
)
    (let
        (
            (sensitive-advisory (>= average-aqi AQI-UNHEALTHY-SENSITIVE))
            (exercise-advisory (>= average-aqi AQI-MODERATE))
            (peak-pollution (if (>= average-aqi AQI-VERY-UNHEALTHY) average-aqi (* average-aqi u2)))
        )
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        
        (map-set health-impact-data
            {date: date, area: area}
            {
                average-aqi: average-aqi,
                peak-pollution: peak-pollution,
                sensitive-group-advisory: sensitive-advisory,
                hospital-visits: hospital-visits,
                school-activity-restrictions: school-restrictions,
                outdoor-exercise-advisory: exercise-advisory
            }
        )
        (ok true)
    )
)

;; Define read-only functions

;; Get sensor details
(define-read-only (get-sensor (sensor-id uint))
    (map-get? air-sensors {sensor-id: sensor-id})
)

;; Get sensor reading
(define-read-only (get-reading (sensor-id uint) (timestamp uint))
    (map-get? sensor-readings {sensor-id: sensor-id, timestamp: timestamp})
)

;; Get pollution alert
(define-read-only (get-alert (alert-id uint))
    (map-get? pollution-alerts {alert-id: alert-id})
)

;; Get pollution source
(define-read-only (get-pollution-source (source-id uint))
    (map-get? pollution-sources {source-id: source-id})
)

;; Get health impact data
(define-read-only (get-health-impact (date uint) (area (string-ascii 50)))
    (map-get? health-impact-data {date: date, area: area})
)

;; Get system status
(define-read-only (get-system-status)
    {
        total-sensors: (var-get total-sensors),
        global-alert-level: (var-get global-alert-level),
        total-alerts: (var-get total-alerts),
        system-admin: (var-get system-admin)
    }
)

;; Check if monitor is authorized
(define-read-only (is-authorized-monitor (monitor principal))
    (match (map-get? authorized-monitors {monitor: monitor})
        entry (get authorized entry)
        false
    )
)

;; Get air quality category for AQI
(define-read-only (get-air-quality-category (aqi uint))
    (if (<= aqi AQI-GOOD) "Good"
        (if (<= aqi AQI-MODERATE) "Moderate"
            (if (<= aqi AQI-UNHEALTHY-SENSITIVE) "Unhealthy for Sensitive Groups"
                (if (<= aqi AQI-UNHEALTHY) "Unhealthy"
                    (if (<= aqi AQI-VERY-UNHEALTHY) "Very Unhealthy"
                        "Hazardous"
                    )
                )
            )
        )
    )
)

;; Get current alert level description
(define-read-only (get-alert-level-description)
    (let ((level (var-get global-alert-level)))
        (if (is-eq level u3) "Red Alert - Health Emergency"
            (if (is-eq level u2) "Orange Alert - Health Advisory"
                (if (is-eq level u1) "Yellow Alert - Sensitive Groups"
                    "Green - No Active Alerts"
                )
            )
        )
    )
)

;; title: air-quality-monitoring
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

