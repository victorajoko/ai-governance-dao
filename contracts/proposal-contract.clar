;; title: proposal-contract
;; version: 1.0.0
;; summary: Smart contract to submit and vote on AI ethics proposals
;; description: This contract enables decentralized governance through proposal submission,
;;              community voting, and automatic execution of approved AI ethics initiatives

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u3001))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u3002))
(define-constant ERR-INVALID-PROPOSAL (err u3003))
(define-constant ERR-VOTING-PERIOD-ENDED (err u3004))
(define-constant ERR-VOTING-PERIOD-ACTIVE (err u3005))
(define-constant ERR-ALREADY-VOTED (err u3006))
(define-constant ERR-INSUFFICIENT-STAKE (err u3007))
(define-constant ERR-QUORUM-NOT-MET (err u3008))
(define-constant ERR-PROPOSAL-EXECUTED (err u3009))
(define-constant ERR-INVALID-VOTE (err u3010))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-STAKE u1000000) ;; 1 STX in microSTX
(define-constant VOTING-PERIOD u1008) ;; blocks (~7 days)
(define-constant DISCUSSION-PERIOD u2016) ;; blocks (~14 days)
(define-constant QUORUM-THRESHOLD u15) ;; 15% participation required
(define-constant EXECUTION-DELAY u144) ;; blocks (~1 day delay)
(define-constant MAX-PROPOSAL-DURATION u4032) ;; blocks (~28 days)

;; Proposal states
(define-constant PROPOSAL-STATE-DRAFT "draft")
(define-constant PROPOSAL-STATE-ACTIVE "active")
(define-constant PROPOSAL-STATE-SUCCEEDED "succeeded")
(define-constant PROPOSAL-STATE-DEFEATED "defeated")
(define-constant PROPOSAL-STATE-EXECUTED "executed")
(define-constant PROPOSAL-STATE-CANCELLED "cancelled")

;; Vote options
(define-constant VOTE-YES u1)
(define-constant VOTE-NO u2)
(define-constant VOTE-ABSTAIN u3)

;; Data variables
(define-data-var next-proposal-id uint u1)
(define-data-var total-proposals uint u0)
(define-data-var total-voters uint u0)
(define-data-var governance-active bool true)
(define-data-var min-proposal-stake uint MIN-STAKE)

;; Data maps
;; Store proposal information
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 30),
    proposer: principal,
    stake-amount: uint,
    created-at: uint,
    voting-start: uint,
    voting-end: uint,
    execution-eta: uint,
    state: (string-ascii 10),
    votes-for: uint,
    votes-against: uint,
    votes-abstain: uint,
    total-votes: uint,
    quorum-reached: bool,
    executed: bool
  }
)

;; Track individual votes
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote-option: uint,
    voting-power: uint,
    timestamp: uint,
    reason: (string-ascii 200)
  }
)

;; Voter information and voting power
(define-map voters
  { voter: principal }
  {
    voting-power: uint,
    total-votes-cast: uint,
    reputation-score: uint,
    delegate: (optional principal),
    last-activity: uint,
    is-expert: bool
  }
)

;; Proposal categories and their requirements
(define-map proposal-categories
  { category: (string-ascii 30) }
  {
    min-stake: uint,
    required-expertise: bool,
    voting-period: uint,
    quorum-threshold: uint,
    active: bool
  }
)

;; Delegation tracking
(define-map delegations
  { delegator: principal, delegate: principal }
  {
    voting-power: uint,
    created-at: uint,
    active: bool
  }
)

;; Initialize proposal categories
(define-private (init-categories)
  (begin
    ;; AI Ethics category
    (map-set proposal-categories
      { category: "ai-ethics" }
      {
        min-stake: (* MIN-STAKE u2),
        required-expertise: true,
        voting-period: VOTING-PERIOD,
        quorum-threshold: u20,
        active: true
      }
    )
    ;; Safety Standards category
    (map-set proposal-categories
      { category: "safety-standards" }
      {
        min-stake: (* MIN-STAKE u3),
        required-expertise: true,
        voting-period: (* VOTING-PERIOD u2),
        quorum-threshold: u25,
        active: true
      }
    )
    ;; General Governance category
    (map-set proposal-categories
      { category: "governance" }
      {
        min-stake: MIN-STAKE,
        required-expertise: false,
        voting-period: VOTING-PERIOD,
        quorum-threshold: QUORUM-THRESHOLD,
        active: true
      }
    )
    ;; Research Direction category
    (map-set proposal-categories
      { category: "research-direction" }
      {
        min-stake: (* MIN-STAKE u2),
        required-expertise: true,
        voting-period: VOTING-PERIOD,
        quorum-threshold: u20,
        active: true
      }
    )
  )
)

;; Submit a new proposal
(define-public (submit-proposal
    (title (string-ascii 100))
    (description (string-ascii 500))
    (category (string-ascii 30))
    (stake-amount uint)
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (category-info (unwrap! (map-get? proposal-categories { category: category }) ERR-INVALID-PROPOSAL))
      (voter-info (default-to
        {
          voting-power: u0,
          total-votes-cast: u0,
          reputation-score: u50,
          delegate: none,
          last-activity: u0,
          is-expert: false
        }
        (map-get? voters { voter: tx-sender })
      ))
    )
    (asserts! (var-get governance-active) ERR-UNAUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-PROPOSAL)
    (asserts! (> (len description) u0) ERR-INVALID-PROPOSAL)
    (asserts! (get active category-info) ERR-INVALID-PROPOSAL)
    (asserts! (>= stake-amount (get min-stake category-info)) ERR-INSUFFICIENT-STAKE)
    
    ;; Check expertise requirement
    (asserts! (or (not (get required-expertise category-info)) 
                  (get is-expert voter-info)) ERR-UNAUTHORIZED)
    
    ;; Store the proposal
    (map-set proposals
      { proposal-id: proposal-id }
      {
        title: title,
        description: description,
        category: category,
        proposer: tx-sender,
        stake-amount: stake-amount,
        created-at: stacks-block-height,
        voting-start: (+ stacks-block-height DISCUSSION-PERIOD),
        voting-end: (+ stacks-block-height DISCUSSION-PERIOD (get voting-period category-info)),
        execution-eta: (+ stacks-block-height DISCUSSION-PERIOD (get voting-period category-info) EXECUTION-DELAY),
        state: PROPOSAL-STATE-DRAFT,
        votes-for: u0,
        votes-against: u0,
        votes-abstain: u0,
        total-votes: u0,
        quorum-reached: false,
        executed: false
      }
    )
    
    ;; Update counters
    (var-set next-proposal-id (+ proposal-id u1))
    (var-set total-proposals (+ (var-get total-proposals) u1))
    
    ;; Update voter activity
    (map-set voters
      { voter: tx-sender }
      (merge voter-info { last-activity: stacks-block-height })
    )
    
    (ok proposal-id)
  )
)

;; Activate proposal for voting (after discussion period)
(define-public (activate-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get proposer proposal)) 
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state proposal) PROPOSAL-STATE-DRAFT) ERR-INVALID-PROPOSAL)
    (asserts! (>= stacks-block-height (get voting-start proposal)) ERR-VOTING-PERIOD-ACTIVE)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { state: PROPOSAL-STATE-ACTIVE })
    )
    
    (ok true)
  )
)

;; Cast a vote on a proposal
(define-public (cast-vote
    (proposal-id uint)
    (vote-option uint)
    (reason (string-ascii 200))
  )
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (voter-info (unwrap! (map-get? voters { voter: tx-sender }) ERR-UNAUTHORIZED))
      (voting-power (get voting-power voter-info))
    )
    (asserts! (var-get governance-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get state proposal) PROPOSAL-STATE-ACTIVE) ERR-VOTING-PERIOD-ENDED)
    (asserts! (>= stacks-block-height (get voting-start proposal)) ERR-VOTING-PERIOD-ENDED)
    (asserts! (<= stacks-block-height (get voting-end proposal)) ERR-VOTING-PERIOD-ENDED)
    (asserts! (or (is-eq vote-option VOTE-YES) 
                  (is-eq vote-option VOTE-NO) 
                  (is-eq vote-option VOTE-ABSTAIN)) ERR-INVALID-VOTE)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    (asserts! (> voting-power u0) ERR-UNAUTHORIZED)
    
    ;; Record the vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote-option: vote-option,
        voting-power: voting-power,
        timestamp: stacks-block-height,
        reason: reason
      }
    )
    
    ;; Update proposal vote counts
    (let
      (
        (updated-proposal
          (if (is-eq vote-option VOTE-YES)
            (merge proposal 
              { 
                votes-for: (+ (get votes-for proposal) voting-power),
                total-votes: (+ (get total-votes proposal) voting-power)
              }
            )
            (if (is-eq vote-option VOTE-NO)
              (merge proposal
                {
                  votes-against: (+ (get votes-against proposal) voting-power),
                  total-votes: (+ (get total-votes proposal) voting-power)
                }
              )
              (merge proposal
                {
                  votes-abstain: (+ (get votes-abstain proposal) voting-power),
                  total-votes: (+ (get total-votes proposal) voting-power)
                }
              )
            )
          )
        )
      )
      (map-set proposals { proposal-id: proposal-id } updated-proposal)
    )
    
    ;; Update voter stats
    (map-set voters
      { voter: tx-sender }
      (merge voter-info 
        { 
          total-votes-cast: (+ (get total-votes-cast voter-info) u1),
          last-activity: stacks-block-height
        }
      )
    )
    
    (ok true)
  )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (category-info (unwrap! (map-get? proposal-categories { category: (get category proposal) }) ERR-INVALID-PROPOSAL))
      (total-voting-power (get-total-voting-power))
      (participation-rate (if (> total-voting-power u0) 
                           (/ (* (get total-votes proposal) u100) total-voting-power) 
                           u0))
      (quorum-met (>= participation-rate (get quorum-threshold category-info)))
      (votes-for (get votes-for proposal))
      (votes-against (get votes-against proposal))
      (proposal-passed (and quorum-met (> votes-for votes-against)))
    )
    (asserts! (is-eq (get state proposal) PROPOSAL-STATE-ACTIVE) ERR-INVALID-PROPOSAL)
    (asserts! (> stacks-block-height (get voting-end proposal)) ERR-VOTING-PERIOD-ACTIVE)
    
    (let
      (
        (new-state (if proposal-passed PROPOSAL-STATE-SUCCEEDED PROPOSAL-STATE-DEFEATED))
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal
          {
            state: new-state,
            quorum-reached: quorum-met
          }
        )
      )
      
      (ok proposal-passed)
    )
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (is-eq (get state proposal) PROPOSAL-STATE-SUCCEEDED) ERR-INVALID-PROPOSAL)
    (asserts! (>= stacks-block-height (get execution-eta proposal)) ERR-VOTING-PERIOD-ACTIVE)
    (asserts! (not (get executed proposal)) ERR-PROPOSAL-EXECUTED)
    
    ;; Mark as executed
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal 
        {
          executed: true,
          state: PROPOSAL-STATE-EXECUTED
        }
      )
    )
    
    ;; Implementation logic would go here
    ;; For now, we just mark as executed
    
    (ok true)
  )
)

;; Register as a voter with voting power
(define-public (register-voter (voting-power uint) (is-expert bool))
  (begin
    (asserts! (var-get governance-active) ERR-UNAUTHORIZED)
    (asserts! (> voting-power u0) ERR-INVALID-PROPOSAL)
    
    (map-set voters
      { voter: tx-sender }
      {
        voting-power: voting-power,
        total-votes-cast: u0,
        reputation-score: u50,
        delegate: none,
        last-activity: stacks-block-height,
        is-expert: is-expert
      }
    )
    
    (var-set total-voters (+ (var-get total-voters) u1))
    (ok true)
  )
)

;; Delegate voting power
(define-public (delegate-vote (delegate principal))
  (let
    (
      (voter-info (unwrap! (map-get? voters { voter: tx-sender }) ERR-UNAUTHORIZED))
    )
    (asserts! (var-get governance-active) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender delegate)) ERR-INVALID-PROPOSAL)
    
    (map-set voters
      { voter: tx-sender }
      (merge voter-info { delegate: (some delegate) })
    )
    
    (map-set delegations
      { delegator: tx-sender, delegate: delegate }
      {
        voting-power: (get voting-power voter-info),
        created-at: stacks-block-height,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Helper function to calculate total voting power
(define-private (get-total-voting-power)
  ;; Simplified calculation - in reality, would iterate through all voters
  (var-get total-voters)
)

;; Administrative functions
(define-public (pause-governance)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set governance-active false)
    (ok true)
  )
)

(define-public (resume-governance)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set governance-active true)
    (ok true)
  )
)

(define-public (update-min-stake (new-stake uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> new-stake u0) ERR-INVALID-PROPOSAL)
    (var-set min-proposal-stake new-stake)
    (ok new-stake)
  )
)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-voter-info (voter principal))
  (map-get? voters { voter: voter })
)

(define-read-only (get-category-info (category (string-ascii 30)))
  (map-get? proposal-categories { category: category })
)

(define-read-only (get-delegation (delegator principal) (delegate principal))
  (map-get? delegations { delegator: delegator, delegate: delegate })
)

(define-read-only (get-contract-stats)
  {
    total-proposals: (var-get total-proposals),
    total-voters: (var-get total-voters),
    governance-active: (var-get governance-active),
    min-stake: (var-get min-proposal-stake),
    next-proposal-id: (var-get next-proposal-id)
  }
)

(define-read-only (is-voting-active (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    some-proposal
      (and
        (is-eq (get state some-proposal) PROPOSAL-STATE-ACTIVE)
        (>= stacks-block-height (get voting-start some-proposal))
        (<= stacks-block-height (get voting-end some-proposal))
      )
    false
  )
)

(define-read-only (get-proposal-result (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    some-proposal
      (ok {
        passed: (> (get votes-for some-proposal) (get votes-against some-proposal)),
        votes-for: (get votes-for some-proposal),
        votes-against: (get votes-against some-proposal),
        votes-abstain: (get votes-abstain some-proposal),
        quorum-reached: (get quorum-reached some-proposal)
      })
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Initialize categories on deployment
(begin (init-categories))

