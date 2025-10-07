;; title: funding-contract
;; version: 1.0.0
;; summary: Smart contract to allocate funds to approved AI research projects
;; description: This contract manages grant applications, community review processes,
;;              milestone-based fund distribution, and project performance tracking

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u4001))
(define-constant ERR-APPLICATION-NOT-FOUND (err u4002))
(define-constant ERR-INVALID-APPLICATION (err u4003))
(define-constant ERR-INSUFFICIENT-FUNDS (err u4004))
(define-constant ERR-APPLICATION-CLOSED (err u4005))
(define-constant ERR-MILESTONE-NOT-READY (err u4006))
(define-constant ERR-ALREADY-REVIEWED (err u4007))
(define-constant ERR-INVALID-AMOUNT (err u4008))
(define-constant ERR-PROJECT-NOT-APPROVED (err u4009))
(define-constant ERR-MILESTONE-NOT-FOUND (err u4010))
(define-constant ERR-FUNDS-ALREADY-RELEASED (err u4011))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-APPLICATION-STAKE u500000) ;; 0.5 STX in microSTX
(define-constant REVIEW-PERIOD u1008) ;; blocks (~7 days)
(define-constant MIN-REVIEWERS u3)
(define-constant APPROVAL-THRESHOLD u70) ;; 70% approval rate required
(define-constant MAX-GRANT-AMOUNT u500000000000) ;; 500,000 STX in microSTX
(define-constant MIN-GRANT-AMOUNT u5000000000) ;; 5,000 STX in microSTX

;; Application states
(define-constant APP-STATE-SUBMITTED "submitted")
(define-constant APP-STATE-REVIEW "under-review")
(define-constant APP-STATE-APPROVED "approved")
(define-constant APP-STATE-REJECTED "rejected")
(define-constant APP-STATE-ACTIVE "active")
(define-constant APP-STATE-COMPLETED "completed")
(define-constant APP-STATE-CANCELLED "cancelled")

;; Grant categories
(define-constant CATEGORY-BASIC-RESEARCH "basic-research")
(define-constant CATEGORY-SAFETY-RESEARCH "safety-research")
(define-constant CATEGORY-ETHICS-STUDIES "ethics-studies")
(define-constant CATEGORY-OPEN-SOURCE-TOOLS "open-source-tools")

;; Data variables
(define-data-var next-application-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var total-applications uint u0)
(define-data-var total-funded-amount uint u0)
(define-data-var available-funds uint u0)
(define-data-var funding-active bool true)
(define-data-var next-reviewer-id uint u1)

;; Data maps
;; Store grant applications
(define-map grant-applications
  { application-id: uint }
  {
    title: (string-ascii 150),
    description: (string-ascii 1000),
    category: (string-ascii 30),
    applicant: principal,
    institution: (string-ascii 100),
    requested-amount: uint,
    duration-months: uint,
    stake-amount: uint,
    created-at: uint,
    review-deadline: uint,
    state: (string-ascii 15),
    approval-score: uint,
    total-reviews: uint,
    approved-amount: uint,
    milestones-count: uint,
    completed-milestones: uint,
    funds-released: uint
  }
)

;; Track application reviews
(define-map application-reviews
  { application-id: uint, reviewer: principal }
  {
    technical-score: uint,
    feasibility-score: uint,
    impact-score: uint,
    ethics-score: uint,
    overall-score: uint,
    comments: (string-ascii 500),
    recommendation: bool,
    timestamp: uint
  }
)

;; Store project milestones
(define-map project-milestones
  { application-id: uint, milestone-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 300),
    funding-percentage: uint,
    target-completion: uint,
    actual-completion: uint,
    deliverables: (string-ascii 500),
    completed: bool,
    funds-released: bool,
    release-amount: uint
  }
)

;; Track reviewers and their expertise
(define-map reviewers
  { reviewer: principal }
  {
    expertise-areas: (list 5 (string-ascii 30)),
    total-reviews: uint,
    average-score: uint,
    reputation: uint,
    active: bool,
    registered-at: uint
  }
)

;; Fund allocation tracking
(define-map fund-allocations
  { application-id: uint }
  {
    total-allocated: uint,
    funds-released: uint,
    remaining-funds: uint,
    last-release: uint,
    release-count: uint
  }
)

;; Grant category configurations
(define-map grant-categories
  { category: (string-ascii 30) }
  {
    min-amount: uint,
    max-amount: uint,
    min-duration: uint,
    max-duration: uint,
    required-reviewers: uint,
    approval-threshold: uint,
    active: bool
  }
)

;; Initialize grant categories
(define-private (init-grant-categories)
  (begin
    ;; Basic Research
    (map-set grant-categories
      { category: CATEGORY-BASIC-RESEARCH }
      {
        min-amount: MIN-GRANT-AMOUNT,
        max-amount: u100000000000, ;; 100,000 STX
        min-duration: u6,
        max-duration: u36,
        required-reviewers: u3,
        approval-threshold: u70,
        active: true
      }
    )
    ;; Safety Research
    (map-set grant-categories
      { category: CATEGORY-SAFETY-RESEARCH }
      {
        min-amount: MIN-GRANT-AMOUNT,
        max-amount: MAX-GRANT-AMOUNT,
        min-duration: u12,
        max-duration: u48,
        required-reviewers: u5,
        approval-threshold: u80,
        active: true
      }
    )
    ;; Ethics Studies
    (map-set grant-categories
      { category: CATEGORY-ETHICS-STUDIES }
      {
        min-amount: u10000000000, ;; 10,000 STX
        max-amount: u50000000000, ;; 50,000 STX
        min-duration: u6,
        max-duration: u24,
        required-reviewers: u3,
        approval-threshold: u75,
        active: true
      }
    )
    ;; Open Source Tools
    (map-set grant-categories
      { category: CATEGORY-OPEN-SOURCE-TOOLS }
      {
        min-amount: MIN-GRANT-AMOUNT,
        max-amount: u25000000000, ;; 25,000 STX
        min-duration: u3,
        max-duration: u18,
        required-reviewers: u3,
        approval-threshold: u65,
        active: true
      }
    )
  )
)

;; Submit grant application
(define-public (submit-application
    (title (string-ascii 150))
    (description (string-ascii 1000))
    (category (string-ascii 30))
    (institution (string-ascii 100))
    (requested-amount uint)
    (duration-months uint)
    (stake-amount uint)
  )
  (let
    (
      (application-id (var-get next-application-id))
      (category-info (unwrap! (map-get? grant-categories { category: category }) ERR-INVALID-APPLICATION))
    )
    (asserts! (var-get funding-active) ERR-UNAUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-APPLICATION)
    (asserts! (> (len description) u0) ERR-INVALID-APPLICATION)
    (asserts! (get active category-info) ERR-INVALID-APPLICATION)
    (asserts! (>= requested-amount (get min-amount category-info)) ERR-INVALID-AMOUNT)
    (asserts! (<= requested-amount (get max-amount category-info)) ERR-INVALID-AMOUNT)
    (asserts! (>= duration-months (get min-duration category-info)) ERR-INVALID-APPLICATION)
    (asserts! (<= duration-months (get max-duration category-info)) ERR-INVALID-APPLICATION)
    (asserts! (>= stake-amount MIN-APPLICATION-STAKE) ERR-INVALID-AMOUNT)
    (asserts! (<= requested-amount (var-get available-funds)) ERR-INSUFFICIENT-FUNDS)
    
    ;; Store the application
    (map-set grant-applications
      { application-id: application-id }
      {
        title: title,
        description: description,
        category: category,
        applicant: tx-sender,
        institution: institution,
        requested-amount: requested-amount,
        duration-months: duration-months,
        stake-amount: stake-amount,
        created-at: stacks-block-height,
        review-deadline: (+ stacks-block-height REVIEW-PERIOD),
        state: APP-STATE-SUBMITTED,
        approval-score: u0,
        total-reviews: u0,
        approved-amount: u0,
        milestones-count: u0,
        completed-milestones: u0,
        funds-released: u0
      }
    )
    
    ;; Update counters
    (var-set next-application-id (+ application-id u1))
    (var-set total-applications (+ (var-get total-applications) u1))
    
    (ok application-id)
  )
)

;; Register as a reviewer
(define-public (register-reviewer (expertise-areas (list 5 (string-ascii 30))))
  (begin
    (asserts! (var-get funding-active) ERR-UNAUTHORIZED)
    (asserts! (> (len expertise-areas) u0) ERR-INVALID-APPLICATION)
    
    (map-set reviewers
      { reviewer: tx-sender }
      {
        expertise-areas: expertise-areas,
        total-reviews: u0,
        average-score: u0,
        reputation: u50,
        active: true,
        registered-at: stacks-block-height
      }
    )
    
    (var-set next-reviewer-id (+ (var-get next-reviewer-id) u1))
    (ok true)
  )
)

;; Submit application review
(define-public (submit-review
    (application-id uint)
    (technical-score uint)
    (feasibility-score uint)
    (impact-score uint)
    (ethics-score uint)
    (comments (string-ascii 500))
  )
  (let
    (
      (application (unwrap! (map-get? grant-applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
      (reviewer-info (unwrap! (map-get? reviewers { reviewer: tx-sender }) ERR-UNAUTHORIZED))
      (overall-score (/ (+ technical-score feasibility-score impact-score ethics-score) u4))
      (recommendation (>= overall-score u70))
    )
    (asserts! (get active reviewer-info) ERR-UNAUTHORIZED)
    (asserts! (or (is-eq (get state application) APP-STATE-SUBMITTED)
                  (is-eq (get state application) APP-STATE-REVIEW)) ERR-APPLICATION-CLOSED)
    (asserts! (<= stacks-block-height (get review-deadline application)) ERR-APPLICATION-CLOSED)
    (asserts! (is-none (map-get? application-reviews { application-id: application-id, reviewer: tx-sender })) ERR-ALREADY-REVIEWED)
    (asserts! (<= technical-score u100) ERR-INVALID-APPLICATION)
    (asserts! (<= feasibility-score u100) ERR-INVALID-APPLICATION)
    (asserts! (<= impact-score u100) ERR-INVALID-APPLICATION)
    (asserts! (<= ethics-score u100) ERR-INVALID-APPLICATION)
    
    ;; Store the review
    (map-set application-reviews
      { application-id: application-id, reviewer: tx-sender }
      {
        technical-score: technical-score,
        feasibility-score: feasibility-score,
        impact-score: impact-score,
        ethics-score: ethics-score,
        overall-score: overall-score,
        comments: comments,
        recommendation: recommendation,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update application with new review data
    (let
      (
        (new-total-reviews (+ (get total-reviews application) u1))
        (new-approval-score (if recommendation 
                              (+ (get approval-score application) u1)
                              (get approval-score application)))
      )
      (map-set grant-applications
        { application-id: application-id }
        (merge application
          {
            state: APP-STATE-REVIEW,
            total-reviews: new-total-reviews,
            approval-score: new-approval-score
          }
        )
      )
    )
    
    ;; Update reviewer stats
    (map-set reviewers
      { reviewer: tx-sender }
      (merge reviewer-info
        {
          total-reviews: (+ (get total-reviews reviewer-info) u1),
          average-score: (/ (+ (* (get average-score reviewer-info) (get total-reviews reviewer-info)) overall-score)
                           (+ (get total-reviews reviewer-info) u1))
        }
      )
    )
    
    (ok true)
  )
)

;; Finalize application after review period
(define-public (finalize-application (application-id uint))
  (let
    (
      (application (unwrap! (map-get? grant-applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
      (category-info (unwrap! (map-get? grant-categories { category: (get category application) }) ERR-INVALID-APPLICATION))
      (required-reviews (get required-reviewers category-info))
      (approval-threshold (get approval-threshold category-info))
      (approval-rate (if (> (get total-reviews application) u0)
                      (/ (* (get approval-score application) u100) (get total-reviews application))
                      u0))
      (application-approved (and
                              (>= (get total-reviews application) required-reviews)
                              (>= approval-rate approval-threshold)))
    )
    (asserts! (is-eq (get state application) APP-STATE-REVIEW) ERR-INVALID-APPLICATION)
    (asserts! (> stacks-block-height (get review-deadline application)) ERR-APPLICATION-CLOSED)
    
    (let
      (
        (new-state (if application-approved APP-STATE-APPROVED APP-STATE-REJECTED))
        (approved-amount (if application-approved (get requested-amount application) u0))
      )
      (map-set grant-applications
        { application-id: application-id }
        (merge application
          {
            state: new-state,
            approved-amount: approved-amount
          }
        )
      )
      
      ;; If approved, set up fund allocation
      (if application-approved
        (map-set fund-allocations
          { application-id: application-id }
          {
            total-allocated: approved-amount,
            funds-released: u0,
            remaining-funds: approved-amount,
            last-release: u0,
            release-count: u0
          }
        )
        true
      )
      
      (ok application-approved)
    )
  )
)

;; Create project milestone
(define-public (create-milestone
    (application-id uint)
    (title (string-ascii 100))
    (description (string-ascii 300))
    (funding-percentage uint)
    (target-completion uint)
    (deliverables (string-ascii 500))
  )
  (let
    (
      (application (unwrap! (map-get? grant-applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
      (milestone-id (var-get next-milestone-id))
      (approved-amount (get approved-amount application))
      (release-amount (/ (* approved-amount funding-percentage) u100))
    )
    (asserts! (is-eq tx-sender (get applicant application)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state application) APP-STATE-APPROVED) ERR-PROJECT-NOT-APPROVED)
    (asserts! (<= funding-percentage u100) ERR-INVALID-APPLICATION)
    (asserts! (> target-completion stacks-block-height) ERR-INVALID-APPLICATION)
    
    ;; Store the milestone
    (map-set project-milestones
      { application-id: application-id, milestone-id: milestone-id }
      {
        title: title,
        description: description,
        funding-percentage: funding-percentage,
        target-completion: target-completion,
        actual-completion: u0,
        deliverables: deliverables,
        completed: false,
        funds-released: false,
        release-amount: release-amount
      }
    )
    
    ;; Update application milestone count
    (map-set grant-applications
      { application-id: application-id }
      (merge application { milestones-count: (+ (get milestones-count application) u1) })
    )
    
    (var-set next-milestone-id (+ milestone-id u1))
    (ok milestone-id)
  )
)

;; Complete milestone and request funds
(define-public (complete-milestone (application-id uint) (milestone-id uint))
  (let
    (
      (application (unwrap! (map-get? grant-applications { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
      (milestone (unwrap! (map-get? project-milestones { application-id: application-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
      (allocation (unwrap! (map-get? fund-allocations { application-id: application-id }) ERR-APPLICATION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get applicant application)) ERR-UNAUTHORIZED)
    (asserts! (not (get completed milestone)) ERR-MILESTONE-NOT-READY)
    (asserts! (not (get funds-released milestone)) ERR-FUNDS-ALREADY-RELEASED)
    (asserts! (<= (get release-amount milestone) (get remaining-funds allocation)) ERR-INSUFFICIENT-FUNDS)
    
    ;; Mark milestone as completed
    (map-set project-milestones
      { application-id: application-id, milestone-id: milestone-id }
      (merge milestone
        {
          completed: true,
          actual-completion: stacks-block-height,
          funds-released: true
        }
      )
    )
    
    ;; Update fund allocation
    (map-set fund-allocations
      { application-id: application-id }
      (merge allocation
        {
          funds-released: (+ (get funds-released allocation) (get release-amount milestone)),
          remaining-funds: (- (get remaining-funds allocation) (get release-amount milestone)),
          last-release: stacks-block-height,
          release-count: (+ (get release-count allocation) u1)
        }
      )
    )
    
    ;; Update application completed milestones
    (map-set grant-applications
      { application-id: application-id }
      (merge application
        {
          completed-milestones: (+ (get completed-milestones application) u1),
          funds-released: (+ (get funds-released application) (get release-amount milestone))
        }
      )
    )
    
    ;; Update total funded amount
    (var-set total-funded-amount (+ (var-get total-funded-amount) (get release-amount milestone)))
    
    (ok (get release-amount milestone))
  )
)

;; Add funds to the contract
(define-public (add-funds (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (var-set available-funds (+ (var-get available-funds) amount))
    (ok (var-get available-funds))
  )
)

;; Administrative functions
(define-public (pause-funding)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set funding-active false)
    (ok true)
  )
)

(define-public (resume-funding)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set funding-active true)
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-application (application-id uint))
  (map-get? grant-applications { application-id: application-id })
)

(define-read-only (get-review (application-id uint) (reviewer principal))
  (map-get? application-reviews { application-id: application-id, reviewer: reviewer })
)

(define-read-only (get-milestone (application-id uint) (milestone-id uint))
  (map-get? project-milestones { application-id: application-id, milestone-id: milestone-id })
)

(define-read-only (get-reviewer-info (reviewer principal))
  (map-get? reviewers { reviewer: reviewer })
)

(define-read-only (get-fund-allocation (application-id uint))
  (map-get? fund-allocations { application-id: application-id })
)

(define-read-only (get-category-info (category (string-ascii 30)))
  (map-get? grant-categories { category: category })
)

(define-read-only (get-contract-stats)
  {
    total-applications: (var-get total-applications),
    available-funds: (var-get available-funds),
    total-funded-amount: (var-get total-funded-amount),
    funding-active: (var-get funding-active),
    next-application-id: (var-get next-application-id)
  }
)

(define-read-only (get-application-summary (application-id uint))
  (match (map-get? grant-applications { application-id: application-id })
    some-app
      (ok {
        state: (get state some-app),
        requested-amount: (get requested-amount some-app),
        approved-amount: (get approved-amount some-app),
        total-reviews: (get total-reviews some-app),
        approval-score: (get approval-score some-app),
        milestones-count: (get milestones-count some-app),
        completed-milestones: (get completed-milestones some-app),
        funds-released: (get funds-released some-app)
      })
    ERR-APPLICATION-NOT-FOUND
  )
)

;; Initialize categories on deployment
(begin (init-grant-categories))

