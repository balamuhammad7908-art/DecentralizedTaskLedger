;; excuse-mining-pool
;; Collaborative network for generating and validating reasons to avoid work

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-voted (err u202))
(define-constant err-invalid-category (err u203))
(define-constant err-excuse-expired (err u204))
(define-constant err-insufficient-reputation (err u205))
(define-constant err-invalid-believability (err u206))
(define-constant err-self-vote (err u207))

;; Fungible token for excuse validation rewards
(define-fungible-token excuse-validation-reward u10000000000)

;; Mining reward token
(define-fungible-token mining-reward-token u50000000000)

;; data vars
(define-data-var excuse-counter uint u0)
(define-data-var total-mining-rewards uint u0)
(define-data-var validation-threshold uint u5)
(define-data-var mining-difficulty uint u10)
(define-data-var reward-per-validation uint u100)

;; Excuse categories
(define-data-var category-counter uint u0)

;; Excuse data structure
(define-map excuses
  { excuse-id: uint }
  {
    submitter: principal,
    category: uint,
    description: (string-ascii 512),
    believability: uint,
    submitted-at: uint,
    total-votes: uint,
    positive-votes: uint,
    validation-score: uint,
    is-validated: bool,
    mining-rewards-claimed: bool
  }
)

;; Categories for excuses
(define-map excuse-categories
  { category-id: uint }
  {
    name: (string-ascii 64),
    description: (string-ascii 256),
    difficulty-multiplier: uint,
    total-excuses: uint
  }
)

;; User voting history
(define-map user-votes
  { user: principal, excuse-id: uint }
  {
    vote: bool,
    voted-at: uint,
    reputation-at-vote: uint
  }
)

;; User mining statistics
(define-map mining-stats
  { user: principal }
  {
    total-submitted: uint,
    total-validated: uint,
    total-votes-cast: uint,
    reputation: uint,
    mining-rewards: uint,
    validation-rewards: uint,
    last-mining-attempt: uint
  }
)

;; Leaderboard data
(define-map reputation-ranks
  { rank: uint }
  {
    user: principal,
    reputation: uint
  }
)

;; Mining pool state
(define-map mining-pool-state
  { pool-id: uint }
  {
    active-miners: uint,
    total-hash-power: uint,
    current-difficulty: uint,
    last-block-time: uint,
    rewards-distributed: uint
  }
)

;; private functions

;; Calculate validation score based on votes and believability
(define-private (calculate-validation-score (positive-votes uint) (total-votes uint) (believability uint))
  (let (
    (vote-ratio (if (> total-votes u0) (/ (* positive-votes u100) total-votes) u0))
    (believability-bonus (* believability u10))
  )
    (+ vote-ratio believability-bonus)
  )
)

;; Update user mining statistics
(define-private (update-mining-stats (user principal) (submitted-increment uint) (validated-increment uint) (votes-increment uint) (reputation-change int))
  (let (
    (current-stats (default-to 
      { total-submitted: u0, total-validated: u0, total-votes-cast: u0, reputation: u100, mining-rewards: u0, validation-rewards: u0, last-mining-attempt: u0 }
      (map-get? mining-stats { user: user })
    ))
    (new-reputation (if (>= reputation-change 0)
      (+ (get reputation current-stats) (to-uint reputation-change))
      (if (> (get reputation current-stats) (to-uint (- reputation-change)))
        (- (get reputation current-stats) (to-uint (- reputation-change)))
        u0
      )
    ))
  )
    (map-set mining-stats
      { user: user }
      {
        total-submitted: (+ (get total-submitted current-stats) submitted-increment),
        total-validated: (+ (get total-validated current-stats) validated-increment),
        total-votes-cast: (+ (get total-votes-cast current-stats) votes-increment),
        reputation: new-reputation,
        mining-rewards: (get mining-rewards current-stats),
        validation-rewards: (get validation-rewards current-stats),
        last-mining-attempt: (get last-mining-attempt current-stats)
      }
    )
  )
)

;; Calculate mining rewards based on validation score
(define-private (calculate-mining-rewards (validation-score uint) (category-multiplier uint))
  (let (
    (base-reward (* validation-score u10))
    (category-bonus (* base-reward category-multiplier))
  )
    (/ (+ base-reward category-bonus) u100)
  )
)

;; Initialize default categories
(define-private (init-categories)
  (begin
    (map-set excuse-categories { category-id: u1 } { name: "Weather", description: "Weather-related excuses", difficulty-multiplier: u2, total-excuses: u0 })
    (map-set excuse-categories { category-id: u2 } { name: "Health", description: "Health and wellness excuses", difficulty-multiplier: u3, total-excuses: u0 })
    (map-set excuse-categories { category-id: u3 } { name: "Technology", description: "Technical difficulties and failures", difficulty-multiplier: u4, total-excuses: u0 })
    (map-set excuse-categories { category-id: u4 } { name: "Family", description: "Family and personal obligations", difficulty-multiplier: u2, total-excuses: u0 })
    (map-set excuse-categories { category-id: u5 } { name: "Traffic", description: "Transportation and traffic issues", difficulty-multiplier: u1, total-excuses: u0 })
    (var-set category-counter u5)
  )
)

;; public functions

;; Submit a new excuse to the mining pool
(define-public (submit-excuse (category uint) (description (string-ascii 512)) (believability uint))
  (let (
    (excuse-id (+ (var-get excuse-counter) u1))
    (category-data (unwrap! (map-get? excuse-categories { category-id: category }) err-invalid-category))
  )
    (asserts! (and (>= believability u1) (<= believability u10)) err-invalid-believability)
    
    (map-set excuses
      { excuse-id: excuse-id }
      {
        submitter: tx-sender,
        category: category,
        description: description,
        believability: believability,
        submitted-at: stacks-block-height,
        total-votes: u0,
        positive-votes: u0,
        validation-score: u0,
        is-validated: false,
        mining-rewards-claimed: false
      }
    )
    
    ;; Update category statistics
    (map-set excuse-categories
      { category-id: category }
      (merge category-data { total-excuses: (+ (get total-excuses category-data) u1) })
    )
    
    (var-set excuse-counter excuse-id)
    (update-mining-stats tx-sender u1 u0 u0 5)
    (ok excuse-id)
  )
)

;; Validate an excuse by voting
(define-public (validate-excuse (excuse-id uint) (vote bool))
  (let (
    (excuse (unwrap! (map-get? excuses { excuse-id: excuse-id }) err-not-found))
    (user-mining-stats (default-to 
      { total-submitted: u0, total-validated: u0, total-votes-cast: u0, reputation: u100, mining-rewards: u0, validation-rewards: u0, last-mining-attempt: u0 }
      (map-get? mining-stats { user: tx-sender })
    ))
  )
    (asserts! (not (is-eq tx-sender (get submitter excuse))) err-self-vote)
    (asserts! (is-none (map-get? user-votes { user: tx-sender, excuse-id: excuse-id })) err-already-voted)
    (asserts! (>= (get reputation user-mining-stats) u10) err-insufficient-reputation)
    
    ;; Record the vote
    (map-set user-votes
      { user: tx-sender, excuse-id: excuse-id }
      {
        vote: vote,
        voted-at: stacks-block-height,
        reputation-at-vote: (get reputation user-mining-stats)
      }
    )
    
    ;; Update excuse statistics
    (let (
      (new-total-votes (+ (get total-votes excuse) u1))
      (new-positive-votes (if vote (+ (get positive-votes excuse) u1) (get positive-votes excuse)))
      (new-validation-score (calculate-validation-score new-positive-votes new-total-votes (get believability excuse)))
    )
      (map-set excuses
        { excuse-id: excuse-id }
        (merge excuse {
          total-votes: new-total-votes,
          positive-votes: new-positive-votes,
          validation-score: new-validation-score,
          is-validated: (>= new-total-votes (var-get validation-threshold))
        })
      )
      
      ;; Mint validation rewards
      (try! (ft-mint? excuse-validation-reward (var-get reward-per-validation) tx-sender))
      
      ;; Update user stats
      (update-mining-stats tx-sender u0 u0 u1 (if vote 2 -1))
      
      (ok true)
    )
  )
)

;; Mine excuses to earn rewards
(define-public (mine-excuses)
  (let (
    (user-stats (default-to 
      { total-submitted: u0, total-validated: u0, total-votes-cast: u0, reputation: u100, mining-rewards: u0, validation-rewards: u0, last-mining-attempt: u0 }
      (map-get? mining-stats { user: tx-sender })
    ))
    (time-since-last-mining (- stacks-block-height (get last-mining-attempt user-stats)))
    (mining-power (+ (get reputation user-stats) (* (get total-validated user-stats) u10)))
  )
    (asserts! (>= time-since-last-mining u144) err-excuse-expired) ;; 144 blocks = ~24 hours
    (asserts! (>= (get reputation user-stats) u50) err-insufficient-reputation)
    
    (let (
      (mining-reward (/ mining-power u10))
    )
      ;; Mint mining rewards
      (try! (ft-mint? mining-reward-token mining-reward tx-sender))
      
      ;; Update mining stats
      (map-set mining-stats
        { user: tx-sender }
        (merge user-stats {
          mining-rewards: (+ (get mining-rewards user-stats) mining-reward),
          last-mining-attempt: stacks-block-height
        })
      )
      
      (var-set total-mining-rewards (+ (var-get total-mining-rewards) mining-reward))
      
      (ok mining-reward)
    )
  )
)

;; Claim mining rewards for validated excuses
(define-public (claim-mining-rewards (excuse-id uint))
  (let (
    (excuse (unwrap! (map-get? excuses { excuse-id: excuse-id }) err-not-found))
    (category-data (unwrap! (map-get? excuse-categories { category-id: (get category excuse) }) err-invalid-category))
  )
    (asserts! (is-eq tx-sender (get submitter excuse)) err-owner-only)
    (asserts! (get is-validated excuse) err-not-found)
    (asserts! (not (get mining-rewards-claimed excuse)) err-already-voted)
    
    (let (
      (reward (calculate-mining-rewards (get validation-score excuse) (get difficulty-multiplier category-data)))
    )
      ;; Mint mining rewards
      (try! (ft-mint? mining-reward-token reward tx-sender))
      
      ;; Mark as claimed
      (map-set excuses
        { excuse-id: excuse-id }
        (merge excuse { mining-rewards-claimed: true })
      )
      
      ;; Update user stats
      (update-mining-stats tx-sender u0 u1 u0 10)
      
      (ok reward)
    )
  )
)

;; Create a new excuse category (owner only)
(define-public (create-category (name (string-ascii 64)) (description (string-ascii 256)) (difficulty-multiplier uint))
  (let (
    (category-id (+ (var-get category-counter) u1))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set excuse-categories
      { category-id: category-id }
      {
        name: name,
        description: description,
        difficulty-multiplier: difficulty-multiplier,
        total-excuses: u0
      }
    )
    
    (var-set category-counter category-id)
    (ok category-id)
  )
)

;; read-only functions

;; Get excuse details
(define-read-only (get-excuse-details (excuse-id uint))
  (map-get? excuses { excuse-id: excuse-id })
)

;; Get category information
(define-read-only (get-category-info (category-id uint))
  (map-get? excuse-categories { category-id: category-id })
)

;; Get user mining statistics
(define-read-only (get-mining-stats (user principal))
  (map-get? mining-stats { user: user })
)

;; Get user vote on specific excuse
(define-read-only (get-user-vote (user principal) (excuse-id uint))
  (map-get? user-votes { user: user, excuse-id: excuse-id })
)

;; Get total excuses submitted
(define-read-only (get-total-excuses)
  (var-get excuse-counter)
)

;; Get total categories
(define-read-only (get-total-categories)
  (var-get category-counter)
)

;; Get validation threshold
(define-read-only (get-validation-threshold)
  (var-get validation-threshold)
)

;; Get mining difficulty
(define-read-only (get-mining-difficulty)
  (var-get mining-difficulty)
)

;; Get total mining rewards distributed
(define-read-only (get-total-mining-rewards)
  (var-get total-mining-rewards)
)

;; Get excuse validation reward balance
(define-read-only (get-validation-balance (user principal))
  (ft-get-balance excuse-validation-reward user)
)

;; Get mining reward token balance
(define-read-only (get-mining-balance (user principal))
  (ft-get-balance mining-reward-token user)
)

;; Check if excuse meets validation threshold
(define-read-only (is-excuse-validated (excuse-id uint))
  (match (map-get? excuses { excuse-id: excuse-id })
    excuse (get is-validated excuse)
    false
  )
)

;; Initialize contract with default categories
(begin
  (init-categories)
)
