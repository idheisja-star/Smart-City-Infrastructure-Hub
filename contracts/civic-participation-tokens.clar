;; Smart City Infrastructure Hub - Civic Participation Tokens Contract
;; Reward citizens for reporting issues, participating in surveys, and community engagement

;; Define constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-INSUFFICIENT-BALANCE (err u401))
(define-constant ERR-INVALID-AMOUNT (err u402))
(define-constant ERR-ALREADY-VOTED (err u403))
(define-constant ERR-VOTING-CLOSED (err u404))
(define-constant ERR-INVALID-ISSUE (err u405))
(define-constant ERR-ISSUE-RESOLVED (err u406))

;; Token rewards
(define-constant REWARD-ISSUE-REPORT u10)
(define-constant REWARD-SURVEY-COMPLETE u5)
(define-constant REWARD-VOTING u3)
(define-constant REWARD-VERIFICATION u15)
(define-constant REWARD-COMMUNITY-EVENT u20)

;; Define data variables
(define-data-var total-supply uint u0)
(define-data-var system-admin principal CONTRACT-OWNER)
(define-data-var total-issues uint u0)
(define-data-var total-surveys uint u0)
(define-data-var total-proposals uint u0)

;; Define data maps
(define-map token-balances
    { citizen: principal }
    { balance: uint, total-earned: uint, last-activity: uint }
)

(define-map citizen-profiles
    { citizen: principal }
    {
        name: (string-ascii 50),
        registration-date: uint,
        participation-score: uint, ;; 0-1000 scale
        issues-reported: uint,
        surveys-completed: uint,
        votes-cast: uint,
        verification-tasks: uint,
        community-events: uint,
        reputation-level: uint ;; 1=bronze, 2=silver, 3=gold, 4=platinum
    }
)

(define-map issue-reports
    { issue-id: uint }
    {
        reporter: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        category: (string-ascii 30), ;; "infrastructure", "safety", "environment", "transport"
        location: (string-ascii 100),
        severity: uint, ;; 1=low, 2=medium, 3=high, 4=critical
        status: (string-ascii 20), ;; "open", "investigating", "resolved", "closed"
        reported-at: uint,
        resolved-at: uint,
        upvotes: uint,
        verified-by-admin: bool,
        reward-claimed: bool
    }
)

(define-map surveys
    { survey-id: uint }
    {
        title: (string-ascii 100),
        description: (string-ascii 300),
        created-by: principal,
        created-at: uint,
        deadline: uint,
        target-responses: uint,
        current-responses: uint,
        reward-per-response: uint,
        is-active: bool
    }
)

(define-map survey-responses
    { survey-id: uint, respondent: principal }
    {
        response-data: (string-ascii 1000), ;; JSON-like string
        submitted-at: uint,
        reward-claimed: bool
    }
)

(define-map governance-proposals
    { proposal-id: uint }
    {
        title: (string-ascii 100),
        description: (string-ascii 500),
        proposed-by: principal,
        proposal-type: (string-ascii 30), ;; "budget", "policy", "infrastructure"
        created-at: uint,
        voting-deadline: uint,
        votes-for: uint,
        votes-against: uint,
        votes-abstain: uint,
        total-voters: uint,
        minimum-participation: uint,
        status: (string-ascii 20), ;; "active", "passed", "rejected", "expired"
        execution-date: uint
    }
)

(define-map proposal-votes
    { proposal-id: uint, voter: principal }
    { vote: (string-ascii 10), voted-at: uint, voting-power: uint }
)

(define-map community-events
    { event-id: uint }
    {
        name: (string-ascii 100),
        description: (string-ascii 300),
        organizer: principal,
        event-date: uint,
        location: (string-ascii 100),
        max-participants: uint,
        current-participants: uint,
        reward-per-participant: uint,
        verification-required: bool,
        is-active: bool
    }
)

(define-map event-participants
    { event-id: uint, participant: principal }
    { registered-at: uint, attended: bool, verified-by: principal, reward-claimed: bool }
)

(define-map authorized-verifiers
    { verifier: principal }
    { authorized: bool, organization: (string-ascii 50), verification-count: uint }
)

;; Define public functions

;; Register new citizen
(define-public (register-citizen (name (string-ascii 50)))
    (let
        (
            (existing-profile (map-get? citizen-profiles {citizen: tx-sender}))
        )
        (asserts! (is-none existing-profile) ERR-NOT-AUTHORIZED)
        
        ;; Create citizen profile
        (map-set citizen-profiles
            {citizen: tx-sender}
            {
                name: name,
                registration-date: stacks-block-height,
                participation-score: u0,
                issues-reported: u0,
                surveys-completed: u0,
                votes-cast: u0,
                verification-tasks: u0,
                community-events: u0,
                reputation-level: u1
            }
        )
        
        ;; Initialize token balance
        (map-set token-balances
            {citizen: tx-sender}
            {balance: u0, total-earned: u0, last-activity: stacks-block-height}
        )
        
        (ok true)
    )
)

;; Report community issue
(define-public (report-issue 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (category (string-ascii 30))
    (location (string-ascii 100))
    (severity uint)
)
    (let
        (
            (issue-id (+ (var-get total-issues) u1))
            (citizen (unwrap! (map-get? citizen-profiles {citizen: tx-sender}) ERR-NOT-AUTHORIZED))
        )
        (asserts! (<= severity u4) ERR-INVALID-AMOUNT)
        (asserts! (>= severity u1) ERR-INVALID-AMOUNT)
        
        ;; Create issue report
        (map-set issue-reports
            {issue-id: issue-id}
            {
                reporter: tx-sender,
                title: title,
                description: description,
                category: category,
                location: location,
                severity: severity,
                status: "open",
                reported-at: stacks-block-height,
                resolved-at: u0,
                upvotes: u0,
                verified-by-admin: false,
                reward-claimed: false
            }
        )
        
        ;; Update citizen profile
        (map-set citizen-profiles
            {citizen: tx-sender}
            (merge citizen {
                issues-reported: (+ (get issues-reported citizen) u1),
                participation-score: (+ (get participation-score citizen) u10)
            })
        )
        
        ;; Reward tokens
        (try! (mint-tokens tx-sender REWARD-ISSUE-REPORT))
        
        (var-set total-issues issue-id)
        (ok issue-id)
    )
)

;; Create survey
(define-public (create-survey
    (title (string-ascii 100))
    (description (string-ascii 300))
    (deadline uint)
    (target-responses uint)
    (reward-per-response uint)
)
    (let
        (
            (survey-id (+ (var-get total-surveys) u1))
            (verifier-info (map-get? authorized-verifiers {verifier: tx-sender}))
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-some verifier-info)) ERR-NOT-AUTHORIZED)
        (asserts! (> deadline stacks-block-height) ERR-VOTING-CLOSED)
        (asserts! (> target-responses u0) ERR-INVALID-AMOUNT)
        
        (map-set surveys
            {survey-id: survey-id}
            {
                title: title,
                description: description,
                created-by: tx-sender,
                created-at: stacks-block-height,
                deadline: deadline,
                target-responses: target-responses,
                current-responses: u0,
                reward-per-response: reward-per-response,
                is-active: true
            }
        )
        
        (var-set total-surveys survey-id)
        (ok survey-id)
    )
)

;; Respond to survey
(define-public (respond-survey (survey-id uint) (response-data (string-ascii 1000)))
    (let
        (
            (survey (unwrap! (map-get? surveys {survey-id: survey-id}) ERR-INVALID-ISSUE))
            (citizen (unwrap! (map-get? citizen-profiles {citizen: tx-sender}) ERR-NOT-AUTHORIZED))
            (existing-response (map-get? survey-responses {survey-id: survey-id, respondent: tx-sender}))
        )
        (asserts! (is-none existing-response) ERR-ALREADY-VOTED)
        (asserts! (get is-active survey) ERR-VOTING-CLOSED)
        (asserts! (< stacks-block-height (get deadline survey)) ERR-VOTING-CLOSED)
        
        ;; Record response
        (map-set survey-responses
            {survey-id: survey-id, respondent: tx-sender}
            {
                response-data: response-data,
                submitted-at: stacks-block-height,
                reward-claimed: false
            }
        )
        
        ;; Update survey stats
        (map-set surveys
            {survey-id: survey-id}
            (merge survey {
                current-responses: (+ (get current-responses survey) u1)
            })
        )
        
        ;; Update citizen profile
        (map-set citizen-profiles
            {citizen: tx-sender}
            (merge citizen {
                surveys-completed: (+ (get surveys-completed citizen) u1),
                participation-score: (+ (get participation-score citizen) u5)
            })
        )
        
        ;; Reward tokens
        (try! (mint-tokens tx-sender (get reward-per-response survey)))
        
        (ok true)
    )
)

;; Create governance proposal
(define-public (create-proposal
    (title (string-ascii 100))
    (description (string-ascii 500))
    (proposal-type (string-ascii 30))
    (voting-deadline uint)
    (minimum-participation uint)
)
    (let
        (
            (proposal-id (+ (var-get total-proposals) u1))
            (citizen (unwrap! (map-get? citizen-profiles {citizen: tx-sender}) ERR-NOT-AUTHORIZED))
        )
        (asserts! (> voting-deadline stacks-block-height) ERR-VOTING-CLOSED)
        (asserts! (>= (get reputation-level citizen) u2) ERR-NOT-AUTHORIZED) ;; Silver level required
        
        (map-set governance-proposals
            {proposal-id: proposal-id}
            {
                title: title,
                description: description,
                proposed-by: tx-sender,
                proposal-type: proposal-type,
                created-at: stacks-block-height,
                voting-deadline: voting-deadline,
                votes-for: u0,
                votes-against: u0,
                votes-abstain: u0,
                total-voters: u0,
                minimum-participation: minimum-participation,
                status: "active",
                execution-date: u0
            }
        )
        
        (var-set total-proposals proposal-id)
        (ok proposal-id)
    )
)

;; Vote on proposal
(define-public (vote-proposal (proposal-id uint) (vote (string-ascii 10)))
    (let
        (
            (proposal (unwrap! (map-get? governance-proposals {proposal-id: proposal-id}) ERR-INVALID-ISSUE))
            (citizen (unwrap! (map-get? citizen-profiles {citizen: tx-sender}) ERR-NOT-AUTHORIZED))
            (existing-vote (map-get? proposal-votes {proposal-id: proposal-id, voter: tx-sender}))
            (voting-power (get participation-score citizen))
        )
        (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
        (asserts! (is-eq (get status proposal) "active") ERR-VOTING-CLOSED)
        (asserts! (< stacks-block-height (get voting-deadline proposal)) ERR-VOTING-CLOSED)
        
        ;; Record vote
        (map-set proposal-votes
            {proposal-id: proposal-id, voter: tx-sender}
            {
                vote: vote,
                voted-at: stacks-block-height,
                voting-power: voting-power
            }
        )
        
        ;; Update proposal vote counts
        (let
            (
                (updated-proposal
                    (if (is-eq vote "for")
                        (merge proposal {
                            votes-for: (+ (get votes-for proposal) u1),
                            total-voters: (+ (get total-voters proposal) u1)
                        })
                        (if (is-eq vote "against")
                            (merge proposal {
                                votes-against: (+ (get votes-against proposal) u1),
                                total-voters: (+ (get total-voters proposal) u1)
                            })
                            (merge proposal {
                                votes-abstain: (+ (get votes-abstain proposal) u1),
                                total-voters: (+ (get total-voters proposal) u1)
                            })
                        )
                    )
                )
            )
            (map-set governance-proposals {proposal-id: proposal-id} updated-proposal)
        )
        
        ;; Update citizen profile
        (map-set citizen-profiles
            {citizen: tx-sender}
            (merge citizen {
                votes-cast: (+ (get votes-cast citizen) u1),
                participation-score: (+ (get participation-score citizen) u3)
            })
        )
        
        ;; Reward tokens
        (try! (mint-tokens tx-sender REWARD-VOTING))
        
        (ok true)
    )
)

;; Mint tokens (internal function)
(define-private (mint-tokens (recipient principal) (amount uint))
    (let
        (
            (current-balance (default-to {balance: u0, total-earned: u0, last-activity: u0}
                               (map-get? token-balances {citizen: recipient})))
        )
        (map-set token-balances
            {citizen: recipient}
            {
                balance: (+ (get balance current-balance) amount),
                total-earned: (+ (get total-earned current-balance) amount),
                last-activity: stacks-block-height
            }
        )
        (var-set total-supply (+ (var-get total-supply) amount))
        (ok true)
    )
)

;; Transfer tokens between citizens
(define-public (transfer-tokens (recipient principal) (amount uint))
    (let
        (
            (sender-balance (unwrap! (map-get? token-balances {citizen: tx-sender}) ERR-NOT-AUTHORIZED))
            (recipient-balance (default-to {balance: u0, total-earned: u0, last-activity: u0}
                                 (map-get? token-balances {citizen: recipient})))
        )
        (asserts! (>= (get balance sender-balance) amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        
        ;; Update sender balance
        (map-set token-balances
            {citizen: tx-sender}
            (merge sender-balance {
                balance: (- (get balance sender-balance) amount),
                last-activity: stacks-block-height
            })
        )
        
        ;; Update recipient balance
        (map-set token-balances
            {citizen: recipient}
            (merge recipient-balance {
                balance: (+ (get balance recipient-balance) amount),
                last-activity: stacks-block-height
            })
        )
        
        (ok true)
    )
)

;; Add authorized verifier
(define-public (add-verifier (verifier principal) (organization (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (map-set authorized-verifiers
            {verifier: verifier}
            {authorized: true, organization: organization, verification-count: u0}
        )
        (ok true)
    )
)

;; Update citizen reputation level
(define-public (update-reputation-level (citizen principal))
    (let
        (
            (profile (unwrap! (map-get? citizen-profiles {citizen: citizen}) ERR-NOT-AUTHORIZED))
            (score (get participation-score profile))
            (new-level (if (>= score u750) u4 ;; Platinum
                         (if (>= score u500) u3 ;; Gold
                           (if (>= score u250) u2 u1)))) ;; Silver or Bronze
        )
        (asserts! (or (is-eq tx-sender (var-get system-admin)) (is-eq tx-sender citizen)) ERR-NOT-AUTHORIZED)
        
        (map-set citizen-profiles
            {citizen: citizen}
            (merge profile {
                reputation-level: new-level
            })
        )
        (ok new-level)
    )
)

;; Define read-only functions

;; Get citizen profile
(define-read-only (get-citizen-profile (citizen principal))
    (map-get? citizen-profiles {citizen: citizen})
)

;; Get token balance
(define-read-only (get-token-balance (citizen principal))
    (match (map-get? token-balances {citizen: citizen})
        balance (get balance balance)
        u0
    )
)

;; Get issue report
(define-read-only (get-issue-report (issue-id uint))
    (map-get? issue-reports {issue-id: issue-id})
)

;; Get survey
(define-read-only (get-survey (survey-id uint))
    (map-get? surveys {survey-id: survey-id})
)

;; Get proposal
(define-read-only (get-proposal (proposal-id uint))
    (map-get? governance-proposals {proposal-id: proposal-id})
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-supply: (var-get total-supply),
        total-issues: (var-get total-issues),
        total-surveys: (var-get total-surveys),
        total-proposals: (var-get total-proposals),
        system-admin: (var-get system-admin)
    }
)

;; Check if verifier is authorized
(define-read-only (is-authorized-verifier (verifier principal))
    (match (map-get? authorized-verifiers {verifier: verifier})
        entry (get authorized entry)
        false
    )
)

;; Get reputation level name
(define-read-only (get-reputation-name (level uint))
    (if (is-eq level u4) "Platinum"
        (if (is-eq level u3) "Gold"
            (if (is-eq level u2) "Silver"
                "Bronze"
            )
        )
    )
)

;; title: civic-participation-tokens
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

